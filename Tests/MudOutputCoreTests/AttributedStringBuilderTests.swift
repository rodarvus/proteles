#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKit)
    import UIKit
#endif
import Foundation
import MudCore
@testable import MudOutputCore
import Testing

@Suite("AttributedStringBuilder — plain")
@MainActor
struct AttributedStringBuilderPlainTests {
    @Test("Plain line renders with default font and foreground")
    func plainLine() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: PlatformFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        )
        let line = Line(id: LineID(0), text: "hello", runs: [])
        let attributed = builder.build(line)

        #expect(attributed.string == "hello\n")

        var range = NSRange(location: 0, length: 0)
        let attributes = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        let foreground = attributes[.foregroundColor] as? PlatformColor
        #expect(
            foreground == PlatformColor(ColorPalette.xtermDefault.defaultForeground)
        )
        let font = attributes[.font] as? PlatformFont
        #expect(font?.pointSize == 13)
    }

    @Test("Line ends with a newline so consecutive appends form lines")
    func endsWithNewline() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: PlatformFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        )
        let line = Line(id: LineID(0), text: "abc", runs: [])
        let attributed = builder.build(line)
        #expect(attributed.string.last == "\n")
    }

    /// AppKit's `monospacedSystemFont(ofSize:weight:)` is declared non-null
    /// but was caught returning nil in a test process under load; the builder
    /// stored it and the first `addAttribute(.font, …)` aborted the process.
    /// Hand the builder that same nil and require a real font on the line.
    @Test("A nil font from the platform falls back to a real font instead of aborting")
    func nilFontFallsBack() {
        let nilFont = unsafeBitCast(PlatformFont?.none, to: PlatformFont.self)
        let builder = AttributedStringBuilder(palette: .xtermDefault, font: nilFont)
        let attributed = builder.build(Line(id: LineID(0), text: "abc", runs: [.init(
            utf16Range: 0..<3,
            style: StyleAttributes(bold: true)
        )]))
        let font = attributed.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont
        #expect(font != nil)
        #expect(font?.pointSize == 13)
        #expect(font?.fontDescriptor.symbolicTraits.contains(AttributedStringBuilder.boldTrait) == true)
        let tail = attributed.attribute(.font, at: 3, effectiveRange: nil) as? PlatformFont
        #expect(tail?.pointSize == 13)
    }
}

@Suite("AttributedStringBuilder — styled runs")
@MainActor
struct AttributedStringBuilderStyledRunsTests {
    private let baseFont = PlatformFont.monospacedSystemFont(
        ofSize: 13,
        weight: .regular
    )

    @Test("A single bold run sets a bold font on the run range")
    func boldFontApplied() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: baseFont
        )
        let run = StyledRun(
            utf16Range: 0..<3,
            style: StyleAttributes(bold: true)
        )
        let line = Line(id: LineID(0), text: "ABC", runs: [run])
        let attributed = builder.build(line)

        var range = NSRange(location: 0, length: 0)
        let attributes = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        let font = attributes[.font] as? PlatformFont
        #expect(font?.fontDescriptor.symbolicTraits.contains(AttributedStringBuilder.boldTrait) == true)
    }

    @Test("Foreground colour is resolved through the palette")
    func foregroundColorResolved() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: baseFont
        )
        let run = StyledRun(
            utf16Range: 0..<3,
            style: StyleAttributes(foreground: .named(.red))
        )
        let line = Line(id: LineID(0), text: "RED", runs: [run])
        let attributed = builder.build(line)

        var range = NSRange(location: 0, length: 0)
        let attributes = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        let foreground = attributes[.foregroundColor] as? PlatformColor
        #expect(foreground == PlatformColor(RGB(205, 0, 0)))
    }

    @Test("Reverse video swaps resolved fg and bg")
    func reverseVideoSwapsForegroundAndBackground() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: baseFont
        )
        let style = StyleAttributes(
            foreground: .named(.red),
            background: .named(.blue),
            reverse: true
        )
        let run = StyledRun(utf16Range: 0..<2, style: style)
        let line = Line(id: LineID(0), text: "XY", runs: [run])
        let attributed = builder.build(line)

        var range = NSRange(location: 0, length: 0)
        let attributes = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        #expect(
            attributes[.foregroundColor] as? PlatformColor == PlatformColor(RGB(0, 0, 238))
        )
        #expect(
            attributes[.backgroundColor] as? PlatformColor == PlatformColor(RGB(205, 0, 0))
        )
    }

    @Test("Underline attribute is applied when style.underline is set")
    func underlineApplied() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: baseFont
        )
        let run = StyledRun(
            utf16Range: 0..<3,
            style: StyleAttributes(underline: true)
        )
        let line = Line(id: LineID(0), text: "ABC", runs: [run])
        let attributed = builder.build(line)

        var range = NSRange(location: 0, length: 0)
        let attributes = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        let style = attributes[.underlineStyle] as? Int
        #expect(style == NSUnderlineStyle.single.rawValue)
    }

    @Test("Style boundaries follow run boundaries in the output")
    func runBoundariesAreRespected() {
        let builder = AttributedStringBuilder(
            palette: .xtermDefault,
            font: baseFont
        )
        let run = StyledRun(
            utf16Range: 2..<4,
            style: StyleAttributes(foreground: .named(.green))
        )
        let line = Line(id: LineID(0), text: "abcdef", runs: [run])
        let attributed = builder.build(line)

        var range = NSRange(location: 0, length: 0)
        let attributesAt0 = attributed.attributes(
            at: 0,
            effectiveRange: &range
        )
        let attributesAt2 = attributed.attributes(
            at: 2,
            effectiveRange: &range
        )
        let foreground0 = attributesAt0[.foregroundColor] as? PlatformColor
        let foreground2 = attributesAt2[.foregroundColor] as? PlatformColor
        #expect(foreground0 == PlatformColor(RGB(229, 229, 229)))
        #expect(foreground2 == PlatformColor(RGB(0, 205, 0)))
    }
}
