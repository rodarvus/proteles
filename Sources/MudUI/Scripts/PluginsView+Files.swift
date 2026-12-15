#if os(iOS)
    import Foundation

    extension PluginsView {
        /// Add from Files (I8, D-142): the picked plugin folder or `.xml` is
        /// copied out of the picker's security scope into a temporary folder,
        /// then staged through the same compatibility report the Mac's
        /// picker uses; the temporary copy goes when the add finishes or is
        /// cancelled.
        func stageFromFiles(_ url: URL) {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let fileManager = FileManager.default
            let temp = fileManager.temporaryDirectory
                .appendingPathComponent("plugin-import-\(UUID().uuidString)", isDirectory: true)
            do {
                try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
                let copy = temp.appendingPathComponent(url.lastPathComponent)
                try fileManager.copyItem(at: url, to: copy)
                stage(sources: [copy], displayName: url.lastPathComponent, origin: nil, tempDir: temp)
            } catch {
                try? fileManager.removeItem(at: temp)
                presentedError = PluginsError(
                    title: "Couldn't read the plugin",
                    advice: "Pick the plugin's folder, or its .xml file if it has no other files.",
                    detail: error.localizedDescription
                )
            }
        }
    }
#endif
