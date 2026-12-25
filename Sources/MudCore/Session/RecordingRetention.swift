import Foundation

/// Which recordings to delete so a device doesn't fill up (I10, D-150): the
/// oldest, once there are more than a number of sessions or they add up to
/// more than a size.
///
/// A session is a pair of files sharing a name (`session-….jsonl` and
/// `session-….log`), kept or deleted together. Like ``LogRetention``, pure:
/// the app performs the deletions.
public struct RecordingRetention: Sendable, Equatable {
    public let sessions: Int
    public let bytes: Int

    public init(sessions: Int, bytes: Int) {
        self.sessions = sessions
        self.bytes = bytes
    }

    public struct File: Sendable, Equatable {
        public let url: URL
        public let bytes: Int

        public init(url: URL, bytes: Int) {
            self.url = url
            self.bytes = bytes
        }

        /// The session the file belongs to.
        var session: String {
            url.deletingPathExtension().lastPathComponent
        }
    }

    /// The files to delete. Names carry the time, so they sort by age. The
    /// newest session is always kept, however large.
    public func filesToDelete(_ files: [File]) -> [URL] {
        let bySession = Dictionary(grouping: files, by: \.session)
        var kept = 0
        var total = 0
        var full = false
        var deleted: [URL] = []
        for name in bySession.keys.sorted(by: >) {
            let pair = bySession[name] ?? []
            total += pair.reduce(0) { $0 + $1.bytes }
            if kept > 0, kept >= sessions || total > bytes { full = true }
            if full {
                deleted += pair.map(\.url)
            } else {
                kept += 1
            }
        }
        return deleted
    }
}
