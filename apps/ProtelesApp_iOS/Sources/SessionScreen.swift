import MudAppCore
import MudOutputView_iOS
import MudUI
import SwiftUI

/// The connected screen (I1, #95): the game output filling the space, the
/// command field above the keyboard, and a toolbar with the world, the
/// connection state, Disconnect (or Reconnect, after a drop), Worlds and
/// Diagnostics.
struct SessionScreen: View {
    let model: ClientModel
    let live: SessionLiveState
    /// The "you were away" banner's source (I2).
    let lifecycle: LifecycleDriver?
    /// Called after a user disconnect: back to the world list.
    let onLeave: () -> Void
    @State private var showsWorlds = false
    @State private var showsDiagnostics = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MudOutputView(
                    store: model.session.scrollbackStore,
                    fontSize: MudOutputView.defaultFontSize,
                    onFrameFlush: { [model] stats in
                        model.diagnostics.noteFrame(stats, session: model.session)
                    }
                )
                CommandInputView { command in
                    lifecycle?.dismissBanner()
                    model.send(command)
                }
            }
            .navigationTitle(worldName)
            .navigationSubtitle(stateText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .overlay(alignment: .top) { resumeBanner }
        }
        .sheet(isPresented: $showsWorlds) {
            ConnectionManagerView(model: model.worlds) { profile in
                Task { await model.connect(to: profile) }
            }
        }
        .sheet(isPresented: $showsDiagnostics) {
            DiagnosticsView(model: model)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            // Icons, as bar items usually are on iOS 26: the text versions
            // failed the audit's contrast check over the output (#105). The
            // labels are what VoiceOver and the Large Content Viewer show.
            if live.connectionState == .disconnected {
                Button {
                    Task { await model.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                }
                .accessibilityIdentifier("connect-button")
            } else {
                Button {
                    Task { await model.disconnect() }
                    onLeave()
                } label: {
                    Label("Disconnect", systemImage: "xmark")
                }
                .accessibilityIdentifier("disconnect-button")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    showsWorlds = true
                } label: {
                    Label("Worlds", systemImage: "globe")
                }
                Button {
                    showsDiagnostics = true
                } label: {
                    Label("Diagnostics", systemImage: "info.circle")
                }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("session-menu")
        }
    }

    @ViewBuilder
    private var resumeBanner: some View {
        if let banner = live.resumeBanner ?? lifecycle?.banner {
            Text(banner)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
        }
    }

    private var worldName: String {
        let name = model.worlds.activeProfile?.name ?? ""
        return name.isEmpty ? "Proteles" : name
    }

    private var stateText: String {
        switch live.connectionState {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting…"
        case .connected: "Connected"
        case .reconnecting: "Reconnecting…"
        }
    }
}
