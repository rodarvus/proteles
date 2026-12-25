import Foundation
import MudCore

/// The recordings on this device: whether sessions are recorded, how many are
/// kept, and deleting them (I10, D-150).
///
/// The Mac records every session and keeps them all. iOS keeps the newest
/// ones within ``retention``, out of device backups. App Store builds of the
/// iOS app record only once the player turns it on; builds before 1.0 record
/// unless it's turned off (``defaultIsOn(for:)``).
///
/// `nonisolated` for the same reason as ``SessionLogFiles``: the session asks
/// for a file from its own actor.
public enum RecordingFiles {
    public nonisolated static let key = "autoRecordSessions"

    /// iOS only; `nil` keeps everything.
    public nonisolated static let retention: RecordingRetention? = {
        #if os(iOS)
            RecordingRetention(sessions: 30, bytes: 500_000_000)
        #else
            nil
        #endif
    }()

    /// Whether an iOS build records before the player has chosen.
    public nonisolated static func defaultIsOn(for build: BuildInfo) -> Bool {
        build.isPrerelease
    }

    /// The setting, on where nothing was chosen or registered (the Mac).
    public nonisolated static func isOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    /// Where the next session records, once older ones have made room for it.
    public nonisolated static func makeURL() -> URL? {
        if let retention, var folder = try? ProtelesPaths.recordingsDirectory() {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            // Room for the one about to start.
            let others = RecordingRetention(sessions: retention.sessions - 1, bytes: retention.bytes)
            delete(others.filesToDelete(files(in: folder)))
        }
        return try? SessionRecorder.defaultRecordingURL()
    }

    /// Every recording's files, with their sizes.
    public nonisolated static func files(in folder: URL? = nil) -> [RecordingRetention.File] {
        guard let folder = folder ?? (try? ProtelesPaths.recordingsDirectory()),
              let urls = try? FileManager.default.contentsOfDirectory(
                  at: folder, includingPropertiesForKeys: [.fileSizeKey]
              ) else { return [] }
        return urls
            .filter { $0.lastPathComponent.hasPrefix("session-") }
            .filter { ["jsonl", "log"].contains($0.pathExtension) }
            .map { url in
                let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                return RecordingRetention.File(url: url, bytes: bytes)
            }
    }

    /// Delete every recording but `current`, the one being written.
    public nonisolated static func deleteAll(except current: URL?, in folder: URL? = nil) {
        let writing = current?.deletingPathExtension().lastPathComponent
        delete(files(in: folder).map(\.url).filter {
            $0.deletingPathExtension().lastPathComponent != writing
        })
    }

    private nonisolated static func delete(_ urls: [URL]) {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
