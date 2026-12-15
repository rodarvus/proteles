import CoreGraphics

/// The map's zoom (#120): a scale from 0.4 to 3, changed by a pinch or by
/// the +/− steps.
///
/// `MagnifyGesture` reports each update as the total magnification since the
/// pinch began, so the pinch scales from the zoom it started at, and that
/// starting zoom holds still until the pinch ends. Moving it on every update
/// applied the total again on top of itself, which made a small pinch jump.
struct MapZoom: Equatable {
    static let range: ClosedRange<CGFloat> = 0.4...3

    private(set) var scale: CGFloat = 1
    /// The scale when the current pinch began; nil between pinches.
    private var pinchStart: CGFloat?

    /// One update of a pinch: `magnification` is the total since it began.
    mutating func pinch(_ magnification: CGFloat) {
        let start = pinchStart ?? scale
        pinchStart = start
        scale = Self.clamped(start * magnification)
    }

    mutating func endPinch() {
        pinchStart = nil
    }

    /// A step or a reset.
    mutating func set(_ value: CGFloat) {
        scale = Self.clamped(value)
        pinchStart = nil
    }

    private static func clamped(_ value: CGFloat) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
