import AppKit
import MudCore
import UniformTypeIdentifiers

/// File ▸ Export for iPhone and iPad… (I8, #102; D-142): writes this Mac's
/// whole setup (worlds without passwords, scripts, plugins and their data,
/// the map and the databases) to one file for the iOS app to import. Safe
/// while connected: databases are closed copies (`VACUUM INTO`).
@MainActor
enum SetupExport {
    static let contentType = UTType(exportedAs: SetupBundle.typeIdentifier)

    static func run() {
        let panel = NSSavePanel()
        panel.title = "Export for iPhone and iPad"
        panel.message = "Saves your worlds, scripts, plugins, map and databases to one file. "
            + "Passwords aren't included. AirDrop it to your iPhone or iPad, then open it in Proteles."
        panel.allowedContentTypes = [contentType]
        panel.nameFieldStringValue = "Proteles Setup.\(SetupBundle.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try SetupBundle.export(from: ProtelesPaths.home(), to: url) }
            }.value
            report(result, url: url)
        }
    }

    private static func report(_ result: Result<SetupBundle.Manifest, Error>, url: URL) {
        let alert = NSAlert()
        switch result {
        case .success(let manifest):
            alert.messageText = "Exported for iPhone and iPad"
            let size = ByteCountFormatter.string(fromByteCount: manifest.byteCount, countStyle: .file)
            let characters = manifest.characters.isEmpty ? "none" : manifest.characters
                .joined(separator: ", ")
            alert.informativeText = "\(url.lastPathComponent): \(manifest.fileCount) files, \(size) "
                + "before compression.\nWorlds: \(manifest.worlds.joined(separator: ", ")).\n"
                + "Characters: \(characters)."
            alert.addButton(withTitle: "Show in Finder")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case .failure(let error):
            alert.alertStyle = .warning
            alert.messageText = "The setup couldn't be exported"
            alert.informativeText = describe(error)
            alert.runModal()
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error as? SetupBundle.BundleError {
        case .nothingToExport: "There are no worlds to export yet."
        default: error.localizedDescription
        }
    }
}
