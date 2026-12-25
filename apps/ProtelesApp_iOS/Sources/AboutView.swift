import MudCore
import SwiftUI

/// About, on its own from the world list.
struct AboutSheet: View {
    let model: ClientModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AboutView(model: model)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityIdentifier("sheet-close")
                    }
                }
        }
    }
}

/// What Proteles is, where to get help, and what it's made of (I10, D-150):
/// from Settings, and from the world list.
struct AboutView: View {
    let model: ClientModel

    private static let site = "https://rodarvus.github.io/proteles"

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: "\(model.build.version) (\(model.build.build))")
            } footer: {
                Text("Proteles is an independent client for Aardwolf, the online text game. It isn't "
                    + "made or endorsed by Aardwolf.")
            }
            Section {
                NavigationLink("Other Players") { OtherPlayersView() }
                link("Support", to: "support.html")
                link("Privacy Policy", to: "privacy.html")
            }
            Section {
                NavigationLink("Licences") { LicencesView() }
                NavigationLink("Diagnostics") { DiagnosticsView(model: model) }
            }
        }
        .navigationTitle("About Proteles")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func link(_ title: String, to page: String) -> some View {
        if let url = URL(string: "\(Self.site)/\(page)") {
            Link(title, destination: url)
        }
    }
}

/// How to avoid someone, from Aardwolf's own help (`ignore`, `channels`,
/// `quiet`, `deaf`, `policies3`). The App Store asks this of any app where
/// players talk to each other.
struct OtherPlayersView: View {
    private struct Command: Identifiable {
        let text: String
        let meaning: String
        var id: String {
            text
        }
    }

    private static let commands = [
        Command(
            text: "ignore <name>",
            meaning: "Stop seeing someone on channels, and stop their tells. They'll be told. Type it "
                + "again to undo."
        ),
        Command(text: "ignore", meaning: "List who you're ignoring."),
        Command(text: "channels", meaning: "List the channels, and which are on."),
        Command(text: "gossip", meaning: "Turn a channel off or on by typing its name alone, like this one."),
        Command(text: "quiet", meaning: "Hide all channels."),
        Command(text: "deaf", meaning: "Stop hearing tells.")
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.commands) { command in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.text).font(.body.monospaced())
                        Text(command.meaning).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Commands")
            } footer: {
                Text("Type these where you type any command.")
            }
            Section("If someone won't stop") {
                Text("Aardwolf's rules forbid harassment. Ignore the person first, then ask an Immortal, "
                    + "one of the game's staff, to step in. Type help policies3 in the game for the rules.")
            }
        }
        .navigationTitle("Other Players")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The licence of each thing Proteles includes (`scripts/make-licences.sh`).
struct LicencesView: View {
    private static let files: [URL] = {
        let found = Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: "Licences") ?? []
        return found.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }()

    var body: some View {
        List(Self.files, id: \.self) { file in
            let name = file.deletingPathExtension().lastPathComponent
            NavigationLink(name) {
                ScrollView {
                    Text((try? String(contentsOf: file, encoding: .utf8)) ?? "")
                        .font(.footnote)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(name)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}
