import Foundation
import Network

/// Async wrapper around `NWConnection` for a single MUD session.
///
/// Owns the connection lifecycle and exposes:
///
///   - ``bytes``  inbound byte chunks as an `AsyncStream<[UInt8]>`
///   - ``states`` connection state transitions as an `AsyncStream<State>`
///   - ``connect(to:)``, ``send(_:)``, ``disconnect()``  the control surface
///
/// State machine:
///
///     disconnected --connect()--> connecting --(NW ready)--> connected
///                                       |                       |
///                                       +-(NW failed/cancelled)-+
///                                                |              |
///                                                v              v
///                                          disconnected <-- closing
///
/// A failed connect call resets the actor to `.disconnected`, so callers
/// can retry without recreating the wrapper.
///
/// Notes:
///   - The streams are created once at init and live for the actor's
///     lifetime. They are designed for a single consumer each
///     (the session controller).
///   - This is a one-shot wrapper. ``disconnect()`` plus a fresh
///     ``connect(to:)`` works for a reconnect, but the actor is not
///     designed for parallel connections.
public actor NetworkConnection {
    /// Where to connect. Connections are plain TCP.
    public struct Endpoint: Sendable, Equatable {
        public let host: String
        public let port: UInt16

        public init(host: String, port: UInt16) {
            self.host = host
            self.port = port
        }
    }

    /// External, Proteles-level state. Maps from `NWConnection.State`
    /// onto a smaller, MUD-focused set.
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case closing
    }

    /// Errors surfaced to callers.
    public enum ConnectionError: Error, Sendable, Equatable {
        case invalidPort(UInt16)
        case alreadyActive
        case notConnected
        case connectionFailed(String)
        case sendFailed(String)
        case cancelled
        /// The connection did not reach `.ready` within the timeout.
        /// The connection did not reach `.ready` within the timeout —
        /// usually an unreachable host or a wrong port.
        case timedOut
    }

    /// Default time to wait for a connection to reach `.ready` before
    /// failing with ``ConnectionError/timedOut``. Generous enough for
    /// slow networks, bounded enough that a dead host or wrong port
    /// doesn't hang the UI in "Connecting…" forever.
    public static let defaultConnectTimeout: Duration = .seconds(10)

    /// Async stream of inbound byte chunks. Each yielded element is one
    /// chunk delivered by `NWConnection`; chunking is not aligned with
    /// any protocol boundary, so consumers must tolerate arbitrary
    /// splits (which the Telnet/ANSI parsers do).
    public nonisolated let bytes: AsyncStream<[UInt8]>

    /// Async stream of state transitions, fired on every change.
    public nonisolated let states: AsyncStream<State>

    public private(set) var state: State = .disconnected

    /// Why the last established connection closed (see
    /// ``MudConnection/closeReason``).
    public private(set) var closeReason: String?

    /// How long an established connection may have no usable network path
    /// before it counts as dropped (see ``handleViabilityChange(_:)``).
    /// Long enough to ride out a Wi-Fi blip, short enough that a lost network
    /// starts reconnecting well before TCP itself would give up.
    private(set) var unviableGrace: Duration = .seconds(10)
    private var unviableTask: Task<Void, Never>?

    /// Set ``unviableGrace`` (tests use a short one).
    func setUnviableGrace(_ grace: Duration) {
        unviableGrace = grace
    }

    private let bytesContinuation: AsyncStream<[UInt8]>.Continuation
    private let stateContinuation: AsyncStream<State>.Continuation
    private let queue = DispatchQueue(
        label: "com.proteles.NetworkConnection",
        qos: .userInitiated
    )

    private var connection: NWConnection?
    private var pendingConnect: CheckedContinuation<Void, Error>?

    public init() {
        let (bytesStream, bytesCont) = AsyncStream<[UInt8]>.makeStream(
            bufferingPolicy: .unbounded
        )
        let (stateStream, stateCont) = AsyncStream<State>.makeStream(
            bufferingPolicy: .unbounded
        )
        bytes = bytesStream
        bytesContinuation = bytesCont
        states = stateStream
        stateContinuation = stateCont
    }

    deinit {
        bytesContinuation.finish()
        stateContinuation.finish()
    }

    /// Open a TCP connection. Throws on invalid endpoint, on failure
    /// to establish the connection, or on ``ConnectionError/timedOut``
    /// if `.ready` isn't reached within `timeout`. The wrapper must be
    /// ``State/disconnected`` on entry.
    public func connect(
        to endpoint: Endpoint,
        timeout: Duration = NetworkConnection.defaultConnectTimeout
    ) async throws {
        guard state == .disconnected else {
            throw ConnectionError.alreadyActive
        }
        // NWEndpoint.Port accepts rawValue 0 silently, but a port of 0
        // makes NWConnection wait indefinitely for an OS-assigned port
        // that never arrives in client mode. Reject explicitly.
        guard endpoint.port != 0,
              let port = NWEndpoint.Port(rawValue: endpoint.port)
        else {
            throw ConnectionError.invalidPort(endpoint.port)
        }

        let nwEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(endpoint.host),
            port: port
        )
        let conn = NWConnection(to: nwEndpoint, using: Self.tcpParameters())
        connection = conn

        transition(to: .connecting)

        // Fail fast if the connection stalls (unreachable host, wrong
        // port) instead of parking in `.preparing` / `.waiting`.
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.failPendingConnect(.timedOut)
        }
        defer { timeoutTask.cancel() }

        do {
            try await withCheckedThrowingContinuation { cont in
                pendingConnect = cont
                conn.stateUpdateHandler = { [weak self] newState in
                    Task { [weak self] in
                        await self?.handleNWStateUpdate(newState)
                    }
                }
                conn.viabilityUpdateHandler = { [weak self] isViable in
                    Task { [weak self] in
                        await self?.handleViabilityChange(isViable)
                    }
                }
                conn.start(queue: queue)
            }
        } catch {
            // Failure already cleaned up in handleNWStateUpdate / the
            // timeout path, but ensure state reflects disconnected.
            transition(to: .disconnected)
            connection = nil
            throw error
        }

        startReceiveLoop(on: conn)
    }

    /// TCP parameters with **keepalive enabled** — the Network.framework
    /// equivalent of MUSHclient's `SIO_KEEPALIVE_VALS` (doc.cpp): after ~2 min
    /// idle the OS sends keepalive probes, so a NAT/firewall in front of a quiet
    /// session doesn't silently drop the socket. (Aardwolf's *command*-idle
    /// disconnect is handled separately by the session's anti-idle NOP.)
    nonisolated static func tcpParameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 120 // seconds idle before the first probe
        tcp.keepaliveInterval = 30 // seconds between probes
        tcp.keepaliveCount = 4 // probes before giving up
        return NWParameters(tls: nil, tcp: tcp)
    }

    /// Resolve a still-pending connect with `error`, tearing down the
    /// half-open connection. No-op if the connect already resolved
    /// (the actor serialises this against `handleNWStateUpdate`, so
    /// exactly one side wins).
    private func failPendingConnect(_ error: ConnectionError) {
        guard let cont = pendingConnect else { return }
        pendingConnect = nil
        connection?.cancel()
        connection = nil
        transition(to: .disconnected)
        cont.resume(throwing: error)
    }

    /// Send raw bytes. Throws if not connected.
    public func send(_ data: Data) async throws {
        guard state == .connected, let conn = connection else {
            throw ConnectionError.notConnected
        }
        try await withCheckedThrowingContinuation {
            (cont: CheckedContinuation<Void, Error>) in
            conn.send(
                content: data,
                completion: .contentProcessed { error in
                    if let error {
                        cont.resume(
                            throwing: ConnectionError.sendFailed(
                                error.localizedDescription
                            )
                        )
                    } else {
                        cont.resume()
                    }
                }
            )
        }
    }

    /// Send raw bytes (`[UInt8]` convenience). Throws if not connected.
    public func send(_ rawBytes: [UInt8]) async throws {
        try await send(Data(rawBytes))
    }

    /// Close the connection. Idempotent — calling on an already-disconnected
    /// wrapper is a no-op.
    public func disconnect() async {
        guard let conn = connection, state != .disconnected else { return }
        transition(to: .closing)
        conn.cancel()
        // The `.cancelled` `NWConnection.State` transition finalises
        // bytes stream and resets `state` to `.disconnected`.
    }

    // MARK: - Private

    func transition(to newState: State) {
        guard state != newState else { return }
        state = newState
        stateContinuation.yield(newState)
    }

    private func handleNWStateUpdate(_ newState: NWConnection.State) {
        switch newState {
        case .ready:
            handleReady()
        case .failed(let error):
            handleFailed(error)
        case .cancelled:
            handleCancelled()
        case .waiting(let error):
            // Normally only seen while connecting. Once established, it means
            // the connection is waiting for a network that's gone: a drop.
            if state == .connected, pendingConnect == nil {
                dropLink(reason: "network path waiting (\(error.localizedDescription))")
            }
        case .preparing, .setup:
            break
        @unknown default:
            break
        }
    }

    private func handleReady() {
        transition(to: .connected)
        if let cont = pendingConnect {
            pendingConnect = nil
            cont.resume()
        }
    }

    private func handleFailed(_ error: NWError) {
        let description = error.localizedDescription
        if let cont = pendingConnect {
            pendingConnect = nil
            cont.resume(throwing: ConnectionError.connectionFailed(description))
        } else {
            // Failure after connection was established.
            closeReason = "connection failed (\(description))"
            bytesContinuation.finish()
        }
        transition(to: .disconnected)
        connection?.cancel()
        connection = nil
    }

    /// Network.framework reports a lost network path on an established
    /// connection as *not viable*, not as a failure: the TCP connection only
    /// fails when its own timers give up, minutes later, and until then the
    /// session believes it is connected. So a connection that stays unviable
    /// for ``unviableGrace`` is treated as dropped, which ends ``bytes`` and
    /// lets the session's reconnect run. Viability returning within the grace
    /// (a Wi-Fi blip) keeps the connection.
    func handleViabilityChange(_ isViable: Bool) {
        unviableTask?.cancel()
        unviableTask = nil
        guard !isViable, state == .connected else { return }
        let grace = unviableGrace
        unviableTask = Task { [weak self] in
            try? await Task.sleep(for: grace)
            guard !Task.isCancelled else { return }
            await self?.dropIfStillUnviable(after: grace)
        }
    }

    private func dropIfStillUnviable(after grace: Duration) {
        guard unviableTask != nil, state == .connected else { return }
        unviableTask = nil
        dropLink(reason: "no network path for \(grace)")
    }

    /// End an established connection that the network has lost: finish the
    /// byte stream (the session's remote-close path, then reconnect) and
    /// cancel the `NWConnection`.
    private func dropLink(reason: String) {
        closeReason = reason
        unviableTask?.cancel()
        unviableTask = nil
        bytesContinuation.finish()
        transition(to: .disconnected)
        connection?.cancel()
        connection = nil
    }

    private func handleCancelled() {
        if let cont = pendingConnect {
            pendingConnect = nil
            cont.resume(throwing: ConnectionError.cancelled)
        } else {
            bytesContinuation.finish()
        }
        transition(to: .disconnected)
        connection = nil
    }

    private func startReceiveLoop(on connection: NWConnection) {
        connection.receive(
            minimumIncompleteLength: 1,
            maximumLength: 65536
        ) { [weak self] data, _, isComplete, error in
            Task { [weak self] in
                await self?.handleReceived(
                    data: data,
                    isComplete: isComplete,
                    error: error
                )
            }
        }
    }

    private func handleReceived(
        data: Data?,
        isComplete: Bool,
        error: NWError?
    ) {
        if let data, !data.isEmpty {
            bytesContinuation.yield(Array(data))
        }
        // A close we asked for (`disconnect()` moved us to `.closing`) has no
        // reason to report: the caller already knows why.
        let asked = state == .closing
        if let error {
            if !asked { closeReason = "receive failed (\(error.localizedDescription))" }
            bytesContinuation.finish()
            connection?.cancel()
            return
        }
        if isComplete {
            if !asked { closeReason = "closed by the server" }
            bytesContinuation.finish()
            transition(to: .disconnected)
            connection?.cancel()
            connection = nil
            return
        }
        if let conn = connection {
            startReceiveLoop(on: conn)
        }
    }
}
