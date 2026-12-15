import CoreGraphics

/// Where an iOS peek card opens (I5, #99; D-139): beside the peek rail,
/// growing toward the centre of the output area, and never over the movement
/// pad, which must keep working while the card is open.
public enum PeekCardPlacement {
    /// The card's height as a share of the area: compact, or tall.
    public static let compactShare: CGFloat = 0.45
    public static let tallShare: CGFloat = 0.8
    /// The widest a card grows; a phone's is narrower anyway.
    public static let maxWidth: CGFloat = 420
    /// The smallest card worth cutting down to before giving up and
    /// overlapping the pad.
    public static let minimumSize = CGSize(width: 200, height: 140)
    /// The narrowest a card fitting its content gets: room for its title and
    /// its close button.
    public static let minimumFitWidth: CGFloat = 220

    /// The card's frame in `area`, beside `rail`, clear of `pad` where it
    /// can be: first as it opens, then moved up or down past the pad, then
    /// cut to the largest part beside the pad. If nothing clears it, the card
    /// keeps its place over the pad.
    ///
    /// A card given `fitting`, its content's size, is that size instead,
    /// within the widest and the tall height (the group and character
    /// peeks); `tall` then doesn't apply. A `square` card (the map) is as
    /// wide as it is high, at either size, within the widest.
    public static func frame(
        beside rail: CGRect,
        avoiding pad: CGRect?,
        in area: CGRect,
        tall: Bool,
        fitting content: CGSize? = nil,
        maxWidth: CGFloat = PeekCardPlacement.maxWidth,
        square: Bool = false,
        gap: CGFloat = 8
    ) -> CGRect {
        let leading = rail.midX <= area.midX
        let top = rail.midY <= area.midY
        let widest = max(0, min(maxWidth, area.width - rail.width - gap))
        let width: CGFloat
        let height: CGFloat
        if let content {
            width = min(widest, max(minimumFitWidth, content.width.rounded(.up)))
            height = min(area.height, (area.height * tallShare).rounded(), content.height.rounded(.up))
        } else {
            let high = min(area.height, (area.height * (tall ? tallShare : compactShare)).rounded())
            width = square ? min(widest, high) : widest
            height = square ? width : high
        }
        let origin = CGPoint(
            x: leading ? rail.maxX + gap : rail.minX - gap - width,
            y: top ? rail.minY : rail.maxY - height
        )
        let card = clamped(CGRect(origin: origin, size: CGSize(width: width, height: height)), in: area)
        guard let pad = pad?.insetBy(dx: -gap, dy: -gap), card.intersects(pad) else { return card }

        // Moved: above or below the pad, the same size, the nearer first.
        let moved = [
            CGRect(x: card.minX, y: pad.minY - card.height, width: card.width, height: card.height),
            CGRect(x: card.minX, y: pad.maxY, width: card.width, height: card.height)
        ]
        .filter { area.contains($0) }
        .min { abs($0.minY - card.minY) < abs($1.minY - card.minY) }
        if let moved { return moved }

        // Cut: the largest part of the card beside the pad.
        let cuts = [
            CGRect(x: card.minX, y: card.minY, width: card.width, height: pad.minY - card.minY),
            CGRect(x: card.minX, y: pad.maxY, width: card.width, height: card.maxY - pad.maxY),
            CGRect(x: card.minX, y: card.minY, width: pad.minX - card.minX, height: card.height),
            CGRect(x: pad.maxX, y: card.minY, width: card.maxX - pad.maxX, height: card.height)
        ]
        .filter { $0.width >= minimumSize.width && $0.height >= minimumSize.height }
        .max { $0.width * $0.height < $1.width * $1.height }
        return cuts ?? card
    }

    private static func clamped(_ rect: CGRect, in area: CGRect) -> CGRect {
        CGRect(
            x: max(area.minX, min(rect.minX, area.maxX - rect.width)),
            y: max(area.minY, min(rect.minY, area.maxY - rect.height)),
            width: rect.width,
            height: rect.height
        )
    }
}
