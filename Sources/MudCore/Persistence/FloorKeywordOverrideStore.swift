import Foundation
import GRDB

/// The player's own names for floor items (S0b item 7, #84;
/// `docs/plans/S0B_ITEM7_PROPOSAL.md` §3.4): the first layer of
/// ``FloorKeywordBook``. The same shape as ``MobKeywordOverrideStore``: one
/// small table in the shared Databases folder, keyed by area and
/// **lowercased** description. The file is created on the first save, not
/// on load.
public struct FloorKeywordOverrideStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Documents/Proteles/Databases/FloorKeywords.db`, or nil if the
    /// folder can't be resolved.
    public static func standard() -> Self? {
        (try? ProtelesPaths.databasesDirectory())
            .map { Self(url: $0.appendingPathComponent("FloorKeywords.db")) }
    }

    /// Every saved name, `area → lowercased description → keyword`; `[:]`
    /// when the file doesn't exist yet or can't be read.
    public func load(fileManager: FileManager = .default) -> [String: [String: String]] {
        guard fileManager.fileExists(atPath: url.path),
              let rows = try? openQueue().read({ db in
                  try Row.fetchAll(db, sql: "SELECT area, description, keyword FROM floor_keyword_overrides")
              })
        else { return [:] }
        var map: [String: [String: String]] = [:]
        for row in rows {
            guard let area: String = row["area"], let description: String = row["description"],
                  let keyword: String = row["keyword"] else { continue }
            map[area, default: [:]][description] = keyword
        }
        return map
    }

    /// Set (or, with `nil`, clear) the keyword for the item described as
    /// `description` in `area`.
    public func save(
        _ keyword: String?,
        for description: String,
        area: String,
        at date: Date = Date()
    ) throws {
        try openQueue().write { db in
            if let keyword {
                try db.execute(
                    sql: """
                    INSERT OR REPLACE INTO floor_keyword_overrides (area, description, keyword, updated_at)
                    VALUES (?, ?, ?, ?)
                    """,
                    arguments: [area, description.lowercased(), keyword, date.timeIntervalSince1970]
                )
            } else {
                try db.execute(
                    sql: "DELETE FROM floor_keyword_overrides WHERE area = ? AND description = ?",
                    arguments: [area, description.lowercased()]
                )
            }
        }
    }

    private func openQueue() throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.prepareDatabase { try $0.execute(sql: "PRAGMA busy_timeout = 2000") }
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        try queue.write { db in
            try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS floor_keyword_overrides (
                area TEXT NOT NULL,
                description TEXT NOT NULL,
                keyword TEXT NOT NULL,
                updated_at REAL NOT NULL,
                PRIMARY KEY (area, description)
            )
            """)
        }
        return queue
    }
}
