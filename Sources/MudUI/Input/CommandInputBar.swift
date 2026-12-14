#if os(iOS)
    import MudCore
    import SwiftUI
    import UIKit

    /// The iOS input bar (I4, #98; DESIGN_IOS.md §4): the command field and a
    /// history button. Tap ↑ for the previous command; long-press it for a
    /// menu of recent ones.
    public struct CommandInputBar: View {
        private let controller: CommandLineController

        /// The row height, following Dynamic Type.
        @ScaledMetric(relativeTo: .body) private var height: CGFloat = 32

        public init(controller: CommandLineController) {
            self.controller = controller
        }

        public var body: some View {
            HStack(spacing: 8) {
                CommandTextFieldRepresentable(controller: controller)
                    .frame(height: height)
                historyButton
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 6)
            .background(.background)
            .overlay(alignment: .top) {
                Rectangle().fill(.separator).frame(height: 1)
            }
        }

        private var historyButton: some View {
            Menu {
                if controller.recentCommands.isEmpty {
                    Text("No commands yet")
                } else {
                    ForEach(controller.recentCommands, id: \.self) { command in
                        Button(command) { controller.recall(command) }
                    }
                }
            } label: {
                Image(systemName: "chevron.up")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            } primaryAction: {
                controller.recallPrevious()
            }
            .accessibilityLabel("Previous command")
            .accessibilityHint("Long-press for recent commands")
            .accessibilityIdentifier("history-button")
        }
    }

    /// Whether the software keyboard is on screen, from the system's own
    /// keyboard frames (DESIGN_IOS.md §3.2). A hardware keyboard leaves at
    /// most a short bar at the bottom, which doesn't count. The button tray
    /// shows while this is false.
    @MainActor
    @Observable
    public final class KeyboardObserver: NSObject {
        public private(set) var softwareKeyboardVisible = false
        /// Shorter than this is the hardware-keyboard bar, not a keyboard.
        private static let minimumHeight: CGFloat = 120

        override public init() {
            super.init()
            let center = NotificationCenter.default
            center.addObserver(
                self,
                selector: #selector(frameChanged(_:)),
                name: UIResponder.keyboardWillChangeFrameNotification,
                object: nil
            )
            center.addObserver(
                self,
                selector: #selector(hidden(_:)),
                name: UIResponder.keyboardWillHideNotification,
                object: nil
            )
        }

        @objc private func frameChanged(_ note: Notification) {
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            else { return }
            let screen = (note.object as? UIScreen)?.bounds
                ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.screen.bounds }.first
                ?? .zero
            let onScreen = frame.intersection(screen).height
            softwareKeyboardVisible = onScreen >= Self.minimumHeight
        }

        @objc private func hidden(_: Notification) {
            softwareKeyboardVisible = false
        }
    }
#endif
