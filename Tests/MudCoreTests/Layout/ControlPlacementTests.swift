import CoreGraphics
import Foundation
@testable import MudCore
import Testing

@Suite("ControlPlacement — the iOS movable groups (I5, D-139)")
struct ControlPlacementTests {
    private let area = CGRect(x: 10, y: 20, width: 1000, height: 800)
    private let size = CGSize(width: 200, height: 300)

    @Test("Each corner places the group flush in that corner of the area")
    func corners() {
        func origin(_ corner: ControlPlacement.Corner) -> CGPoint {
            ControlPlacement(corner: corner).frame(size: size, in: area).origin
        }
        #expect(origin(.topLeading) == CGPoint(x: 10, y: 20))
        #expect(origin(.topTrailing) == CGPoint(x: 810, y: 20))
        #expect(origin(.bottomLeading) == CGPoint(x: 10, y: 520))
        #expect(origin(.bottomTrailing) == CGPoint(x: 810, y: 520))
    }

    @Test("The offset is a fraction of the area, measured from the corner")
    func offsets() {
        let placement = ControlPlacement(corner: .bottomTrailing, dx: 0.1, dy: 0.25)
        #expect(placement.frame(size: size, in: area).origin == CGPoint(x: 710, y: 320))
    }

    @Test("A placement round-trips through a frame, anchored to the nearest corner")
    func fromFrame() {
        let frame = CGRect(x: 710, y: 120, width: 200, height: 300)
        let placement = ControlPlacement.at(frame, in: area)
        #expect(placement.corner == .topTrailing)
        #expect(placement.frame(size: size, in: area) == frame)
    }

    @Test("A corner placement keeps its corner when the area changes shape, as on rotation")
    func rotation() {
        let placement = ControlPlacement(corner: .topTrailing)
        let portrait = CGRect(x: 0, y: 0, width: 600, height: 1000)
        #expect(placement.frame(size: size, in: portrait).origin == CGPoint(x: 400, y: 0))
    }

    @Test("A group is clamped to stay whole in the area, and offsets to 0…1")
    func clamping() {
        let far = ControlPlacement(corner: .topLeading, dx: 5, dy: -2)
        #expect(far.dx == 1 && far.dy == 0)
        #expect(far.frame(size: size, in: area).origin == CGPoint(x: 810, y: 20))
        let small = CGRect(x: 0, y: 0, width: 150, height: 100)
        #expect(ControlPlacement(corner: .bottomTrailing).frame(size: size, in: small).origin == .zero)
        #expect(ControlPlacement(corner: .topLeading, dx: .nan).dx == 0)
    }

    @Test("Dragging snaps to the edges and centre lines within the threshold, and reports the guides")
    func snapping() {
        let near = ControlPlacement.snap(origin: CGPoint(x: 805, y: 275), size: size, in: area)
        #expect(near.origin == CGPoint(x: 810, y: 270))
        #expect(near.vertical == area.maxX)
        #expect(near.horizontal == area.midY)

        let free = ControlPlacement.snap(origin: CGPoint(x: 300, y: 100), size: size, in: area)
        #expect(free.origin == CGPoint(x: 300, y: 100))
        #expect(free.vertical == nil && free.horizontal == nil)

        let centre = ControlPlacement.snap(origin: CGPoint(x: 405, y: 100), size: size, in: area)
        #expect(centre.origin.x == area.midX - 100)
        #expect(centre.vertical == area.midX)
    }

    @Test("Layouts default per device, round-trip, and fall back to the defaults when unreadable or reset")
    func layout() throws {
        let defaults = try #require(UserDefaults(suiteName: "ControlPlacementTests-\(UUID().uuidString)"))
        #expect(ControlLayout.load(for: .pad, from: defaults) == .defaults(for: .pad))
        #expect(ControlLayout.defaults(for: .pad).actions.corner == .topTrailing)
        #expect(ControlLayout.defaults(for: .phone).actions.corner == .bottomTrailing)
        #expect(ControlLayout.defaults(for: .phone).rail.corner == .bottomLeading)

        var moved = ControlLayout.defaults(for: .pad)
        moved.rail = ControlPlacement(corner: .bottomLeading, dx: 0.2, dy: 0.1)
        moved.save(to: defaults)
        #expect(ControlLayout.load(for: .pad, from: defaults) == moved)

        defaults.set(
            Data(#"{"actions":{"corner":"middle","dx":0,"dy":0}}"#.utf8),
            forKey: ControlLayout.defaultsKey
        )
        #expect(ControlLayout.load(for: .phone, from: defaults) == .defaults(for: .phone))

        moved.save(to: defaults)
        ControlLayout.reset(from: defaults)
        #expect(ControlLayout.load(for: .pad, from: defaults) == .defaults(for: .pad))
    }
}
