import Foundation
@testable import MudCore
import Testing

@Suite("Recording retention (D-150)")
struct RecordingRetentionTests {
    private func pair(_ stamp: String, bytes: Int = 10) -> [RecordingRetention.File] {
        ["jsonl", "log"].map {
            .init(url: URL(fileURLWithPath: "/r/session-\(stamp).\($0)"), bytes: bytes / 2)
        }
    }

    private func deleted(_ urls: [URL]) -> Set<String> {
        Set(urls.map(\.lastPathComponent))
    }

    @Test("Nothing goes while both limits hold")
    func underLimits() {
        let files = pair("20261201-100000") + pair("20261202-100000")
        #expect(RecordingRetention(sessions: 2, bytes: 20).filesToDelete(files).isEmpty)
    }

    @Test("Past the number, the oldest session goes, both its files")
    func byNumber() {
        let files = pair("20261203-100000") + pair("20261201-100000") + pair("20261202-100000")
        let gone = RecordingRetention(sessions: 2, bytes: 1000).filesToDelete(files)
        #expect(deleted(gone) == ["session-20261201-100000.jsonl", "session-20261201-100000.log"])
    }

    @Test("Past the size, everything older goes, even a small one")
    func bySize() {
        let files = pair("20261203-100000", bytes: 60) + pair("20261202-100000", bytes: 60)
            + pair("20261201-100000", bytes: 2)
        let gone = RecordingRetention(sessions: 10, bytes: 100).filesToDelete(files)
        #expect(gone.count == 4)
        #expect(!deleted(gone).contains("session-20261203-100000.log"))
    }

    @Test("The newest session stays, however large")
    func newestStays() {
        let files = pair("20261202-100000", bytes: 500) + pair("20261201-100000")
        let gone = RecordingRetention(sessions: 5, bytes: 100).filesToDelete(files)
        #expect(deleted(gone) == ["session-20261201-100000.jsonl", "session-20261201-100000.log"])
    }

    @Test("Builds before 1.0 are for testers", arguments: [
        ("0.9.0", true), ("0.10.2", true), ("1.0.0", false), ("1.0", false), ("10.0", false), ("?", false)
    ])
    func prerelease(version: String, expected: Bool) {
        let build = BuildInfo(configuration: "Release", version: version, build: "1")
        #expect(build.isPrerelease == expected)
    }
}
