import Foundation

/// The file that carries the Mac's whole setup to an iPhone or iPad (I8, #102;
/// D-142): an Apple Archive whose paths mirror the data home, holding the
/// worlds (without passwords), the plugin registry, scripts, plugins with
/// their per-character data, the map, S&D's database, each character's
/// databases, saved state, map images, and sound (`SetupBundle+Sound.swift`).
/// Databases are closed copies made with `VACUUM INTO`. What travels is
/// ``isCarried(_:)``.
///
/// Inside the archive:
/// ```
/// manifest.json
/// home/Settings/worlds.json
/// home/Scripts/<character>/triggers.json
/// home/Databases/Aardwolf.db
/// …
/// ```
public enum SetupBundle {
    /// The file extension, and the uniform type both apps declare.
    public static let fileExtension = "proteles"
    public static let typeIdentifier = "com.proteles.setup"

    static let format = "proteles-setup"
    static let manifestName = "manifest.json"
    static let homeFolder = "home"
    /// Under the data home: where an import keeps what it replaced.
    static let backupsFolder = "Backups"

    /// What the file holds, read first so an import can check it, and show
    /// it, before trusting anything else.
    public struct Manifest: Codable, Equatable, Sendable {
        /// Always "proteles-setup": a different file renamed fails here.
        public var format: String
        public var version: Int
        public var exportedAt: Date
        /// The worlds' names, for the confirmation.
        public var worlds: [String]
        /// The characters with scripts or databases inside.
        public var characters: [String]
        public var fileCount: Int
        public var byteCount: Int64

        /// 2 added sound (I9): an app that knows only 1 asks to be updated
        /// instead of refusing a file it doesn't expect.
        public static let currentVersion = 2

        public init(
            exportedAt: Date,
            worlds: [String],
            characters: [String],
            fileCount: Int,
            byteCount: Int64
        ) {
            format = SetupBundle.format
            version = Self.currentVersion
            self.exportedAt = exportedAt
            self.worlds = worlds
            self.characters = characters
            self.fileCount = fileCount
            self.byteCount = byteCount
        }
    }

    public enum BundleError: Error, Equatable {
        /// No worlds file: nothing worth carrying.
        case nothingToExport
        case notASetupFile
        case newerVersion(Int)
        /// A file inside that the setup never carries, or a link.
        case unexpected(String)
        case notADatabase(String)
        case archive(String)
    }

    // MARK: - Export

