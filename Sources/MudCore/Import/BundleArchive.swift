import AppleArchive
import Foundation
import GRDB
import System

/// The archive side of the Mac→device setup file (`SetupBundle`, I8; first
/// built for I7's map file): closed SQLite copies, an SQLite header check,
/// and an LZFSE Apple Archive of a folder written and read back.
enum BundleArchive {
    enum Failure: Error, Equatable {
        /// The archive couldn't be written; the detail says which step.
        case write(String)
        /// The file isn't an archive this app can read.
        case read
    }

    /// A closed copy of a live SQLite database, `-wal` folded in: `VACUUM
    /// INTO`, consistent and safe while the app is connected and writing.
    static func closedCopy(of source: URL, to destination: URL) throws {
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: source.path, configuration: configuration)
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "VACUUM INTO ?", arguments: [destination.path])
        }
        try queue.close()
    }

    /// SQLite's 16-byte file header.
    static let sqliteHeader = Data("SQLite format 3\u{0}".utf8)

    /// Whether `url` is a regular file (not a link) that starts with SQLite's
    /// header.
    static func isSQLite(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values?.isRegularFile == true, values?.isSymbolicLink != true,
              let handle = try? FileHandle(forReadingFrom: url)
        else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 16)) == sqliteHeader
    }

    static func write(_ folder: URL, to archive: URL) throws {
        guard let file = ArchiveByteStream.fileStream(
            path: FilePath(archive.path),
            mode: .writeOnly,
            options: [.create, .truncate],
            permissions: FilePermissions(rawValue: 0o644)
        ) else { throw Failure.write("can't create \(archive.lastPathComponent)") }
        defer { try? file.close() }
        guard let compressed = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: file) else {
            throw Failure.write("can't compress")
        }
        defer { try? compressed.close() }
        guard let encoder = ArchiveStream.encodeStream(writingTo: compressed) else {
            throw Failure.write("can't encode")
        }
        defer { try? encoder.close() }
        // Type, path, data and modification time: no owners, links or flags.
        guard let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT,MTM") else {
            throw Failure.write("bad key set")
        }
        try encoder.writeDirectoryContents(archiveFrom: FilePath(folder.path), keySet: keys)
    }

    static func extract(_ archive: URL, to folder: URL) throws {
        guard let file = ArchiveByteStream.fileStream(
            path: FilePath(archive.path),
            mode: .readOnly,
            options: [],
            permissions: FilePermissions(rawValue: 0o644)
        ) else { throw Failure.read }
        defer { try? file.close() }
        guard let decompressed = ArchiveByteStream.decompressionStream(readingFrom: file),
              let decoder = ArchiveStream.decodeStream(readingFrom: decompressed),
              let extractor = ArchiveStream.extractStream(
                  extractingTo: FilePath(folder.path),
                  flags: [.ignoreOperationNotPermitted]
              )
        else { throw Failure.read }
        defer {
            try? extractor.close()
            try? decoder.close()
            try? decompressed.close()
        }
        do {
            _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor)
        } catch {
            throw Failure.read
        }
    }
}
