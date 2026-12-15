import Foundation

public extension MapBundle {
    /// What installing a map file did.
    struct Installed: Equatable, Sendable {
        /// Where the replaced databases were kept, or nil if there were none.
        public let backup: URL?
        /// The character folders whose personal maps were replaced. A folder
        /// already there in other capitals keeps its own spelling.
        public let characters: [String]
    }

    /// Installs a staged map into `databases` (the `Databases` folder),
    /// replacing the shared map and the personal maps of the characters it
    /// carries. A character goes into each local folder that has its name in
    /// any capitals (iOS's disk tells `darkstar` from `DarkStar`; the Mac's
    /// does not), or a new folder if there is none. The replaced files, with their `-wal` and `-shm`, go to
    /// `Databases/Backups/map-<time>/` first; then the sidecars are removed so
    /// SQLite can't replay a stale journal onto the new file.
    ///
    /// The mapper must not have these databases open: the iOS import
    /// disconnects first and reloads the mapper after.
    @discardableResult
    static func install(
        _ staged: Staged,
        into databases: URL,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> Installed {
        let entries = (try? fileManager.contentsOfDirectory(atPath: databases.path)) ?? []
        var folders: [String] = []
        var targets = [(staged.shared, databases.appendingPathComponent(sharedName))]
        for character in staged.manifest.characters {
            // Every local folder that is this character in other capitals
            // (`ProtelesPaths.characterFolder`), else the name as exported.
            let matches = ProtelesPaths.characterFolderNames(matching: character, among: entries)
            for folder in matches.isEmpty ? [character] : matches {
                folders.append(folder)
                targets.append((
                    staged.personal(character),
                    databases.appendingPathComponent(folder, isDirectory: true)
                        .appendingPathComponent(personalName)
                ))
            }
        }

        let backup = try backUp(targets.map(\.1), from: databases, now: now, fileManager: fileManager)
        for (source, destination) in targets {
            try fileManager.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            for suffix in sidecarSuffixes {
                try? fileManager.removeItem(at: URL(fileURLWithPath: destination.path + suffix))
            }
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: source, to: destination)
        }
        return Installed(backup: backup, characters: folders)
    }

    /// The SQLite sidecars of a database file.
    internal static let sidecarSuffixes = ["-wal", "-shm"]

    /// Copies each existing database and its sidecars under
    /// `Databases/Backups/map-<time>/`, keeping their paths relative to
    /// `Databases`. Nil when there was nothing to keep.
    internal static func backUp(
        _ files: [URL],
        from databases: URL,
        now: Date,
        fileManager: FileManager
    ) throws -> URL? {
        let existing = files.filter { fileManager.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folder = databases.appendingPathComponent(backupsFolder, isDirectory: true)
            .appendingPathComponent("map-\(formatter.string(from: now))", isDirectory: true)
        for file in existing {
            let relative = String(file.path.dropFirst(databases.path.count + 1))
            for suffix in [""] + sidecarSuffixes {
                let source = URL(fileURLWithPath: file.path + suffix)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                let destination = URL(fileURLWithPath: folder.appendingPathComponent(relative).path + suffix)
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: source, to: destination)
            }
        }
        return folder
    }
}
