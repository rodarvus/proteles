import Foundation
import MudCore

/// Where user session logs go, and how they're named and pruned (moved from
/// the macOS app target in I0b; behaviour unchanged).
///
/// Everything here is **`nonisolated`**: the session calls ``makeLogURL(format:)``
/// from its own actor — *off* the main actor — through the `logFileURL`
/// closure. Under SwiftUI's `@MainActor` `App`, an inferred main-actor
/// isolation trapped at runtime (`dispatch_assert_queue(main)`) the moment
/// session logging was enabled. The work is pure filesystem + `UserDefaults`,
/// safe to run off-main.
public enum SessionLogFiles {
    /// `~/Documents/Proteles/Logs/` (#43) — where user session logs are
    /// written (the log-file builder + the "Open Log Folder" menu item).
    public nonisolated static func logsDirectory() -> URL? {
        try? ProtelesPaths.logsDirectory()
    }

    /// The current world name, set on connect so the (Sendable, off-main) log
    /// URL closure can place per-world logs without reaching into the UI models.
    public nonisolated static let context = LogContext()

    /// Build the session-log URL: a per-world subfolder when enabled, pruning
    /// old logs to the retention limit first. Called by the session on connect.
    public nonisolated static func makeLogURL(format: SessionLogFormat) -> URL? {
        guard let base = logsDirectory() else { return nil }
        let defaults = UserDefaults.standard
        let directory = perWorldSubfolder(of: base) ?? base
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pruneLogs(in: directory, keeping: defaults.object(forKey: "logRetention") as? Int ?? 30)
        let stamp = logTimestampFormatter.string(from: Date())
        let ext = format == .html ? "html" : "txt"
        return directory.appendingPathComponent("session-\(stamp).\(ext)")
    }

    /// The per-world log subfolder of `base`, or nil when per-world logging is
    /// off or no world name is set.
    private nonisolated static func perWorldSubfolder(of base: URL) -> URL? {
        guard UserDefaults.standard.bool(forKey: "perWorldLogs"),
              let world = context.worldName, !world.isEmpty else { return nil }
        return base.appendingPathComponent(logFolderName(world), isDirectory: true)
    }

    /// Delete the oldest `.txt`/`.html` logs in `directory` beyond `keeping`.
    public nonisolated static func pruneLogs(in directory: URL, keeping: Int) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else { return }
        let logs = files.filter { ["txt", "html"].contains($0.pathExtension.lowercased()) }
        for url in LogRetention.filesToPrune(logs, keeping: keeping) {
            try? manager.removeItem(at: url)
        }
    }

    /// A filesystem-safe folder name for a world (drops path separators/colons).
    public nonisolated static func logFolderName(_ world: String) -> String {
        world.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
    }

    /// Read from the off-main ``makeLogURL(format:)`` (touched serially on the
    /// session actor).
    nonisolated static let logTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }()
}
