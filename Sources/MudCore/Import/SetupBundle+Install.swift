import Foundation

public extension SetupBundle {
    /// What installing a setup file did.
    struct Installed: Equatable, Sendable {
        /// Where the replaced files were moved, or nil if there were none.
        public let backup: URL?
        public let fileCount: Int
        /// Whether the setup carried sound settings; the app then takes up
        /// the notification rules and switches it installed.
        public let carriedSound: Bool
    }

    /// Installs a staged setup into the data home `home`: a wholesale
    /// replace. Every file the device itself would carry (``isCarried(_:)``)
    /// moves to `Backups/setup-<time>/`, keeping its path and its SQLite
    /// sidecars; then the setup's files are copied in. What the setup never
    /// carries stays: recordings, the keypad, the command history, the
    /// Mac-only preferences, passwords. So does the device's sound, when the
    /// setup carries none (``isSound(_:)``).
    ///
    /// A character folder in the file goes into every folder of the device
    /// with that name in any capitals (`darkstar` into `DarkStar`), or a new
    /// one if there is none: iOS's disk tells them apart; the Mac's doesn't.
    ///
    /// Nothing may have these files open: the import disconnects first and
    /// reloads after.
    @discardableResult
    static func install(
        _ staged: Staged,
        into home: URL,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> Installed {
        let carriesSound = staged.paths.contains(where: isSound)
        let replaced = items(in: home, fileManager: fileManager).map(\.path)
            .filter { carriesSound || !isSound($0) }
        let backup = try moveAside(replaced, in: home, now: now, fileManager: fileManager)
        var installed = 0
        for path in staged.paths {
            let source = staged.home.appendingPathComponent(path)
            for target in destinations(for: path, in: home, fileManager: fileManager) {
                let destination = home.appendingPathComponent(target)
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                for suffix in ["", "-wal", "-shm"] {
                    try? fileManager.removeItem(atPath: destination.path + suffix)
                }
                try fileManager.copyItem(at: source, to: destination)
                installed += 1
            }
        }
        return Installed(backup: backup, fileCount: installed, carriedSound: carriesSound)
    }

    /// Where `path` goes under `home`: its character folder resolved to every
    /// existing folder with that name in any capitals.
    internal static func destinations(for path: String, in home: URL, fileManager: FileManager) -> [String] {
        var parts = path.split(separator: "/").map(String.init)
        guard let index = characterComponentIndex(parts) else { return [path] }
        let parent = home.appendingPathComponent(parts[..<index].joined(separator: "/"), isDirectory: true)
        let entries = (try? fileManager.contentsOfDirectory(atPath: parent.path)) ?? []
        let matches = ProtelesPaths.characterFolderNames(matching: parts[index], among: entries)
        return (matches.isEmpty ? [parts[index]] : matches).map { folder in
            parts[index] = folder
            return parts.joined(separator: "/")
        }
    }

    /// Moves `paths` (and any SQLite sidecars) under `Backups/setup-<time>/`.
    /// Nil when there was nothing to move.
    internal static func moveAside(
        _ paths: [String],
        in home: URL,
        now: Date,
        fileManager: FileManager
    ) throws -> URL? {
        guard !paths.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folder = home.appendingPathComponent(backupsFolder, isDirectory: true)
            .appendingPathComponent("setup-\(formatter.string(from: now))", isDirectory: true)
        for path in paths {
            for suffix in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: home.appendingPathComponent(path).path + suffix)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                let destination = URL(fileURLWithPath: folder.appendingPathComponent(path).path + suffix)
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.moveItem(at: source, to: destination)
            }
        }
        return folder
    }
}
