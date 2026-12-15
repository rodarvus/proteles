import CoreGraphics
@testable import MudCore
import Testing

@Suite("PeekCardPlacement — where an iOS peek card opens (I5, D-139)")
struct PeekCardPlacementTests {
    @Test(
        "iPad defaults: beside the rail at the top-left, toward the centre, clear of the pad at the top-right"
    )
    func ipad() {
        let area = CGRect(x: 8, y: 8, width: 1000, height: 880)
        let rail = CGRect(x: 8, y: 8, width: 44, height: 200)
        let pad = CGRect(x: 844, y: 360, width: 164, height: 164)
        let card = PeekCardPlacement.frame(beside: rail, avoiding: pad, in: area, tall: false)
        #expect(card.minX == rail.maxX + 8)
        #expect(card.minY == rail.minY)
        #expect(card.width == PeekCardPlacement.maxWidth)
        #expect(card.height == 396)
        #expect(!card.intersects(pad))
    }

    @Test("A rail on the trailing side opens the card to its left; at the bottom, the card grows upward")
    func trailingBottom() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rail = CGRect(x: 956, y: 600, width: 44, height: 200)
        let card = PeekCardPlacement.frame(beside: rail, avoiding: nil, in: area, tall: true)
        #expect(card.maxX == rail.minX - 8)
        #expect(card.maxY == rail.maxY)
        #expect(card.height == 640)
    }

    @Test("Phone defaults: a card that would cover the pad moves up above it, keeping its size")
    func phoneMovesUp() {
        let area = CGRect(x: 8, y: 8, width: 386, height: 640)
        let rail = CGRect(x: 8, y: 448, width: 44, height: 200)
        let pad = CGRect(x: 230, y: 484, width: 164, height: 164)
        let card = PeekCardPlacement.frame(beside: rail, avoiding: pad, in: area, tall: false)
        #expect(!card.intersects(pad.insetBy(dx: -8, dy: -8)))
        #expect(card.height == 288)
        #expect(card.maxY == pad.minY - 8)
        #expect(area.contains(card))
    }

    @Test("When moving can't clear the pad, the card is cut to the largest part beside it")
    func cut() {
        let area = CGRect(x: 0, y: 0, width: 400, height: 500)
        let rail = CGRect(x: 0, y: 0, width: 44, height: 200)
        let pad = CGRect(x: 236, y: 150, width: 164, height: 164)
        let card = PeekCardPlacement.frame(beside: rail, avoiding: pad, in: area, tall: true)
        #expect(!card.intersects(pad.insetBy(dx: -8, dy: -8)))
        #expect(card.width >= PeekCardPlacement.minimumSize.width)
        #expect(card.height >= PeekCardPlacement.minimumSize.height)
    }

    @Test(
        "A card fitting its content takes its size, within the widest, the narrowest and the tall height"
    )
    func fitting() {
        let area = CGRect(x: 8, y: 8, width: 1000, height: 880)
        let rail = CGRect(x: 8, y: 8, width: 44, height: 200)
        func card(_ content: CGSize) -> CGRect {
            PeekCardPlacement.frame(beside: rail, avoiding: nil, in: area, tall: false, fitting: content)
        }
        #expect(card(CGSize(width: 300, height: 180)).size == CGSize(width: 300, height: 180))
        #expect(card(CGSize(width: 100, height: 60)).width == PeekCardPlacement.minimumFitWidth)
        #expect(card(CGSize(width: 900, height: 2000)).size == CGSize(
            width: PeekCardPlacement.maxWidth,
            height: 704
        ))
        #expect(card(CGSize(width: 300.4, height: 180.2)).size == CGSize(width: 301, height: 181))
    }

    @Test("With no room to clear the pad, the card keeps its place")
    func noRoom() {
        let area = CGRect(x: 0, y: 0, width: 300, height: 260)
        let rail = CGRect(x: 0, y: 0, width: 44, height: 200)
        let pad = CGRect(x: 60, y: 40, width: 164, height: 164)
        let card = PeekCardPlacement.frame(beside: rail, avoiding: pad, in: area, tall: false)
        #expect(card.minX == 52)
        #expect(card.intersects(pad))
    }

    @Test("A square card (the map) is as wide as it is high, small or large, within the widest")
    func square() {
        let area = CGRect(x: 8, y: 8, width: 1300, height: 760)
        let rail = CGRect(x: 8, y: 8, width: 44, height: 200)
        func card(tall: Bool, maxWidth: CGFloat = 600) -> CGRect {
            PeekCardPlacement.frame(
                beside: rail, avoiding: nil, in: area, tall: tall, maxWidth: maxWidth, square: true
            )
        }
        #expect(card(tall: false).size == CGSize(width: 342, height: 342))
        #expect(card(tall: true).size == CGSize(width: 600, height: 600))
        #expect(card(tall: true, maxWidth: 300).size == CGSize(width: 300, height: 300))
    }
}
