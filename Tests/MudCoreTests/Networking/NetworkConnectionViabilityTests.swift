import Foundation
@testable import MudCore
import Testing

/// A lost network path on an established connection (I2, #96).
/// Network.framework reports it as *not viable* rather than as a failure; a
/// connection that stays unviable past the grace counts as dropped, so the
/// session's reconnect can run instead of waiting minutes for TCP to give up.
@Suite("NetworkConnection — lost network path", .serialized)
struct NetworkConnectionViabilityTests {
    /// A connection marked connected with no `NWConnection` behind it, so
    /// only the test reports viability (a real one reports its own, and under
    /// load that report can land after the test's and cancel it).
    private func connected(grace: Duration) async -> NetworkConnection {
        let connection = NetworkConnection()
        await connection.setUnviableGrace(grace)
        await connection.transition(to: .connected)
        return connection
    }

    /// Whether `connection.bytes` finishes within `limit`.
    private func bytesFinish(_ connection: NetworkConnection, within limit: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in connection.bytes {}
                return true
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

    @Test("Unviable past the grace: the byte stream ends, with a reason")
    func unviableDrops() async {
        let connection = await connected(grace: .milliseconds(50))

        await connection.handleViabilityChange(false)

        #expect(await bytesFinish(connection, within: .seconds(5)))
        #expect(await connection.state == .disconnected)
        #expect(await connection.closeReason?.hasPrefix("no network path") == true)
    }

    @Test("Viable again within the grace: the connection stays")
    func blipKeepsConnection() async throws {
        let connection = await connected(grace: .milliseconds(300))

        await connection.handleViabilityChange(false)
        try await Task.sleep(for: .milliseconds(50))
        await connection.handleViabilityChange(true)

        #expect(await bytesFinish(connection, within: .milliseconds(600)) == false)
        #expect(await connection.state == .connected)
        #expect(await connection.closeReason == nil)
    }
}
