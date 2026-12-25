import MudAppCore
import MudCore
import MudUI
import SwiftUI
import UniformTypeIdentifiers

/// Importing the Mac's setup (I8, #102; D-142): a `.proteles` file, picked
/// from the world list or the ⋯ menu, or opened from AirDrop or Files. The
/// file is unpacked and checked first; then the player confirms, and the
/// import disconnects, closes the mapper, replaces this device's setup
/// (keeping a backup), reloads the worlds and goes back to the world list.
/// The next connect loads everything fresh from the new files.
@MainActor
@Observable
final class SetupImportFlow {
    static let contentType = UTType(exportedAs: SetupBundle.typeIdentifier)

    /// The document picker is up.
    var showsPicker = false
    /// A checked file waiting for the player's go-ahead.
    var pending: SetupBundle.Staged?
    /// Unpacking, checking or installing a file: the progress overlay.
    var isWorking = false
    /// What happened, for the closing alert.
    var outcome: Outcome?
    /// Bumped after each import, so the root goes back to the world list.
    private(set) var completedImports = 0

    struct Outcome: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    /// Unpacks and checks the file at `url` (from the picker or Open in).
    func stage(_ url: URL) async {
        isWorking = true
        defer { isWorking = false }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let result = await Task.detached(priority: .userInitiated) {
            Result { try SetupBundle.stage(url) }
        }.value
        switch result {
        case .success(let staged): pending = staged
        case .failure(let error): outcome = Outcome(
                title: "This file can't be imported",
                message: Self.describe(error)
            )
        }
    }

    /// Replaces this device's setup with `staged`, the one the player
    /// confirmed. (The alert's dismissal clears ``pending`` before the
    /// button's action runs, so the action carries it.)
    func install(_ staged: SetupBundle.Staged, model: ClientModel, connected: Bool) async {
        pending = nil
        isWorking = true
        defer {
            isWorking = false
            staged.discard()
        }
        if connected { await model.disconnect() }
        // The mapper closes its databases; anything else still holding one
        // keeps the file it opened, which the install moves into the backup.
        await model.session.detachMapper()
        let result = await Task.detached(priority: .userInitiated) {
            Result {
                let home = try ProtelesPaths.home()
                let installed = try SetupBundle.install(staged, into: home)
                // iOS has one kind of quick command: buttons (D-143).
                try MacroButtonImport.convert(home: home)
                return installed
            }
        }.value
        await model.worlds.load()
        if let installed = try? result.get(), installed.carriedSound {
            if let home = try? ProtelesPaths.home() { ImportedSound.adopt(from: home, into: .standard) }
            await model.session.reloadNativePluginConfig(id: SoundSettingsModel.pluginID)
        }
        completedImports += 1
        switch result {
        case .success(let installed):
            let kept = installed.backup == nil ? "" : " What it replaced is kept in Backups."
            outcome = Outcome(
                title: "Setup imported",
                message: Self.summary(staged.manifest) + kept
                    + " Passwords stay on the Mac: add each one in its world's settings, "
                    + "or type it when the game asks."
            )
        case .failure(let error):
            outcome = Outcome(title: "The setup couldn't be imported", message: Self.describe(error))
        }
    }

    func cancel(_ staged: SetupBundle.Staged) {
        staged.discard()
        pending = nil
    }

    static func summary(_ manifest: SetupBundle.Manifest) -> String {
        let date = manifest.exportedAt.formatted(date: .abbreviated, time: .shortened)
        let size = ByteCountFormatter.string(fromByteCount: manifest.byteCount, countStyle: .file)
        let worlds = manifest.worlds.isEmpty ? "no worlds" : manifest.worlds.joined(separator: ", ")
        let names = manifest.characters.joined(separator: ", ")
        let characters = manifest.characters.isEmpty ? "" : " Characters: \(names)."
        return "Exported \(date), \(size). Worlds: \(worlds).\(characters)"
    }

    static func describe(_ error: Error) -> String {
        switch error as? SetupBundle.BundleError {
        case .notASetupFile: "It isn't a Proteles setup file."
        case .newerVersion: "It was exported by a newer Proteles. Update this app, then try again."
        case .unexpected(let path): "It holds a file Proteles doesn't import: \(path)."
        case .notADatabase(let path): "\(path) inside it isn't a database."
        default: error.localizedDescription
        }
    }
}

/// Presents the import: the document picker, Open in, the confirmation, the
/// progress and the outcome. Attached at the root, so it works on either
/// screen.
struct SetupImportPresenter: ViewModifier {
    @Bindable var flow: SetupImportFlow
    let model: ClientModel
    let live: SessionLiveState

    func body(content: Content) -> some View {
        content
            .overlay {
                if flow.isWorking {
                    ProgressView("Importing…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .fileImporter(
                isPresented: $flow.showsPicker,
                allowedContentTypes: [SetupImportFlow.contentType]
            ) { result in
                if case .success(let url) = result {
                    Task { await flow.stage(url) }
                }
            }
            .onOpenURL { url in
                guard url.pathExtension == SetupBundle.fileExtension else { return }
                Task { await flow.stage(url) }
            }
            .alert(
                "Replace this device's setup?",
                // Dismissal only clears the alert: each button carries the
                // file it's about, and cleans it up.
                isPresented: Binding(get: { flow.pending != nil }, set: { if !$0 { flow.pending = nil } }),
                presenting: flow.pending
            ) { staged in
                Button("Replace", role: .destructive) {
                    let connected = live.connectionState != .disconnected
                    Task { await flow.install(staged, model: model, connected: connected) }
                }
                Button("Cancel", role: .cancel) { flow.cancel(staged) }
            } message: { staged in
                let disconnect = live.connectionState == .disconnected
                    ? ""
                    : " Proteles disconnects first."
                Text(SetupImportFlow.summary(staged.manifest)
                    + " This device's worlds, scripts, plugins, map, databases and any sound "
                    + "settings in the file are replaced; "
                    + "the current ones are kept as a backup. Your Mac's buttons come too, and its "
                    + "macros become a Macros page of buttons. Passwords stay on the Mac."
                    + disconnect)
            }
            // The modern form: the older `alert(item:)` with an `Alert` set off
            // an attribute-graph cycle at launch that left the session screen
            // blank (found by the accessibility audit, I7).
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
