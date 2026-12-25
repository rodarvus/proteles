import Foundation

/// What the setup file carries (D-142; `docs/plans/I8_SETUP_TRANSFER_PROPOSAL.md`
/// §4.2–4.3), as a rule over paths relative to the data home.
extension SetupBundle {
    /// One file the setup carries.
    struct Item: Equatable, Sendable {
        /// Relative to the data home, `/`-separated.
        let path: String
        /// A database: travels as a closed copy, and is checked on import.
        let isDatabase: Bool
    }

    /// The `Settings/` files that travel; the Mac's own preferences don't.
    static let settingsFiles: Set = [
        "worlds.json", "plugin-library.json", "coreFeatures.json", "themes.json",
        "soundpack.json", "notification-rules.json", "notification-switches.json"
    ]
    /// The `State/` folders whose files travel.
    static let stateFolders: Set = ["variables", "modules", "plugins", "characters"]
    /// Per-device: the keypad (iOS has the movement pad). The button bar
    /// travels: on iOS buttons are the one quick command, and the Mac's
    /// macros join them (D-143).
    static let deviceScriptFiles: Set = ["keypad.json"]
    /// Where the setup's character folders sit: `Scripts/<c>`, `Databases/<c>`
    /// and `Plugins/<plugin>/data/<c>`. Nil for paths with none.
    static func characterComponentIndex(_ components: [String]) -> Int? {
        switch components.first {
        case "Scripts" where components.count > 2 && components[1] != sharedScriptsFolder: 1
        case "Databases" where components.count > 2: 1
        case "Plugins" where components.count > 4 && components[2] == "data": 3
        default: nil
        }
    }

    static let sharedScriptsFolder = "_shared"

    /// Whether the file at `path` travels. Directories aren't judged; a file
    /// travels or not on its own path.
    static func isCarried(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let name = parts.last, parts.count >= 2, parts.allSatisfy(isPlainComponent),
              !isScratch(name)
        else { return false }
        switch parts[0] {
        case "Settings":
            return parts.count == 2 && settingsFiles.contains(name)
        case "Scripts":
            return !deviceScriptFiles.contains(name)
        case "Plugins", "MapImages", "Sounds":
            return true
        case "Databases":
            if parts.count == 2 { return name == "Aardwolf.db" || name == "SnDdb.db" }
            // A character's own databases, at its folder's top level, plainly
            // named: `dinv.db`, not `dinv.backup-2026.db` or `dinv.db.bak`.
            return parts.count == 3 && parts[1] != backupsFolder && isPlainDatabaseName(name)
        case "State":
            if parts.count == 2 { return name == "bigmaps.json" }
            return parts.count == 3 && stateFolders.contains(parts[1]) && name.hasSuffix(".json")
        default:
            return false
        }
    }

    /// Whether `path` is a database (travels as a closed copy).
    static func isDatabasePath(_ path: String) -> Bool {
        path.hasPrefix("Databases/") || path.hasSuffix(".db") || path.hasSuffix(".sqlite")
    }

    /// Every file under `home` the setup carries, sorted by path. Walks only
    /// the areas it carries, each on its own, so recordings and logs are
    /// never touched.
    static func items(in home: URL, fileManager: FileManager = .default) -> [Item] {
        let root = home.standardizedFileURL.path
        var items: [Item] = []
        for area in carriedAreas.sorted() {
            guard let walker = fileManager.enumerator(
                at: home.appendingPathComponent(area, isDirectory: true),
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in walker {
                let full = url.standardizedFileURL.path
                guard full.hasPrefix(root + "/") else { continue }
                let path = String(full.dropFirst(root.count + 1))
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values?.isRegularFile == true, values?.isSymbolicLink != true, isCarried(path) else {
                    continue
                }
                let isDatabase = isDatabasePath(path) && BundleArchive.isSQLite(url)
                items.append(Item(path: path, isDatabase: isDatabase))
            }
        }
        return items.sorted { $0.path < $1.path }
    }

    static let carriedAreas: Set = [
        "Settings",
        "Scripts",
        "Plugins",
        "Databases",
        "State",
        "MapImages",
        "Sounds"
    ]

    /// Not empty, not hidden, not `.`/`..`, no separators.
    private static func isPlainComponent(_ part: String) -> Bool {
        !part.isEmpty && !part.hasPrefix(".") && !part.contains("\\") && part.count <= 255
    }

    /// Temporary and journal files never travel: SQLite's `-wal`/`-shm`/
    /// `-journal` (folded into the closed copy) and the safe-write scratch
    /// files (`x.json.sb-1234-abcd`).
    private static func isScratch(_ name: String) -> Bool {
        name.hasSuffix("-wal") || name.hasSuffix("-shm") || name.hasSuffix("-journal")
            || name.contains(".sb-")
    }

    /// `name.db` with no other dot.
    private static func isPlainDatabaseName(_ name: String) -> Bool {
        name.hasSuffix(".db") && name.split(separator: ".").count == 2
    }
}
