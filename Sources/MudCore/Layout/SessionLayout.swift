import Foundation

/// The iOS session screen's peek state, kept per world (I5, #99; D-139):
/// which peek is open, and which peeks the player made tall. Where the
/// controls sit is per device instead (``ControlLayout``).
public struct SessionLayout: Sendable, Equatable {
    /// A panel on iOS, opened as a peek. Its own set rather than
    /// ``PanelKind``: iOS shows only some panels, and peeks will grow to
    /// lenses (I6). A room peek was tried and removed in the first sitting;
    /// room information returns as a lens (#100).
    public enum Panel: String, Sendable, CaseIterable, Identifiable {
        case channels
        case group
        case character
        /// Search and Destroy's hunt (D-144, #124). Its card fits its
        /// content; small and large are the panel's own, kept in ``tall``.
        case searchAndDestroy
        /// The room's mobs and how each cons (D-146).
        case consider
        /// The graphical map (I7, D-140).
        case map
        /// Aardwolf's drawn map (I7, D-140).
        case textMap

        public var id: String {
            rawValue
        }

        /// Whether its card fits its content (group, character, S&D,
        /// Consider) rather than taking a compact or tall height (channels, a
        /// running log).
        public var fitsContent: Bool {
            self != .channels && self != .map
        }

        /// The widest its card grows: the graphical map takes more room on an
        /// iPad than the others (D-140).
        public var maxCardWidth: Double {
            self == .map ? 600 : 420
        }

        /// Whether its card is square at both sizes: the map grows both ways.
        public var hasSquareCard: Bool {
            self == .map
        }

        /// The panel's title, on its card and for VoiceOver.
        public var title: String {
            switch self {
            case .channels: "Channels"
            case .group: "Group"
            case .character: "Character"
            case .searchAndDestroy: "Search & Destroy"
            case .consider: "Consider"
            case .map: "Map"
            case .textMap: "Text Map"
            }
        }
    }

    /// The peek that's open, if any; one at a time.
    public private(set) var openPeek: Panel?
    /// Peeks the player made tall; the rest open compact.
    public private(set) var tall: Set<Panel> = []

    public init() {}

    /// Opens `panel`'s peek, or closes it when it's the one open; opening
    /// another replaces the open one.
    public mutating func toggle(_ panel: Panel) {
        openPeek = openPeek == panel ? nil : panel
    }

    public mutating func close() {
        openPeek = nil
    }

    public func isTall(_ panel: Panel) -> Bool {
        tall.contains(panel)
    }

    public mutating func setTall(_ isTall: Bool, for panel: Panel) {
        if isTall {
            tall.insert(panel)
        } else {
            tall.remove(panel)
        }
    }
}

extension SessionLayout: Codable {
    private enum CodingKeys: String, CodingKey {
        case openPeek, tall
    }

    /// Tolerant: a missing field keeps its default and a panel this build
    /// doesn't know is dropped. Layouts saved by the first I5 build, with
    /// its dock, decode to the default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        openPeek = (try? container.decode(String.self, forKey: .openPeek)).flatMap(Panel.init(rawValue:))
        if let saved = try? container.decode([String].self, forKey: .tall) {
            tall = Set(saved.compactMap(Panel.init(rawValue:)))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(openPeek?.rawValue, forKey: .openPeek)
        try container.encode(tall.map(\.rawValue).sorted(), forKey: .tall)
    }
}

public extension SessionLayout {
    /// The defaults key for a world's layout.
    static func defaultsKey(world: UUID) -> String {
        "sessionLayout.\(world.uuidString)"
    }

    /// A world's saved layout, or the default when there's none or it can't
    /// be read.
    static func load(world: UUID, from defaults: UserDefaults = .standard) -> SessionLayout {
        guard let data = defaults.data(forKey: defaultsKey(world: world)),
              let layout = try? JSONDecoder().decode(SessionLayout.self, from: data)
        else { return SessionLayout() }
        return layout
    }

    /// Saves this layout as a world's.
    func save(world: UUID, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey(world: world))
    }
}
