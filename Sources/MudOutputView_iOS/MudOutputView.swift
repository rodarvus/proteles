#if os(iOS)
    import MudCore
    import MudOutputCore
    import SwiftUI
    import UIKit

    /// The game output for SwiftUI: a ``MudOutputTextView`` bound to a
    /// ``ScrollbackStore`` through an ``OutputRenderer``.
    ///
    /// The system monospaced font in the default palette. The size comes from
    /// the app (I3: remembered per device, changed by pinching the output or
    /// from a menu); a pinch previews live and reports the new size through
    /// `onFontSizeChange` when the fingers lift.
    public struct MudOutputView: UIViewRepresentable {
        private let store: ScrollbackStore
        private let palette: ColorPalette
        private let fontSize: CGFloat
        /// Per-flush render telemetry (the `render:` notes, I3).
        private let onFrameFlush: ((RenderFrameStats) -> Void)?
        /// Transcript notes about the view (I3).
        private let onNote: ((String) -> Void)?
        /// A tapped command link's command (I3).
        private let onCommand: ((String) -> Void)?
        /// A pinch's chosen size, within ``fontSizeRange``.
        private let onFontSizeChange: ((CGFloat) -> Void)?

        /// The starting size for this device: 11 pt on iPhone, 13 pt on iPad
        /// (macOS's default).
        @MainActor public static var defaultFontSize: CGFloat {
            UIDevice.current.userInterfaceIdiom == .pad ? 13 : 11
        }

        /// The sizes the output may take.
        public static let fontSizeRange: ClosedRange<CGFloat> = 8...24

        public init(
            store: ScrollbackStore,
            palette: ColorPalette = .xtermDefault,
            fontSize: CGFloat,
            onFrameFlush: ((RenderFrameStats) -> Void)? = nil,
            onNote: ((String) -> Void)? = nil,
            onCommand: ((String) -> Void)? = nil,
            onFontSizeChange: ((CGFloat) -> Void)? = nil
        ) {
            self.store = store
            self.palette = palette
            self.fontSize = fontSize
            self.onFrameFlush = onFrameFlush
            self.onNote = onNote
            self.onCommand = onCommand
            self.onFontSizeChange = onFontSizeChange
        }

        public func makeUIView(context: Context) -> MudOutputTextView {
            let textView = MudOutputTextView()
            let renderer = OutputRenderer(
                textView: textView,
                palette: palette,
                font: Self.font(ofSize: fontSize)
            )
            renderer.onFrameFlush = onFrameFlush
            renderer.onNote = onNote
            textView.onCommand = onCommand
            let coordinator = context.coordinator
            coordinator.renderer = renderer
            coordinator.textView = textView
            coordinator.fontSize = fontSize
            coordinator.onFontSizeChange = onFontSizeChange
            // iPhone: a downward drag on the output lowers the keyboard and the
            // button tray comes back (DESIGN_IOS.md §4). Not on iPad, where
            // scrolling back while typing is normal (MUDRammer did the same).
            if UIDevice.current.userInterfaceIdiom == .phone {
                textView.keyboardDismissMode = .interactive
            }
            textView.addGestureRecognizer(UIPinchGestureRecognizer(
                target: coordinator,
                action: #selector(Coordinator.pinched(_:))
            ))
            let store = store
            coordinator.attachTask = Task { await renderer.attach(to: store) }
            return textView
        }

        public func updateUIView(_: MudOutputTextView, context: Context) {
            let coordinator = context.coordinator
            coordinator.onFontSizeChange = onFontSizeChange
            guard coordinator.fontSize != fontSize, let renderer = coordinator.renderer else { return }
            coordinator.fontSize = fontSize
            let font = Self.font(ofSize: fontSize)
            Task { await renderer.setFont(font) }
        }

        public static func dismantleUIView(_: MudOutputTextView, coordinator: Coordinator) {
            coordinator.attachTask?.cancel()
            coordinator.renderer?.detach()
        }

        public func makeCoordinator() -> Coordinator {
            Coordinator()
        }

        static func font(ofSize size: CGFloat) -> UIFont {
            .monospacedSystemFont(ofSize: size, weight: .regular)
        }

        /// The size a pinch of `scale` from `start` asks for: rounded to a
        /// whole point, within ``fontSizeRange``.
        static func pinchedSize(from start: CGFloat, scale: CGFloat) -> CGFloat {
            min(max((start * scale).rounded(), fontSizeRange.lowerBound), fontSizeRange.upperBound)
        }

        /// Keeps the renderer alive for as long as the view, and handles the
        /// pinch.
        @MainActor
        public final class Coordinator: NSObject {
            var renderer: OutputRenderer?
            var attachTask: Task<Void, Never>?
            weak var textView: MudOutputTextView?
            var fontSize: CGFloat = 0
            var onFontSizeChange: ((CGFloat) -> Void)?

            /// While pinching, the view scales as a cheap preview; the new
            /// size is applied once, when the fingers lift.
            @objc func pinched(_ pinch: UIPinchGestureRecognizer) {
                guard let textView else { return }
                switch pinch.state {
                case .changed:
                    let size = MudOutputView.pinchedSize(from: fontSize, scale: pinch.scale)
                    let preview = size / max(fontSize, 1)
                    textView.transform = CGAffineTransform(scaleX: preview, y: preview)
                case .ended:
                    textView.transform = .identity
                    let size = MudOutputView.pinchedSize(from: fontSize, scale: pinch.scale)
                    if size != fontSize { onFontSizeChange?(size) }
                case .cancelled, .failed:
                    textView.transform = .identity
                default:
                    break
                }
            }
        }
    }
#endif
