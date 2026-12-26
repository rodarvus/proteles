import CoreText
import Foundation
import MudCore
#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKit)
    import UIKit
#endif

/// Renders a ``Line`` into an `NSAttributedString` suitable for appending
/// to an `NSTextStorage`. Shared by the macOS and iOS output views: fonts and
/// colours are ``PlatformFont`` and ``PlatformColor``.
///
/// Construction is per-view, not per-line: the builder caches the four
/// font variants (regular / bold / italic / bold-italic) up front so the
/// per-line work is just attribute assignment.
///
/// Reverse video (SGR 7) is rendered by swapping the resolved foreground
/// and background at attribute-application time. SGR 8 (conceal) is not
/// honoured.
public struct AttributedStringBuilder {
    public let palette: ColorPalette

    private let fonts: Fonts
    /// For lines marked ``Line/fitsWidth``, when they need a smaller size.
    private let fittedFonts: Fonts?

    /// The four variants of one size.
    private struct Fonts {
        let regular: PlatformFont
        let bold: PlatformFont
        let italic: PlatformFont
        let boldItalic: PlatformFont

        init(_ base: PlatformFont) {
            regular = base
            bold = AttributedStringBuilder.font(base, withTraits: AttributedStringBuilder.boldTrait)
            italic = AttributedStringBuilder.font(base, withTraits: AttributedStringBuilder.italicTrait)
            boldItalic = AttributedStringBuilder.font(
                base, withTraits: [AttributedStringBuilder.boldTrait, AttributedStringBuilder.italicTrait]
            )
        }

        func variant(bold isBold: Bool, italic isItalic: Bool) -> PlatformFont {
            switch (isBold, isItalic) {
            case (false, false): regular
            case (true, false): bold
            case (false, true): italic
            case (true, true): boldItalic
            }
        }
    }

    /// `fittedWidth`: the width the text has, for lines marked
    /// ``Line/fitsWidth`` to be drawn small enough for (#127). Nil draws them
    /// like any other.
    public init(palette: ColorPalette, font: PlatformFont, fittedWidth: CGFloat? = nil) {
        self.palette = palette
        // Strip ligatures at the font level so programming fonts (Fira Code,
        // Cascadia, Monaspace, JetBrains Mono) never fuse a MUD's `==`/`->`/
        // `<=`/`=====` into glyphs. The `.ligature = 0` run attribute only
        // covers `liga`/`clig`; code ligatures live under `calt`, so we must
        // disable the features on the font itself. The bold/italic variants
        // derive from this base and inherit the setting.
        let base = Self.disablingLigatures(Self.usable(font))
        fonts = Fonts(base)
        fittedFonts = fittedWidth.flatMap { Self.fitted(base, width: $0) }.map(Fonts.init)
    }

    /// `font` at the size where ``Line/fittedColumns`` fit in `width`, or nil
    /// when they already do.
    private static func fitted(_ font: PlatformFont, width: CGFloat) -> PlatformFont? {
        let row = String(repeating: "0", count: Line.fittedColumns)
        let needed = (row as NSString).size(withAttributes: [.font: font]).width
        guard width > 0, needed > width else { return nil }
        // A hair under, so rounding can't push the last column over.
        let size = font.pointSize * width / needed * 0.995
        #if canImport(AppKit)
            return PlatformFont(descriptor: font.fontDescriptor, size: size)
        #else
            return font.withSize(size)
        #endif
    }

    /// The point size of the fallback font, matching the output view's default.
    static let fallbackPointSize: CGFloat = 13

    /// `font`, or Menlo at ``fallbackPointSize`` when the platform handed us a
    /// nil font.
    ///
    /// AppKit's `monospacedSystemFont(ofSize:weight:)` is declared non-null,
    /// yet it has been caught returning nil: in a test process under CPU load,
    /// on the main thread, about one launch in a hundred. Stored as-is, that
    /// nil aborted the process at the first `addAttribute(.font, …)` in
    /// ``build(_:)``. Why AppKit returns it is unknown.
    ///
    /// The bit-cast to an Optional is how Swift can see a nil its type says
    /// can't exist; a plain `== nil` on the non-optional is folded away. This
    /// runs once per builder, never per line.
    private static func usable(_ font: PlatformFont) -> PlatformFont {
        if let font = unsafeBitCast(font, to: PlatformFont?.self) { return font }
        let menlo = CTFontCreateWithName("Menlo" as CFString, fallbackPointSize, nil)
        return unsafeBitCast(menlo, to: PlatformFont.self) // CTFont is toll-free bridged
    }

    #if canImport(AppKit)
        static let boldTrait: PlatformFontTraits = .bold
        static let italicTrait: PlatformFontTraits = .italic
    #else
        static let boldTrait: PlatformFontTraits = .traitBold
        static let italicTrait: PlatformFontTraits = .traitItalic
    #endif

