import SwiftUI

/// What build this is and whether the session stack started: the I0b shell's
/// facts, kept as a sheet (I1) for matching a recording's `build:` line to a
/// binary.
struct DiagnosticsView: View {
    let model: ClientModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await model.watchPluginRegistration() }
    }

    private var pluginCountText: String {
        guard let count = model.nativePluginCount else { return "…" }
        return model.pluginCountSettled ? "\(count) registered" : "\(count) so far…"
    }
}
