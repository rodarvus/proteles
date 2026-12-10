import SwiftUI

/// The iOS app (I1, #95): pick a world, connect, read the game, send
/// commands. Crude by design; the later phases shape it.
@main
struct ProtelesApp: App {
    @State private var model = ClientModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
