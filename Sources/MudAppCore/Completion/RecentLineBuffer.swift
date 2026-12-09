import Foundation

/// A small bounded ring of recent output lines (plain text) — the word source
/// for Tab completion. A reference type so the scrollback subscription can
/// append without triggering a SwiftUI re-render of the window's root view.
@MainActor
public final class RecentLineBuffer {
    private var lines: [String] = []
    private let capacity: Int

    public init(capacity: Int = 250) {
        self.capacity = capacity
    }

    public func append(_ text: String) {
        lines.append(text)
        if lines.count > capacity {
            lines.removeFirst(lines.count - capacity)
        }
    }

    /// Oldest-first, as ``InputCompletion/harvestWords`` expects.
    public var snapshot: [String] {
        lines
    }
}
