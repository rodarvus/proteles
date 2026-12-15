import CoreGraphics
@testable import MudUI
import Testing

/// The map's pinch zoom (#120).
@Suite("MapZoom")
struct MapZoomTests {
    @Test("A pinch scales by its total magnification, however many updates report it")
    func pinchDoesNotCompound() {
        var zoom = MapZoom()
        for step in 1...10 {
            zoom.pinch(1 + CGFloat(step) * 0.01) // 1.01, 1.02, … 1.10 since the pinch began
        }
        zoom.endPinch()
        #expect(abs(zoom.scale - 1.1) < 0.0001)
    }

    @Test("The next pinch starts from where the last one, or a step, left the zoom")
    func pinchesChain() {
        var zoom = MapZoom()
        zoom.pinch(2)
        zoom.endPinch()
        zoom.pinch(1.25)
        zoom.endPinch()
        #expect(abs(zoom.scale - 2.5) < 0.0001)

        zoom.set(1)
        zoom.pinch(0.5)
        #expect(abs(zoom.scale - 0.5) < 0.0001)
    }

    @Test("Zoom stays between 0.4 and 3")
    func clamps() {
        var zoom = MapZoom()
        zoom.pinch(10)
        #expect(zoom.scale == 3)
        zoom.endPinch()
        zoom.set(0.1)
        #expect(zoom.scale == 0.4)
    }
}
