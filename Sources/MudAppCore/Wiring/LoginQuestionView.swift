import MudCore
import MudOutputCore
import SwiftUI

/// The question Aardwolf is waiting on at login, on a line of its own under
/// the output and in its style (#126): it doesn't end its line, so the output
/// doesn't have it yet. Takes no room when there is none.
public struct LoginQuestionView: View {
    private let live: SessionLiveState
    private let palette: ColorPalette
    private let font: PlatformFont

    // The output's own, so the text lines up.
    #if os(macOS)
        private static let margin: CGFloat = 8
    #else
        private static let margin: CGFloat = 6
    #endif

    public init(live: SessionLiveState, palette: ColorPalette = .xtermDefault, font: PlatformFont) {
        self.live = live
        self.palette = palette
        self.font = font
    }

    public var body: some View {
        if let question = live.loginQuestion {
            Text(AttributedString(AttributedStringBuilder(palette: palette, font: font).build(question)))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 4)
                .background(Color(PlatformColor(palette.defaultBackground)))
                .accessibilityIdentifier("login-question")
        }
    }
}
