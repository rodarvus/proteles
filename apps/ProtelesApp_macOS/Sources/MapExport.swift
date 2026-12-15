import AppKit
import MudCore
import UniformTypeIdentifiers

/// File ▸ Export Map for iPhone and iPad… (I7, #101; D-140): writes the map
/// and every character's personal map to one `.protelesmap` file, to AirDrop
/// or save to Files for the iOS app to import. Safe while connected: each
/// database is copied with `VACUUM INTO`.
@MainActor
enum MapExport {
    static let contentType = UTType(exportedAs: MapBundle.typeIdentifier)

    static func run() {
        let panel = NSSavePanel()
        panel.title = "Export Map for iPhone and iPad"
        panel.message = "Saves your map and each character's notes and portals to one file. "
            + "AirDrop it to your iPhone or iPad, or save it to iCloud Drive, then open it in Proteles."
        panel.allowedContentTypes = [contentType]
        panel.nameFieldStringValue = "Aardwolf Map.\(MapBundle.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try MapBundle.export(from: ProtelesPaths.databasesDirectory(), to: url) }
            }.value
            report(result, url: url)
        }
    }

    private static func report(_ result: Result<MapBundle.Manifest, Error>, url: URL) {
        let alert = NSAlert()
        switch result {
        case .success(let manifest):
            alert.messageText = "Map exported"
            let characters = manifest.characters.isEmpty
                ? "No characters' personal maps were found."
                : "Personal maps: \(manifest.characters.joined(separator: ", "))."
            alert.informativeText = "\(url.lastPathComponent)\n\(characters)"
            alert.addButton(withTitle: "Show in Finder")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case .failure(let error):
            alert.alertStyle = .warning
            alert.messageText = "The map couldn't be exported"
            alert.informativeText = describe(error)
            alert.runModal()
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error as? MapBundle.BundleError {
        case .noMap: "There's no map yet: Proteles hasn't mapped any rooms."
        default: error.localizedDescription
        }
    }
}
