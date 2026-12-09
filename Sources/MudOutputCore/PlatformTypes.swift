#if canImport(AppKit)
    import AppKit

    /// The platform's font type: `NSFont` on macOS, `UIFont` on iOS. One
    /// source, compiled per platform, so the per-line builder pays nothing
    /// for being shared (MUDOUTPUTCORE_PROPOSAL.md §4, option A).
    public typealias PlatformFont = NSFont
    /// The platform's colour type: `NSColor` on macOS, `UIColor` on iOS.
    public typealias PlatformColor = NSColor
    /// The font descriptor's symbolic traits for this platform.
    typealias PlatformFontTraits = NSFontDescriptor.SymbolicTraits
#elseif canImport(UIKit)
    import UIKit

    public typealias PlatformFont = UIFont
    public typealias PlatformColor = UIColor
    typealias PlatformFontTraits = UIFontDescriptor.SymbolicTraits
#endif

import MudCore

public extension PlatformColor {
    /// Construct an sRGB colour from a MudCore ``RGB`` triple. Alpha is
    /// always 1.0.
    convenience init(_ rgb: RGB) {
        #if canImport(AppKit)
            self.init(
                srgbRed: CGFloat(rgb.red) / 255,
                green: CGFloat(rgb.green) / 255,
                blue: CGFloat(rgb.blue) / 255,
                alpha: 1
            )
        #else
            self.init(
                red: CGFloat(rgb.red) / 255,
                green: CGFloat(rgb.green) / 255,
                blue: CGFloat(rgb.blue) / 255,
                alpha: 1
            )
        #endif
    }
}
