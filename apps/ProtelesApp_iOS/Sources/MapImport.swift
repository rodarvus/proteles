import MudAppCore
import MudCore
import SwiftUI
import UniformTypeIdentifiers

/// Importing a map from the Mac (I7, #101; D-140): a `.protelesmap` file,
/// picked from the ⋯ menu or opened from AirDrop or Files. The file is
/// unpacked and checked first; then the player confirms, and the import
/// disconnects, closes the mapper, installs the databases (keeping a
/// backup), and reconnects if it was connected, which builds a fresh mapper
/// over them.
@MainActor
@Observable
final class MapImportFlow {
    static let contentType = UTType(exportedAs: MapBundle.typeIdentifier)

    /// The document picker is up.
    var showsPicker = false
    /// A checked file waiting for the player's go-ahead.
    var pending: MapBundle.Staged?
    /// What happened, for the closing alert.
    var outcome: Outcome?

    struct Outcome: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    /// Unpacks and checks the file at `url` (from the picker or Open in).
    func stage(_ url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let result = await Task.detached(priority: .userInitiated) {
            Result { try MapBundle.stage(url) }
        }.value
        switch result {
        case .success(let staged): pending = staged
        case .failure(let error): outcome = Outcome(
                title: "This map can't be imported",
                message: Self.describe(error)
            )
        }
    }

    /// Replaces this device's map with `staged`, the one the player
    /// confirmed. (The alert's dismissal clears ``pending`` before the
    /// button's action runs, so the action carries it.)
    func install(_ staged: MapBundle.Staged, model: ClientModel, connected: Bool) async {
        pending = nil
        defer { staged.discard() }
        if connected { await model.disconnect() }
        await model.session.detachMapper()
        let result = await Task.detached(priority: .userInitiated) {
            Result { try MapBundle.install(staged, into: ProtelesPaths.databasesDirectory()) }
        }.value
        switch result {
        case .success(let installed):
            let kept = installed.backup == nil ? "" : " The map it replaced is kept in Databases/Backups."
            outcome = Outcome(title: "Map imported", message: Self.summary(staged.manifest) + kept)
            if connected { await model.reconnect() }
        case .failure(let error):
            outcome = Outcome(title: "The map couldn't be imported", message: Self.describe(error))
        }
    }

    func cancel(_ staged: MapBundle.Staged) {
        staged.discard()
        pending = nil
    }

    static func summary(_ manifest: MapBundle.Manifest) -> String {
        let date = manifest.exportedAt.formatted(date: .abbreviated, time: .shortened)
        let characters = manifest.characters.isEmpty
            ? "no characters' personal maps"
            : "personal maps for \(manifest.characters.joined(separator: ", "))"
        return "Exported \(date), with \(characters)."
    }

    static func describe(_ error: Error) -> String {
        switch error as? MapBundle.BundleError {
        case .notAMapFile: "It isn't a Proteles map file."
        case .newerVersion: "It was exported by a newer Proteles. Update this app, then try again."
        case .badCharacterName(let name): "It names a character Proteles can't use as a folder: \(name)."
        case .missing(let name): "It's missing \(name)."
        case .notADatabase(let name): "\(name) inside it isn't a database."
        default: error.localizedDescription
        }
    }
}

/// Presents the import: the document picker, Open in, the confirmation and
/// the outcome. Attached at the root, so it works on either screen.
struct MapImportPresenter: ViewModifier {
    @Bindable var flow: MapImportFlow
    let model: ClientModel
    let live: SessionLiveState

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $flow.showsPicker,
                allowedContentTypes: [MapImportFlow.contentType]
            ) { result in
                if case .success(let url) = result {
                    Task { await flow.stage(url) }
                }
            }
            .onOpenURL { url in
                guard url.pathExtension == MapBundle.fileExtension else { return }
                Task { await flow.stage(url) }
            }
            .alert(
                "Replace this device's map?",
                // Dismissal only clears the alert: each button carries the
                // file it's about, and cleans it up.
                isPresented: Binding(get: { flow.pending != nil }, set: { if !$0 { flow.pending = nil } }),
                presenting: flow.pending
            ) { staged in
                Button("Replace Map", role: .destructive) {
                    let connected = live.connectionState != .disconnected
                    Task { await flow.install(staged, model: model, connected: connected) }
                }
                Button("Cancel", role: .cancel) { flow.cancel(staged) }
            } message: { staged in
                let disconnect = live.connectionState == .disconnected
                    ? ""
                    : " Proteles disconnects to swap the map, then reconnects."
                Text(MapImportFlow.summary(staged.manifest)
                    + " Rooms mapped only on this device are replaced; the current map is kept as a backup."
                    + disconnect)
            }
            // The modern form: the older `alert(item:)` with an `Alert` set off
            // an attribute-graph cycle at launch that left the session screen
            // blank (found by the accessibility audit).
            .alert(
                flow.outcome?.title ?? "",
                isPresented: Binding(get: { flow.outcome != nil }, set: { if !$0 { flow.outcome = nil } }),
                presenting: flow.outcome
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { outcome in
                Text(outcome.message)
            }
    }
}
