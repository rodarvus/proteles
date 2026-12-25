import MudAppCore
import MudCore
import SwiftUI

/// About ▸ Diagnostics: what build this is and whether the session stack
/// started (I0b), for matching a recording's `build:` line to a binary, and
/// how much the performance instruments record.
struct DiagnosticsView: View {
    let model: ClientModel
    @AppStorage(PerformanceDiagnosticsDefaults.key)
    private var performanceMode = PerformanceDiagnosticsDefaults.defaultMode

    var body: some View {
        List {
            Section("Build") {
                LabeledContent("Version", value: "\(model.build.version) (\(model.build.build))")
                LabeledContent("Configuration", value: model.build.configuration)
                if let commit = model.build.commit {
                    let dirty = model.build.dirty == true ? " (uncommitted changes)" : ""
                    LabeledContent("Commit", value: commit + dirty)
                }
            }
            Section("Session") {
                LabeledContent("Lua runtime", value: model.luaStarted ? "Started" : "Failed to start")
                LabeledContent("Native plugins", value: pluginCountText)
            }
            Section {
                Toggle("Detailed performance notes", isOn: $performanceMode.isFull)
            } footer: {
                Text("Adds timings to your recordings, for tracking down slow or uneven scrolling.")
            }
            Section {
                Text(model.dataFolder)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            } header: {
                Text("Data folder")
            } footer: {
                Text("Shown in the Files app under On My iPhone or On My iPad ▸ Proteles.")
            }
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.watchPluginRegistration() }
    }

    private var pluginCountText: String {
        guard let count = model.nativePluginCount else { return "…" }
        return model.pluginCountSettled ? "\(count) registered" : "\(count) so far…"
    }
}

private extension String {
    /// A performance mode's raw value, as an on/off switch.
    var isFull: Bool {
        get { self == PerformanceProbe.Mode.full.rawValue }
        set {
            self = newValue
                ? PerformanceProbe.Mode.full.rawValue
                : PerformanceDiagnosticsDefaults.defaultMode
        }
    }
}
