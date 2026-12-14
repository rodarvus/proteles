#if os(iOS)
    import SwiftUI

    /// A peek card (I5, #99; D-139): one panel over the output, dark at about
    /// 90% opacity with no blur, so the output stays faintly visible and the
    /// card costs little to redraw over a live stream. It is non-modal: taps
    /// outside it reach the game. Its size button, or a vertical drag on its
    /// title bar, switches compact and tall (a card that fits its content has
    /// neither); its close button, or a horizontal swipe on the title bar,
    /// puts it away.
    public struct PeekCard<Content: View>: View {
        private let title: String
        private let isTall: Bool
        /// A card that fits its content has no size to switch.
        private let showsSizeToggle: Bool
        private let onToggleSize: () -> Void
        private let onClose: () -> Void
        private let content: Content

        public static var cornerRadius: CGFloat {
            16
        }

        /// The title bar and its divider, above the content: a card that fits
        /// its content is this much taller than it.
        public static var chromeHeight: CGFloat {
            45
        }

        public init(
            title: String,
            isTall: Bool,
            showsSizeToggle: Bool = true,
            onToggleSize: @escaping () -> Void,
            onClose: @escaping () -> Void,
            @ViewBuilder content: () -> Content
        ) {
            self.title = title
            self.isTall = isTall
            self.showsSizeToggle = showsSizeToggle
            self.onToggleSize = onToggleSize
            self.onClose = onClose
            self.content = content()
        }

        public var body: some View {
            let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            VStack(spacing: 0) {
                titleBar
                Divider()
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .background(Color(white: 0.08).opacity(0.9), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
            .clipShape(shape)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("peek-card")
        }

        private var titleBar: some View {
            HStack(spacing: 0) {
                Text(title)
                    .font(.headline)
                    .padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if showsSizeToggle {
                    Button(action: onToggleSize) {
                        Image(systemName: isTall
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(isTall ? "Make compact" : "Make tall")
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close \(title)")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 20).onEnded { drag in
                    let size = drag.translation
                    if abs(size.width) > abs(size.height), abs(size.width) > 80 {
                        onClose()
                    } else if showsSizeToggle, abs(size.height) > 40, (size.height > 0) != isTall {
                        onToggleSize()
                    }
                }
            )
        }
    }
#endif
