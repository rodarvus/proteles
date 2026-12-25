import Foundation
@testable import MudAppCore
import MudCore
import Testing

@Suite("Recording files (D-150)")
struct RecordingFilesTests {
    private func folder(_ names: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names {
            try Data("12345".utf8).write(to: folder.appendingPathComponent(name))
        }
        return folder
    }

    @Test("Only recordings are listed, with their sizes")
    func lists() throws {
        let folder = try folder(["session-1.jsonl", "session-1.log", "notes.txt", "session-1.zip"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = RecordingFiles.files(in: folder)
        #expect(Set(files.map(\.url.lastPathComponent)) == ["session-1.jsonl", "session-1.log"])
        #expect(files.map(\.bytes) == [5, 5])
    }

    @Test("Delete All spares the session being recorded and anything else")
    func deletesAll() throws {
        let folder = try folder([
            "session-1.jsonl", "session-1.log", "session-2.jsonl", "session-2.log", "notes.txt"
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        RecordingFiles.deleteAll(except: folder.appendingPathComponent("session-2.jsonl"), in: folder)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(left) == ["session-2.jsonl", "session-2.log", "notes.txt"])
    }

    @Test("Recording is on where nothing is chosen, and follows the choice")
    func setting() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(RecordingFiles.isOn(in: defaults))
        defaults.register(defaults: [RecordingFiles.key: false])
        #expect(!RecordingFiles.isOn(in: defaults))
        defaults.set(true, forKey: RecordingFiles.key)
        #expect(RecordingFiles.isOn(in: defaults))
    }

    #if os(iOS)
        @Test("iOS keeps a limited number and size")
        func limited() {
            #expect(RecordingFiles.retention == RecordingRetention(sessions: 30, bytes: 500_000_000))
        }
    #else
        @Test("The Mac keeps everything")
        func unlimited() {
            #expect(RecordingFiles.retention == nil)
        }
    #endif
}
