import CoreGraphics
import Foundation

/// Where a movable group of iOS controls sits (I5, #99; D-139): its nearest
/// corner of the output area, and its offset from that corner as fractions of
/// the area's width and height. Anchoring to a corner keeps a group the
/// player put top-right top-right through rotation and Stage Manager resizes.
public struct ControlPlacement: Sendable, Equatable {
    public enum Corner: String, Sendable, CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var isTrailing: Bool {
            self == .topTrailing || self == .bottomTrailing
        }

        var isBottom: Bool {
            self == .bottomLeading || self == .bottomTrailing
        }
    }

    public let corner: Corner
    /// From the corner's vertical edge to the group's, as a fraction of the
    /// area's width, in 0…1.
    public let dx: Double
    /// From the corner's horizontal edge to the group's, as a fraction of the
    /// area's height, in 0…1.
    public let dy: Double

    public init(corner: Corner, dx: Double = 0, dy: Double = 0) {
        self.corner = corner
        self.dx = Self.unit(dx)
        self.dy = Self.unit(dy)
    }

    /// The group's frame for its size in `area`, clamped so it stays whole
    /// inside the area. A group larger than the area is pinned to the area's
    /// top-leading corner.
    public func frame(size: CGSize, in area: CGRect) -> CGRect {
        let x = corner.isTrailing ? area.maxX - dx * area.width - size.width : area.minX + dx * area.width
        let y = corner.isBottom ? area.maxY - dy * area.height - size.height : area.minY + dy * area.height
        return CGRect(origin: Self.clamped(CGPoint(x: x, y: y), size: size, in: area), size: size)
    }

    /// The placement for a group at `frame` in `area`, anchored to the corner
    /// nearest the group's centre.
    public static func at(_ frame: CGRect, in area: CGRect) -> ControlPlacement {
        guard area.width > 0, area.height > 0 else { return ControlPlacement(corner: .topLeading) }
        let origin = clamped(frame.origin, size: frame.size, in: area)
        let trailing = origin.x + frame.width / 2 > area.midX
        let bottom = origin.y + frame.height / 2 > area.midY
        let dx = trailing ? area.maxX - origin.x - frame.width : origin.x - area.minX
        let dy = bottom ? area.maxY - origin.y - frame.height : origin.y - area.minY
        let corner: Corner = switch (trailing, bottom) {
        case (false, false): .topLeading
        case (true, false): .topTrailing
        case (false, true): .bottomLeading
        case (true, true): .bottomTrailing
        }
        return ControlPlacement(corner: corner, dx: dx / area.width, dy: dy / area.height)
    }

    /// A dragged group's origin, snapped to the area's edges and centre lines
    /// when within `threshold` points of one, and clamped into the area.
    /// `guides` names the lines it snapped to, for arrange mode to draw.
    public struct Snap: Sendable, Equatable {
        public let origin: CGPoint
        /// The vertical line snapped to (an x), if any.
        public let vertical: CGFloat?
        /// The horizontal line snapped to (a y), if any.
        public let horizontal: CGFloat?
    }

    public static func snap(
        origin: CGPoint,
        size: CGSize,
        in area: CGRect,
        threshold: CGFloat = 12
    ) -> Snap {
        let point = clamped(origin, size: size, in: area)
        let xs: [(origin: CGFloat, line: CGFloat)] = [
            (area.minX, area.minX), (area.maxX - size.width, area.maxX), (
                area.midX - size.width / 2,
                area.midX
            )
        ]
        let ys: [(origin: CGFloat, line: CGFloat)] = [
            (area.minY, area.minY), (area.maxY - size.height, area.maxY), (
                area.midY - size.height / 2,
                area.midY
            )
        ]
        let x = xs.min { abs($0.origin - point.x) < abs($1.origin - point.x) }
        let y = ys.min { abs($0.origin - point.y) < abs($1.origin - point.y) }
        let snapX = x.flatMap { abs($0.origin - point.x) <= threshold ? $0 : nil }
        let snapY = y.flatMap { abs($0.origin - point.y) <= threshold ? $0 : nil }
        let snapped = CGPoint(x: snapX?.origin ?? point.x, y: snapY?.origin ?? point.y)
        return Snap(
            origin: clamped(snapped, size: size, in: area),
            vertical: snapX?.line,
            horizontal: snapY?.line
        )
    }

    static func clamped(_ origin: CGPoint, size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(
            x: max(area.minX, min(origin.x, area.maxX - size.width)),
            y: max(area.minY, min(origin.y, area.maxY - size.height))
        )
    }

    private static func unit(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

extension ControlPlacement: Codable {
    private enum CodingKeys: String, CodingKey { case corner, dx, dy }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let corner = try Corner(rawValue: container.decode(String.self, forKey: .corner)) else {
            throw DecodingError.dataCorruptedError(
                forKey: .corner, in: container, debugDescription: "Unknown corner"
            )
        }
        try self.init(
            corner: corner,
            dx: container.decode(Double.self, forKey: .dx),
            dy: container.decode(Double.self, forKey: .dy)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(corner.rawValue, forKey: .corner)
        try container.encode(dx, forKey: .dx)
        try container.encode(dy, forKey: .dy)
    }
}

/// Where the iOS session screen's two movable groups sit (D-139): the action
/// group (the button column with the pad) and the peek rail. Saved per
/// device, not per world: it's about the player's hands.
public struct ControlLayout: Sendable, Equatable, Codable {
    public enum Device: Sendable {
        case phone, pad
    }

    public var actions: ControlPlacement
    public var rail: ControlPlacement

    public init(actions: ControlPlacement, rail: ControlPlacement) {
        self.actions = actions
        self.rail = rail
    }

    /// The defaults: bottom-right and bottom-left on a phone, where a
    /// one-handed thumb reaches; top-right and top-left on an iPad, where
    /// hands holding it rest and the newest output stays uncovered.
    public static func defaults(for device: Device) -> ControlLayout {
        switch device {
        case .phone:
            ControlLayout(
                actions: ControlPlacement(corner: .bottomTrailing),
                rail: ControlPlacement(corner: .bottomLeading)
            )
        case .pad:
            ControlLayout(
                actions: ControlPlacement(corner: .topTrailing),
                rail: ControlPlacement(corner: .topLeading)
            )
        }
    }

    public static let defaultsKey = "controlLayout.v1"

    /// The saved layout, or the device's defaults when there's none or it
    /// can't be read.
    public static func load(for device: Device, from defaults: UserDefaults = .standard) -> ControlLayout {
        guard let data = defaults.data(forKey: defaultsKey),
              let layout = try? JSONDecoder().decode(ControlLayout.self, from: data)
        else { return .defaults(for: device) }
        return layout
    }

    public func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    /// Forget the player's arrangement: back to the device's defaults.
    public static func reset(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
