import AppleArchive
import Foundation
import GRDB
import System

/// The `.protelesmap` file that carries a map from the Mac to an iPhone or
/// iPad (I7, #101; D-140): an Apple Archive of the shared `Aardwolf.db` and
/// every character's `Aardwolf-personal.db` (D-111), each a closed copy made
/// with `VACUUM INTO`, and a manifest.
///
/// Inside the archive:
/// ```
/// manifest.json
/// Aardwolf.db
/// characters/<character>/Aardwolf-personal.db
/// ```
public enum MapBundle {
    /// The file extension, and the uniform type both apps declare.
    public static let fileExtension = "protelesmap"
    public static let typeIdentifier = "com.proteles.map"

    static let manifestName = "manifest.json"
    static let sharedName = "Aardwolf.db"
    static let personalName = "Aardwolf-personal.db"
    static let charactersFolder = "characters"
    /// Under `Databases`: where an import keeps the files it replaced. Never a
    /// character.
    static let backupsFolder = "Backups"

    /// What the file holds, written first so an import can check it before
    /// trusting anything else.
    public struct Manifest: Codable, Equatable, Sendable {
        /// Always "protelesmap": a different file renamed fails here.
        public var format: String
        public var version: Int
        public var exportedAt: Date
        /// The characters whose personal maps are inside.
        public var characters: [String]

        public static let currentVersion = 1

        public init(exportedAt: Date, characters: [String]) {
            format = MapBundle.fileExtension
            version = Self.currentVersion
            self.exportedAt = exportedAt
            self.characters = characters
        }
    }

    public enum BundleError: Error, Equatable {
        case noMap
        case notAMapFile
        case newerVersion(Int)
        case badCharacterName(String)
        case missing(String)
        case notADatabase(String)
        case archive(String)
    }

    // MARK: - Export

