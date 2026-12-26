import MudAppCore
import MudCore
import MudOutputView_iOS
import SwiftUI

/// The iOS app (I1, #95): pick a world, connect, read the game, send
/// commands. Crude by design; the later phases shape it.
@main
struct ProtelesApp: App {
    @State private var model: ClientModel

    init() {
        Self.registerDefaults(for: .current())
        _model = State(initialValue: ClientModel())
    }

    /// What the settings are until the player chooses.
    private static func registerDefaults(for build: BuildInfo) {
        let mode = build.isPrerelease
            ? PerformanceProbe.Mode.full.rawValue
            : PerformanceDiagnosticsDefaults.defaultMode
        UserDefaults.standard.register(defaults: [
            // Proteles turns these tags on itself, so their markers are
            // hidden unless the player wants to see them.
            "gagTagLines": true,
            // iOS ends the connection soon after the app leaves the screen,
            // so notifications mostly come while it's in use.
            "notifyWhenFocused": true,
            // App Store players choose to record; testers' builds do (D-150).
            RecordingFiles.key: RecordingFiles.defaultIsOn(for: build),
            PerformanceDiagnosticsDefaults.key: mode
        ])
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
        .commands { SessionCommands(model: model) }
    }
}

/// The session's commands in the iPadOS menu bar, with the Mac's shortcuts
/// where the command exists on iOS (I4, #98; DESIGN_IOS.md §3.2): holding ⌘
/// on a hardware keyboard shows them.
struct SessionCommands: Commands {
    let model: ClientModel
    @AppStorage("navigationMode") private var navigationMode = false
    @AppStorage("outputFontSize") private var storedFontSize = 0.0

    var body: some Commands {
        CommandMenu("Session") {
            Button("Connect") {
                Task { await model.reconnect() }
            }
            .keyboardShortcut("k", modifiers: [.command])
            Toggle("Navigation Mode", isOn: $navigationMode)
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        CommandGroup(after: .toolbar) {
            Button("Larger Text") { resize(by: 1) }
                .keyboardShortcut("+", modifiers: [.command])
            Button("Smaller Text") { resize(by: -1) }
                .keyboardShortcut("-", modifiers: [.command])
            Button("Default Text Size") { storedFontSize = 0 }
                .keyboardShortcut("0", modifiers: [.command])
        }
    }

    /// The same steps as the session screen's Text Size menu.
    @MainActor
    private func resize(by step: CGFloat) {
        let range = MudOutputView.fontSizeRange
        let current = storedFontSize == 0 ? MudOutputView.defaultFontSize : CGFloat(storedFontSize)
        storedFontSize = Double(min(max(current + step, range.lowerBound), range.upperBound))
    }
}
