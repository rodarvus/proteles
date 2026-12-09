import MudAppCore
import MudCore
import MudUI
import SwiftUI

extension ContentView {
    /// Launch: load the worlds, open the Worlds window on the very first run,
    /// otherwise resume or autoconnect (``SessionLiveState/resumeOrAutoconnect(_:)``).
    func launch() async {
        await worlds.load()

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: Self.hasLaunchedKey) {
            defaults.set(true, forKey: Self.hasLaunchedKey)
            openWindow(id: ProtelesApp.worldsWindowID)
            return
        }
        await live.resumeOrAutoconnect(appSession)
    }

    @ViewBuilder
    var resumeBannerView: some View {
        if let resumeBanner {
            Text(resumeBanner)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.secondary.opacity(0.25)))
                .shadow(radius: 3, y: 1)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // The session wiring's state, read by the extensions in their old names.

    var connectionState: StatusBarView.ConnectionState {
        live.connectionState
    }

    var resumeBanner: String? {
        live.resumeBanner
    }

    var gmcp: GMCPStateModel {
        live.gmcp
    }

    var recentLines: RecentLineBuffer {
        live.recentLines
    }

    var itemCompletions: ItemCompletionCache {
        live.itemCompletions
    }

    var pluginCommands: PluginCommandCache {
        live.pluginCommands
    }
}