    /// Writes `archive` from the data home `home`. Safe while connected: the
    /// databases are closed copies.
    @discardableResult
    public static func export(
        from home: URL,
        to archive: URL,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> Manifest {
        let items = items(in: home, fileManager: fileManager)
        guard items.contains(where: { $0.path == "Settings/worlds.json" }) else {
            throw BundleError.nothingToExport
        }
        let staging = fileManager.temporaryDirectory
            .appendingPathComponent("proteles-setup-export-\(UUID().uuidString)", isDirectory: true)
        let content = staging.appendingPathComponent(homeFolder, isDirectory: true)
        try fileManager.createDirectory(at: content, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        var bytes: Int64 = 0
        for item in items {
            let source = home.appendingPathComponent(item.path)
            let destination = content.appendingPathComponent(item.path)
            try fileManager.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if item.isDatabase {
                try BundleArchive.closedCopy(of: source, to: destination)
            } else {
                try fileManager.copyItem(at: source, to: destination)
            }
            bytes += Int64((try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }

        // The device's own copy of the switches, if it has one, is last
        // import's; the preferences are the truth.
        let hadSwitches = items.contains { $0.path == notificationSwitchesPath }
        let wroteSwitches = try writeNotificationSwitches(from: home, into: content)

        let manifest = Manifest(
            exportedAt: now,
            worlds: worldNames(in: content),
            characters: characters(in: items.map(\.path)),
            fileCount: items.count + (wroteSwitches && !hadSwitches ? 1 : 0),
            byteCount: bytes
        )
        try encodedManifest(manifest).write(to: staging.appendingPathComponent(manifestName))
        if fileManager.fileExists(atPath: archive.path) {
            try fileManager.removeItem(at: archive)
        }
        do {
            try BundleArchive.write(staging, to: archive)
        } catch BundleArchive.Failure.write(let detail) {
            throw BundleError.archive(detail)
        }
        return manifest
    }

    static func encodedManifest(_ manifest: Manifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(manifest)
    }

    /// The worlds' names from a `Settings/worlds.json` under `home`.
    static func worldNames(in home: URL) -> [String] {
        let url = home.appendingPathComponent("Settings/worlds.json")
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(ProfileDocument.self, from: data)
        else { return [] }
        return document.profiles.map(\.name)
    }

    /// The character folder names among `paths`, one per name whatever its
    /// capitals, sorted.
    static func characters(in paths: [String]) -> [String] {
        var seen: [String: String] = [:]
        for path in paths {
            let parts = path.split(separator: "/").map(String.init)
            guard let index = characterComponentIndex(parts) else { continue }
            let name = parts[index]
            if seen[name.lowercased()] == nil { seen[name.lowercased()] = name }
        }
        return seen.values.sorted { $0.lowercased() < $1.lowercased() }
    }

    // MARK: - Import

    /// A setup file unpacked and checked, ready to install.
    public struct Staged: Sendable {
        public let manifest: Manifest
        /// The unpacked folder; ``discard()`` removes it.
        public let folder: URL
        /// The files to install, relative to the data home.
        let paths: [String]

        var home: URL {
            folder.appendingPathComponent(SetupBundle.homeFolder, isDirectory: true)
        }

        public func discard(fileManager: FileManager = .default) {
            try? fileManager.removeItem(at: folder)
        }
    }

    /// Unpacks `archive` into a fresh temporary folder and checks it: the
    /// manifest, that every file inside is one the setup carries (no links,
    /// nothing outside the rules), and that each database is SQLite.
    public static func stage(_ archive: URL, fileManager: FileManager = .default) throws -> Staged {
        let folder = fileManager.temporaryDirectory
            .appendingPathComponent("proteles-setup-import-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            do {
                try BundleArchive.extract(archive, to: folder)
            } catch {
                throw BundleError.notASetupFile
            }
            let manifest = try readManifest(in: folder)
            let home = folder.appendingPathComponent(homeFolder, isDirectory: true)
            let paths = try checkedPaths(in: home, fileManager: fileManager)
            return Staged(manifest: manifest, folder: folder, paths: paths)
        } catch {
            try? fileManager.removeItem(at: folder)
            throw error
        }
    }

    static func readManifest(in folder: URL) throws -> Manifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(manifestName)),
              let manifest = try? decoder.decode(Manifest.self, from: data),
              manifest.format == format
        else { throw BundleError.notASetupFile }
        guard manifest.version <= Manifest.currentVersion else {
            throw BundleError.newerVersion(manifest.version)
        }
        return manifest
    }

    /// Every file under the unpacked `home`, each one the setup carries; a
    /// link or anything else fails the whole file.
    static func checkedPaths(in home: URL, fileManager: FileManager) throws -> [String] {
        let root = home.standardizedFileURL.path
        guard let walker = fileManager.enumerator(
            at: home,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        ) else { throw BundleError.notASetupFile }
        var paths: [String] = []
        for case let url as URL in walker {
            let path = String(url.standardizedFileURL.path.dropFirst(root.count + 1))
            let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey,
                .isDirectoryKey,
                .isSymbolicLinkKey
            ])
            if values?.isSymbolicLink == true { throw BundleError.unexpected(path) }
            if values?.isDirectory == true { continue }
            guard values?.isRegularFile == true, isCarried(path) else { throw BundleError.unexpected(path) }
            if path.hasPrefix("Databases/"), !BundleArchive.isSQLite(url), !isEmptyFile(url) {
                throw BundleError.notADatabase(path)
            }
            paths.append(path)
        }
        guard paths.contains("Settings/worlds.json") else { throw BundleError.notASetupFile }
        return paths.sorted()
    }

    private static func isEmptyFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 0
    }
}
