#if os(iOS)
    import MudCore
    import MudOutputCore
    import SwiftUI
    import UIKit

    /// The game output for SwiftUI: a ``MudOutputTextView`` bound to a
    /// ``ScrollbackStore`` through an ``OutputRenderer``.
    ///
    /// The font is the system monospaced font at a fixed size (I1: 11 pt on
    /// iPhone, 13 pt on iPad; no setting yet), in the default palette.
    public struct MudOutputView: UIViewRepresentable {
        private let store: ScrollbackStore
        private let palette: ColorPalette
        private let fontSize: CGFloat
        /// Per-flush render telemetry (the `render:` notes, I3).
        private let onFrameFlush: ((RenderFrameStats) -> Void)?

        /// The I1 default size for this device: 11 pt on iPhone, 13 pt on
        /// iPad (macOS's default).
        @MainActor public static var defaultFontSize: CGFloat {
            UIDevice.current.userInterfaceIdiom == .pad ? 13 : 11
        }

        public init(
            store: ScrollbackStore,
            palette: ColorPalette = .xtermDefault,
            fontSize: CGFloat,
            onFrameFlush: ((RenderFrameStats) -> Void)? = nil
        ) {
            self.store = store
            self.palette = palette
            self.fontSize = fontSize
            self.onFrameFlush = onFrameFlush
        }

        public func makeUIView(context: Context) -> MudOutputTextView {
            let textView = MudOutputTextView()
            let renderer = OutputRenderer(
                textView: textView,
                palette: palette,
                font: .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            )
            renderer.onFrameFlush = onFrameFlush
            context.coordinator.renderer = renderer
            let store = store
            context.coordinator.attachTask = Task { await renderer.attach(to: store) }
            return textView
        }

        public func updateUIView(_: MudOutputTextView, context _: Context) {}

        public static func dismantleUIView(_: MudOutputTextView, coordinator: Coordinator) {
            coordinator.attachTask?.cancel()
            coordinator.renderer?.detach()
        }

        public func makeCoordinator() -> Coordinator {
            Coordinator()
        }

        /// Keeps the renderer alive for as long as the view.
        @MainActor
        public final class Coordinator {
            var renderer: OutputRenderer?
            var attachTask: Task<Void, Never>?
        }
    }
#endif
