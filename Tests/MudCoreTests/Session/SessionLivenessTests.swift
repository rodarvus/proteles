import Foundation
@testable import MudCore
import Testing

/// The session's half of I2 (#96): pausing reconnect while the app is out of
/// sight, probing the link on return, and dropping a dead one so reconnect
/// runs. Real loopback sockets, so the session's own reconnect path is used.
@Suite("SessionController — liveness and paused reconnect", .serialized)
struct SessionLivenessTests {
    private func fastPolicy() -> ReconnectPolicy {
        ReconnectPolicy(
            isEnabled: true,
            maxAttempts: 10,
            baseDelay: .milliseconds(20),
            maxDelay: .milliseconds(40),
            multiplier: 2
        )
    }

    private func connected() async throws -> (SessionController, LoopbackListener) {
        let listener = LoopbackListener()
        let port = try await listener.start()
        let controller = SessionController(reconnectPolicy: fastPolicy())
        try await controller.connect(to: .init(host: "127.0.0.1", port: port))
        await listener.waitForConnection()
        return (controller, listener)
    }

    /// Whether the listener has a client connection within `limit` (polled:
    /// ``LoopbackListener/waitForConnection()`` ignores cancellation).
    private func reconnects(_ listener: LoopbackListener, within limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if await listener.hasConnection { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Whether the listener receives bytes containing `text` within `limit`.
    private func received(
        _ listener: LoopbackListener,
        contains text: String,
        within limit: Duration
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var bytes: [UInt8] = []
                for await chunk in listener.received {
                    bytes += chunk
                    if String(decoding: bytes, as: UTF8.self).contains(text) { return true }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    /// Wait until the session reports `state`, or give up after `limit`.
    private func waitForState(
        _ controller: SessionController,
        _ state: SessionController.State,
        within limit: Duration = .seconds(5)
    ) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if await controller.state == state { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test("Paused, a drop waits; resuming reconnects")
    func pausedDropWaitsForResume() async throws {
        let (controller, listener) = try await connected()
        await controller.setReconnectPaused(true)

        await listener.dropConnection()
        #expect(await waitForState(controller, .disconnected))
        #expect(await reconnects(listener, within: .milliseconds(400)) == false)

        await controller.setReconnectPaused(false)
        #expect(await reconnects(listener, within: .seconds(5)))

        await controller.disconnect()
        await listener.stop()
    }

    @Test("A user disconnect while paused stays disconnected after resuming")
    func userDisconnectNotResumed() async throws {
        let (controller, listener) = try await connected()
        await controller.setReconnectPaused(true)
        await listener.dropConnection()
        #expect(await waitForState(controller, .disconnected))

        await controller.disconnect()
        await controller.setReconnectPaused(false)
        #expect(await reconnects(listener, within: .milliseconds(400)) == false)
        await listener.stop()
    }

    @Test("The probe sends GMCP request group and is true when the game answers")
    func probeAnswered() async throws {
        let (controller, listener) = try await connected()
        let probe = Task { await controller.probeLink(timeout: .seconds(5)) }

        #expect(await received(listener, contains: "request group", within: .seconds(5)))
        try await listener.send(Array("You are not in a group.\n".utf8))

        #expect(await probe.value)
        await controller.disconnect()
        await listener.stop()
    }

    @Test("The probe is false when nothing comes back")
    func probeSilent() async throws {
        let (controller, listener) = try await connected()
        #expect(await controller.probeLink(timeout: .milliseconds(300)) == false)
        await controller.disconnect()
        await listener.stop()
    }

    @Test("Dropping a dead link reconnects, as a drop rather than a disconnect")
    func dropLinkReconnects() async throws {
        let (controller, listener) = try await connected()
        await listener.dropConnectionQuietly()

        await controller.dropLink(reason: "probe unanswered")
        #expect(await reconnects(listener, within: .seconds(5)))

        await controller.disconnect()
        await listener.stop()
    }
}