    /// A copy of `font` with common + contextual ligatures and contextual
    /// alternates (`liga`/`clig`/`calt`) turned off — the terminal-correct
    /// rendering for any monospaced font.
    private static func disablingLigatures(_ font: PlatformFont) -> PlatformFont {
        #if canImport(AppKit)
            let off: [[NSFontDescriptor.FeatureKey: Int]] = [
                [.typeIdentifier: kLigaturesType, .selectorIdentifier: kCommonLigaturesOffSelector],
                [.typeIdentifier: kLigaturesType, .selectorIdentifier: kContextualLigaturesOffSelector],
                [
                    .typeIdentifier: kContextualAlternatesType,
                    .selectorIdentifier: kContextualAlternatesOffSelector
                ]
            ]
            let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: off])
            return PlatformFont(descriptor: descriptor, size: font.pointSize) ?? font
        #else
            let off: [[UIFontDescriptor.FeatureKey: Int]] = [
                [.type: kLigaturesType, .selector: kCommonLigaturesOffSelector],
                [.type: kLigaturesType, .selector: kContextualLigaturesOffSelector],
                [.type: kContextualAlternatesType, .selector: kContextualAlternatesOffSelector]
            ]
            let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: off])
            return PlatformFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    /// Build an attributed string for `line`, ending with a single
    /// line-feed so that successive appends to `NSTextStorage` produce
    /// distinct visual lines.
    public func build(_ line: Line) -> NSAttributedString {
        let plain = line.text + "\n"
        let result = NSMutableAttributedString(string: plain)
        let fullRange = NSRange(location: 0, length: (plain as NSString).length)

        let fonts = line.fitsWidth ? fittedFonts ?? fonts : fonts

        // Default attributes for the whole line, overridden by run-level
        // attributes below.
        result.addAttribute(.font, value: fonts.regular, range: fullRange)
        result.addAttribute(
            .foregroundColor,
            value: PlatformColor(palette.defaultForeground),
            range: fullRange
        )

        for run in line.runs {
            let nsRange = NSRange(
                location: run.utf16Range.lowerBound,
                length: run.utf16Range.count
            )
            apply(style: run.style, fonts: fonts, to: result, range: nsRange)
            if let link = run.link {
                Self.applyLink(link, to: result, range: nsRange)
            }
        }

        return result
    }

    // MARK: - Private

    private func apply(
        style: StyleAttributes,
        fonts: Fonts,
        to attributed: NSMutableAttributedString,
        range: NSRange
    ) {
        // Stash the original StyleAttributes so "Copy with Colour
        // Codes" can read it back without lossy NSColor inversion.
        attributed.addAttribute(
            .protelesStyle,
            value: ProtelesStyleAttribute(style),
            range: range
        )

        let font = fonts.variant(bold: style.bold, italic: style.italic)
        attributed.addAttribute(.font, value: font, range: range)
        // No ligatures in the output: a MUD's prompts, ASCII map, and framed
        // tables are full of `==`, `->`, `<=`, `|`, `=====` that a ligature
        // font would fuse into single glyphs. Keep every glyph one cell.
        attributed.addAttribute(.ligature, value: 0, range: range)

        let fg = palette.resolveForeground(style.foreground, bold: style.bold)
        let bg = palette.resolveBackground(style.background)
        let (renderedFg, renderedBg) = style.reverse ? (bg, fg) : (fg, bg)

        attributed.addAttribute(
            .foregroundColor,
            value: PlatformColor(renderedFg),
            range: range
        )
        if style.background != nil || style.reverse {
            attributed.addAttribute(
                .backgroundColor,
                value: PlatformColor(renderedBg),
                range: range
            )
        }

        if style.underline {
            attributed.addAttribute(
                .underlineStyle,
                value: NSUnderlineStyle.single.rawValue,
                range: range
            )
        }

        if style.strikethrough {
            attributed.addAttribute(
                .strikethroughStyle,
                value: NSUnderlineStyle.single.rawValue,
                range: range
            )
        }
    }

    /// Make `range` a clickable hyperlink: an `.link` carrying the action
    /// (`proteles-cmd:` for send-command, the URL itself for open-URL),
    /// underlined, with the hint as a tooltip. `MudTextView`'s delegate
    /// decodes the link on click.
    private static func applyLink(
        _ link: LineLink,
        to attributed: NSMutableAttributedString,
        range: NSRange
    ) {
        guard let url = linkURL(for: link.action) else { return }
        attributed.addAttribute(.link, value: url, range: range)
        attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        #if canImport(AppKit)
            // macOS shows the hint as a tooltip. iOS has none; what a hint
            // becomes there is the iOS view's call (I3).
            if let hint = link.hint {
                attributed.addAttribute(.toolTip, value: hint, range: range)
            }
        #endif
    }

    /// Encode a ``LinkAction`` as a URL for the `.link` attribute. A
    /// send-command action uses the custom `proteles-cmd:` scheme so the
    /// text view's delegate can route it back to the session.
    static func linkURL(for action: LinkAction) -> URL? {
        switch action {
        case .openURL(let string):
            URL(string: string)
        case .sendCommand(let command):
            CommandLinkURI.url(for: command)
        }
    }

    private static func font(
        _ font: PlatformFont,
        withTraits traits: PlatformFontTraits
    ) -> PlatformFont {
        #if canImport(AppKit)
            let descriptor = font.fontDescriptor.withSymbolicTraits(traits)
            return PlatformFont(descriptor: descriptor, size: font.pointSize) ?? font
        #else
            guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
            return PlatformFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }
}
