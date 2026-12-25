import AVFoundation
import Foundation
@testable import MudAppCore
import MudCore
import Testing

/// The cue player's bookkeeping, with sounds that don't need a speaker (I9).
@Suite("Cue player")
@MainActor
struct CuePlayerTests {
    private final class FakeSound: CueSound {
        var volume: Float = 1
        var pan: Float = 0
        var delegate: (any AVAudioPlayerDelegate)?
        var starts: Bool
        private(set) var stopped = false

        init(starts: Bool) {
            self.starts = starts
        }

        func play() -> Bool {
            starts
        }

        func stop() {
            stopped = true
        }
    }

    private final class Output {
        var starts = true
        var sounds: [FakeSound] = []
        var notes: [String] = []
    }

    private let output = Output()
    private let player: CuePlayerController
    /// A file that exists, so a cue resolves; its content is never read.
    private let file: String

    init() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CuePlayerTests-\(UUID().uuidString).wav")
        try Data([0]).write(to: url)
        file = url.path
        let output = output
        player = CuePlayerController { _ in
            let sound = FakeSound(starts: output.starts)
            output.sounds.append(sound)
            return sound
        }
        player.onNote = { output.notes.append($0) }
    }

    private func cue(_ event: String) -> SoundCue {
        SoundCue(file: file, volume: 0.5, pan: 0, event: event)
    }

    @Test("A sound that plays holds a slot")
    func plays() {
        player.play(cue("tell"))
        #expect(player.playingCount == 1)
        #expect(output.sounds.first?.volume == 0.5)
        #expect(output.notes == ["sound: tell (\(file)) played"])
    }

    @Test("A sound the system refuses holds no slot")
    func refused() {
        output.starts = false
        for index in 0..<8 {
            player.play(cue("event\(index)"))
        }
        #expect(player.playingCount == 0)
        #expect(output.notes.count == 8)
        #expect(output.notes.filter { $0.hasSuffix("refused by the system") }.count == 8)
    }

    @Test("An interruption stops what's playing and frees its slots; the next sound plays")
    func interruption() {
        player.play(cue("tell"))
        player.play(cue("level_up"))
        player.stopAll(because: "a call")
        #expect(output.sounds.map(\.stopped) == [true, true])
        #expect(player.playingCount == 0)
        #expect(output.notes.last == "sound: 2 stopped: a call")

        player.play(cue("gtell"))
        #expect(player.playingCount == 1)
        #expect(output.sounds.last?.stopped == false)
    }

    @Test("An interruption with nothing playing says nothing")
    func quietInterruption() {
        player.stopAll(because: "a call")
        #expect(output.notes.isEmpty)
    }

    @Test("A burst of repeats is one note, and the next one says how many were skipped")
    func repeats() {
        for _ in 0..<16 {
            player.play(cue("bonus_item"))
        }
        player.play(cue("tell"))
        #expect(output.notes.count == 2)
        #expect(output.notes.last?.hasSuffix("(15 repeats skipped before it)") == true)
    }

    @Test("A cue with no file is noted, and holds no slot")
    func missing() {
        player.play(SoundCue(file: "no-such-\(UUID().uuidString).wav", volume: 1, pan: 0))
        #expect(player.playingCount == 0)
        #expect(output.notes.first?.contains("has no file") == true)
    }

    @Test("Default, and a sound this device doesn't have, are the banner's to play on iOS only")
    func systemSound() {
        let known = SoundCue(file: file, volume: 1, pan: 0)
        let fallback = SoundCue(file: SoundCue.systemAlertFile, volume: 1, pan: 0)
        let unknown = SoundCue(file: "no-such-\(UUID().uuidString).aiff", volume: 1, pan: 0)
        #expect(!NotificationController.usesSystemSound(known))
        #if os(iOS)
            #expect(NotificationController.usesSystemSound(fallback))
            #expect(NotificationController.usesSystemSound(unknown))
        #else
            #expect(!NotificationController.usesSystemSound(fallback))
            #expect(!NotificationController.usesSystemSound(unknown))
        #endif
    }

    #if os(iOS)
        @Test("The session mixes with other apps and follows Silent Mode")
        func category() {
            #expect(AVAudioSession.sharedInstance().category == .ambient)
        }

        @Test("A call beginning stops the sounds; its end does nothing")
        func interruptionNotification() async throws {
            player.play(cue("tell"))
            post(.ended)
            try await Task.sleep(for: .milliseconds(50))
            #expect(player.playingCount == 1)
            post(.began)
            for _ in 0..<100 where player.playingCount > 0 {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(player.playingCount == 0)
        }

        private func post(_ type: AVAudioSession.InterruptionType) {
            NotificationCenter.default.post(
                name: AVAudioSession.interruptionNotification,
                object: nil,
                userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue]
            )
        }
    #endif
}

/// Taking up an imported setup's notification rules and switches (I9).
@Suite("Imported sound")
struct ImportedSoundTests {
    private func home(_ files: [String: Data]) throws -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImportedSoundTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Settings"), withIntermediateDirectories: true
        )
        for (name, data) in files {
            try data.write(to: home.appendingPathComponent("Settings/\(name)"))
        }
        return home
    }

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "ImportedSoundTests-\(UUID().uuidString)"))
    }

    @Test("Rules and switches replace the device's; what isn't said stays")
    func adopts() throws {
        let rule = NotificationRule(trigger: .channel("clan"), sound: .silent)
        let home = try home([
            "notification-rules.json": JSONEncoder().encode([rule]),
            "notification-switches.json": Data(#"{"notificationsEnabled": true}"#.utf8)
        ])
        let defaults = try defaults()
        defaults.set(false, forKey: "notifyOnTells")
        ImportedSound.adopt(from: home, into: defaults)
        #expect(defaults.bool(forKey: "notificationsEnabled"))
        #expect(defaults.object(forKey: "notifyOnTells") as? Bool == false)
        #expect(defaults.object(forKey: "notifyOnMention") == nil)
        let data = defaults.data(forKey: NotificationRulesStorage.key) ?? Data()
        #expect([NotificationRule].decoded(from: data) == [rule])
    }

    @Test("A damaged rules file keeps the device's rules")
    func damaged() throws {
        let home = try home(["notification-rules.json": Data("not json".utf8)])
        let defaults = try defaults()
        let kept = [NotificationRule(trigger: .questReady)]
        defaults.set(kept.encoded, forKey: NotificationRulesStorage.key)
        ImportedSound.adopt(from: home, into: defaults)
        let data = defaults.data(forKey: NotificationRulesStorage.key) ?? Data()
        #expect([NotificationRule].decoded(from: data) == kept)
    }
}
