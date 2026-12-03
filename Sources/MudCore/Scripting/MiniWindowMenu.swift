import Foundation

/// A synchronous `WindowMenu` selection request from a miniwindow plugin.
/// MUSHclient encodes menus as a compact pipe-separated string; Proteles parses
/// that once in MudCore so headless tests and the macOS presenter share the same
/// semantics.
public struct MiniWindowMenuRequest: Sendable, Equatable {
    public enum HorizontalAlignment: String, Sendable {
        case left, center, right
    }

    public enum VerticalAlignment: String, Sendable {
        case top, center, bottom
    }

    public let pluginID: String
    public let windowName: String
    public let left: Int
    public let top: Int
    public let rawItems: String
    public let returnNumber: Bool
    public let horizontalAlignment: HorizontalAlignment
    public let verticalAlignment: VerticalAlignment
    public let items: [MiniWindowMenuItem]

    public init(
        pluginID: String,
        windowName: String,
        left: Int,
        top: Int,
        rawItems: String,
        returnNumber: Bool,
        horizontalAlignment: HorizontalAlignment,
        verticalAlignment: VerticalAlignment,
        items: [MiniWindowMenuItem]
    ) {
        self.pluginID = pluginID
        self.windowName = windowName
        self.left = left
        self.top = top
        self.rawItems = rawItems
        self.returnNumber = returnNumber
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.items = items
    }
}

/// One parsed `WindowMenu` item. `selectionIndex` is the 1-based ordinal among
/// enabled selectable items, matching MUSHclient's numeric-return mode.
public struct MiniWindowMenuItem: Sendable, Equatable {
    public let title: String
    public let selectionIndex: Int?
    public let checked: Bool
    public let disabled: Bool
    public let children: [MiniWindowMenuItem]

    public init(
        title: String,
        selectionIndex: Int? = nil,
        checked: Bool = false,
        disabled: Bool = false,
        children: [MiniWindowMenuItem] = []
    ) {
        self.title = title
        self.selectionIndex = selectionIndex
        self.checked = checked
        self.disabled = disabled
        self.children = children
    }

    public var isSeparator: Bool {
        title.isEmpty && selectionIndex == nil && children.isEmpty
    }
}

public struct MiniWindowMenuSelection: Sendable, Equatable {
    public let title: String
    public let index: Int

    public init(title: String, index: Int) {
        self.title = title
        self.index = index
    }
}

public typealias MiniWindowMenuProvider = @Sendable (MiniWindowMenuRequest) -> MiniWindowMenuSelection?
