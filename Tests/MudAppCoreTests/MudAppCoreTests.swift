import AVFoundation
import Foundation
@testable import MudAppCore
import MudCore
import Testing

/// MudAppCore (I0b): the session glue moved out of the macOS app target. These
/// cover what can run without a window or a bundle; the services that need
/// the OS (notification center, audio output, speech) are covered by the
/// user's live check.
@Suite("MudAppCore — the shared session glue")
struct MudAppCoreTests {
    @Test("AppSession builds the session stack and registers the 14 native plugins")
    @MainActor
    func appSessionBuilds() async throws {
        let app = AppSession(providers: .init(dialog: nil, clipboard: nil, miniWindowMenu: nil))
        let engine = try #require(app.scriptEngine, "the Lua runtime starts")
        // Registration runs on its own task; wait for it to finish.
        var count = 0
        for _ in 0..<200 {
            count = await engine.nativePluginListing().count
            if count == 14 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(count == 14)
    }

    @Test("Network states map to the status bar's connection states")
    @MainActor
    func connectionStateMapping() {
        #expect(SessionLiveState.map(.disconnected) == .disconnected)
        #expect(SessionLiveState.map(.connecting) == .connecting)
        #expect(SessionLiveState.map(.connected) == .connected)
        #expect(SessionLiveState.map(.closing) == .reconnecting)
    }

    @Test("Speech rate: 175 wpm is the platform default, extremes clamp")
    @MainActor
    func speechRate() {
        #expect(SpeechController.rate(forWordsPerMinute: 175) == AVSpeechUtteranceDefaultSpeechRate)
        #expect(SpeechController.rate(forWordsPerMinute: 0) == AVSpeechUtteranceMinimumSpeechRate)
        #expect(SpeechController.rate(forWordsPerMinute: 100_000) == AVSpeechUtteranceMaximumSpeechRate)
        #expect(SpeechController.resolveVoice(nil) == nil)
        #expect(SpeechController.resolveVoice("") == nil)
    }

    @Test("Cue resolution: an existing absolute path plays as-is; an unknown name resolves to nothing")
    @MainActor
    func cueResolution() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MudAppCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("cue.wav")
        try Data([0]).write(to: file)

        #expect(CuePlayerController.resolve(file.path) == file)
        #expect(CuePlayerController.resolve("no-such-cue-\(UUID().uuidString).wav") == nil)
    }

    @Test("Per-world log folder names drop path separators and colons")
    func logFolderName() {
        #expect(SessionLogFiles.logFolderName("Aardwolf") == "Aardwolf")
        #expect(SessionLogFiles.logFolderName("a/b\\c:d") == "a-b-c-d")
    }

    @Test("Notification rules round-trip through their stored form; bad data reads as none")
    func notificationRulesStorage() {
        #expect([NotificationRule].decoded(from: Data()).isEmpty)
        #expect([NotificationRule].decoded(from: Data("not json".utf8)).isEmpty)
        let none: [NotificationRule] = []
        #expect([NotificationRule].decoded(from: none.encoded).isEmpty)
    }

    @Test("The recent-line buffer keeps the newest lines, oldest first")
    @MainActor
    func recentLineBuffer() {
        let buffer = RecentLineBuffer(capacity: 3)
        for line in ["a", "b", "c", "d"] {
            buffer.append(line)
        }
        #expect(buffer.snapshot == ["b", "c", "d"])
    }
}
