import Foundation

/// Is the link alive after the app was suspended (iOS, I2, #96)? A suspended
/// app's socket can die silently (a NAT timeout, a network change): writes
/// still "succeed" and nothing arrives. The app probes on return and, if the
/// game doesn't answer, drops the link so the reconnect loop takes over.
public extension SessionController {
    /// Send an invisible GMCP `request group` (the request the client already
    /// sends routinely; Aardwolf answers at once) and wait for any inbound
    /// bytes. True when something arrives within `timeout`; false on silence
    /// or when not connected.
    func probeLink(timeout: Duration) async -> Bool {
        guard state == .connected, connection != nil else { return false }
        let sentAt = ContinuousClock.now
        logTranscript(.note, "link: probing after return")
        await sendGMCP("request group")
        let deadline = sentAt + timeout
        while ContinuousClock.now < deadline {
            if let last = lastInboundAt, last >= sentAt { return true }
            guard state == .connected else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Close a link that looks open but is dead, as a drop rather than a user
    /// disconnect, so the reconnect loop (with autologin) runs.
    func dropLink(reason: String) async {
        guard let connection else { return }
        logTranscript(.note, "link: dropping (\(reason))")
        await connection.disconnect()
    }
}