    /// Writes `archive` from the databases in `databases` (the `Databases`
    /// folder): the shared map and each character folder's personal map.
    /// Each is copied with `VACUUM INTO`, a closed, consistent file, safe
    /// while the app is connected and writing.
    @discardableResult
    public static func export(
        from databases: URL,
        to archive: URL,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> Manifest {
        let shared = databases.appendingPathComponent(sharedName)
        guard fileManager.fileExists(atPath: shared.path) else { throw BundleError.noMap }

        let staging = fileManager.temporaryDirectory
            .appendingPathComponent("protelesmap-export-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        try closedCopy(of: shared, to: staging.appendingPathComponent(sharedName))
        var characters: [String] = []
        for character in try characterFolders(in: databases, fileManager: fileManager) {
            let personal = databases.appendingPathComponent(character, isDirectory: true)
                .appendingPathComponent(personalName)
            guard fileManager.fileExists(atPath: personal.path) else { continue }
            let folder = staging.appendingPathComponent(charactersFolder, isDirectory: true)
                .appendingPathComponent(character, isDirectory: true)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try closedCopy(of: personal, to: folder.appendingPathComponent(personalName))
            characters.append(character)
        }

        let manifest = Manifest(exportedAt: now, characters: characters)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: staging.appendingPathComponent(manifestName))

        if fileManager.fileExists(atPath: archive.path) {
            try fileManager.removeItem(at: archive)
        }
        try writeArchive(of: staging, to: archive)
        return manifest
    }

    /// A closed copy of a live SQLite database, `-wal` folded in.
    static func closedCopy(of source: URL, to destination: URL) throws {
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: source.path, configuration: configuration)
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "VACUUM INTO ?", arguments: [destination.path])
        }
        try queue.close()
    }

    /// The character folders in `Databases`: every subfolder, sorted.
    static func characterFolders(in databases: URL, fileManager: FileManager) throws -> [String] {
        try fileManager.contentsOfDirectory(
            at: databases,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        .map(\.lastPathComponent)
        .filter { isSafeCharacterName($0) && $0 != backupsFolder }
        .sorted()
    }

    /// A character name usable as one folder: no separators, no `.`/`..`,
    /// nothing hidden.
    static func isSafeCharacterName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && name != ".." && name.count <= 64
    }

    // MARK: - Import

    /// A map file unpacked and checked, ready to install.
    public struct Staged: Sendable {
        public let manifest: Manifest
        /// The unpacked folder; ``discard()`` removes it.
        public let folder: URL

        var shared: URL {
            folder.appendingPathComponent(MapBundle.sharedName)
        }

        func personal(_ character: String) -> URL {
            folder.appendingPathComponent(MapBundle.charactersFolder, isDirectory: true)
                .appendingPathComponent(character, isDirectory: true)
                .appendingPathComponent(MapBundle.personalName)
        }

        public func discard(fileManager: FileManager = .default) {
            try? fileManager.removeItem(at: folder)
        }
    }

    /// Unpacks `archive` into a fresh temporary folder and checks it: the
    /// manifest, the character names, and that every database it names is
    /// a regular file with an SQLite header. Nothing is installed yet.
    public static func stage(_ archive: URL, fileManager: FileManager = .default) throws -> Staged {
        let folder = fileManager.temporaryDirectory
            .appendingPathComponent("protelesmap-import-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try extractArchive(archive, to: folder)
            let manifest = try readManifest(in: folder)
            let staged = Staged(manifest: manifest, folder: folder)
            try checkDatabase(staged.shared, name: sharedName, fileManager: fileManager)
            for character in manifest.characters {
                try checkDatabase(
                    staged.personal(character),
                    name: "\(character)/\(personalName)",
                    fileManager: fileManager
                )
            }
            return staged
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
              manifest.format == fileExtension
        else { throw BundleError.notAMapFile }
        guard manifest.version <= Manifest.currentVersion else {
            throw BundleError.newerVersion(manifest.version)
        }
        if let bad = manifest.characters.first(where: { !isSafeCharacterName($0) }) {
            throw BundleError.badCharacterName(bad)
        }
        return manifest
    }

    /// A regular file (not a link) that starts with SQLite's header.
    static func checkDatabase(_ url: URL, name: String, fileManager _: FileManager) throws {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values?.isRegularFile == true, values?.isSymbolicLink != true else {
            throw BundleError.missing(name)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw BundleError.missing(name) }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: 16)) ?? Data()
        guard header == Data("SQLite format 3\u{0}".utf8) else { throw BundleError.notADatabase(name) }
    }

    // MARK: - Apple Archive

    static func writeArchive(of folder: URL, to archive: URL) throws {
        guard let file = ArchiveByteStream.fileStream(
            path: FilePath(archive.path),
            mode: .writeOnly,
            options: [.create, .truncate],
            permissions: FilePermissions(rawValue: 0o644)
        ) else { throw BundleError.archive("can't create \(archive.lastPathComponent)") }
        defer { try? file.close() }
        guard let compressed = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: file) else {
            throw BundleError.archive("can't compress")
        }
        defer { try? compressed.close() }
        guard let encoder = ArchiveStream.encodeStream(writingTo: compressed) else {
            throw BundleError.archive("can't encode")
        }
        defer { try? encoder.close() }
        // Type, path, data and modification time: no owners, links or flags.
        guard let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT,MTM") else {
            throw BundleError.archive("bad key set")
        }
        try encoder.writeDirectoryContents(archiveFrom: FilePath(folder.path), keySet: keys)
    }

    static func extractArchive(_ archive: URL, to folder: URL) throws {
        guard let file = ArchiveByteStream.fileStream(
            path: FilePath(archive.path),
            mode: .readOnly,
            options: [],
            permissions: FilePermissions(rawValue: 0o644)
        ) else { throw BundleError.notAMapFile }
        defer { try? file.close() }
        guard let decompressed = ArchiveByteStream.decompressionStream(readingFrom: file),
              let decoder = ArchiveStream.decodeStream(readingFrom: decompressed),
              let extractor = ArchiveStream.extractStream(
                  extractingTo: FilePath(folder.path),
                  flags: [.ignoreOperationNotPermitted]
              )
        else { throw BundleError.notAMapFile }
        defer {
            try? extractor.close()
            try? decoder.close()
            try? decompressed.close()
        }
        do {
            _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor)
        } catch {
            throw BundleError.notAMapFile
        }
    }
}
