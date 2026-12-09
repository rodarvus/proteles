import MudAppCore
import SwiftUI

/// The iOS app. For now a diagnostic shell (I0b, #94): it builds the same
/// `AppSession` the macOS app builds, then shows whether that stack came up
/// inside the iOS sandbox. I1 replaces the screen with the real UI.
@main
struct ProtelesApp: App {
    @State private var shell = ShellModel()

    var body: some Scene {
        WindowGroup {
            ShellView(model: shell)
        }
    }
}
