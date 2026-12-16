import Foundation
@testable import MudCore
import Testing

/// `userCommands` fires for what the player sends, not for what the session
/// releases itself (the iOS output returns to the newest line on each).
@Suite("SessionController — player command signal", .serialized)
struct UserCommandSignalTests {
    /// Whether anything was signalled: finish the stream and see if a
    /// buffered element comes out first.
    private func signalled(_ session: SessionController) async -> Bool {
        session.userCommandsContinuation.finish()
        var iterator = session.userCommands.makeAsyncIterator()
        return await iterator.next() != nil
    }

    @Test("A sent command signals")
    func sendSignals() async {
        let session = SessionController()
        try? await session.send("look")
        #expect(await signalled(session))
    }

    @Test("A fired button or macro signals")
    func fireSignals() async {
        let session = SessionController()
        await session.fire(.send("look"))
        #expect(await signalled(session))
    }

    @Test("A batch the session releases itself doesn't")
    func releasedBatchDoesNot() async {
        let session = SessionController()
        await session.sendWalkAwareBatch(["look"])
        #expect(await !signalled(session))
    }
}
