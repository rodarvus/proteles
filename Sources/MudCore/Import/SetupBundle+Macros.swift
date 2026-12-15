import Foundation

public extension SetupBundle {
    /// The name of the page the Mac's macros become on iOS.
    static let macrosPageName = "Macros"

    /// iOS keeps one kind of quick command: buttons, each with an optional key
    /// (D-143). After a setup import, each character's macros from the Mac
    /// become a "Macros" page at the end of that character's button bar,
    /// keeping their keys, and the macro files go. Left in place, a macro
    /// would sit unseen on iOS and fire before the button with its key.
    ///
    /// Shared macros (`Scripts/_shared/`, when `scope.json` shares them) go to
    /// every character's buttons. Disabled macros don't fire on the Mac, so
    /// they don't become buttons. `keyName` names a key for a macro without
    /// a name of its own ("F5"). Returns how many buttons were made.
    @discardableResult
    static func convertMacrosToButtons(
        inScripts scripts: URL,
        keyName: (KeyChord) -> String,
        fileManager: FileManager = .default
    ) throws -> Int {
        let shared = scripts.appendingPathComponent(ScriptsLayout.sharedFolder, isDirectory: true)
        let sharedMacros = ScriptsLayout.scope(in: scripts).isGlobal(.macros)
            ? decode([Macro].self, at: shared.appendingPathComponent(ScriptsLayout.macrosFile))
            : nil
        var made = 0
        for character in characterFolders(in: scripts, fileManager: fileManager) {
            let folder = scripts.appendingPathComponent(character, isDirectory: true)
            let macros = (sharedMacros
                ?? decode([Macro].self, at: folder.appendingPathComponent(ScriptsLayout.macrosFile)))
                .filter(\.enabled)
            guard !macros.isEmpty else { continue }
            let barURL = folder.appendingPathComponent(ScriptsLayout.buttonBarFile)
            var bar = decode(ButtonBar.self, at: barURL) ?? ButtonBar()
            bar.groups.append(ButtonGroup(
                name: macrosPageName,
                buttons: macros.map { button(for: $0, keyName: keyName) }
            ))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(bar).write(to: barURL, options: .atomic)
            made += macros.count
        }
        for folder in characterFolders(in: scripts, fileManager: fileManager) + [ScriptsLayout.sharedFolder] {
            let file = scripts.appendingPathComponent(folder, isDirectory: true)
                .appendingPathComponent(ScriptsLayout.macrosFile)
            if fileManager.fileExists(atPath: file.path) { try fileManager.removeItem(at: file) }
        }
        return made
    }

    /// A macro as a button: its button label, else its name, else its key's
    /// name, as the label; its action; and its key, when it has one.
    internal static func button(for macro: Macro, keyName: (KeyChord) -> String) -> CommandButton {
        let hasKey = macro.chord.keyCode != 0 || !macro.chord.modifiers.isEmpty
        let name = [macro.label, macro.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return CommandButton(
            label: name ?? keyName(macro.chord),
            action: macro.action,
            hotkeyEcho: hasKey ? macro.chord : nil
        )
    }

    private static func characterFolders(in scripts: URL, fileManager: FileManager) -> [String] {
        ((try? fileManager.contentsOfDirectory(atPath: scripts.path)) ?? [])
            .filter { name in
                var isDirectory: ObjCBool = false
                return !name.hasPrefix(".") && name != ScriptsLayout.sharedFolder
                    && fileManager.fileExists(
                        atPath: scripts.appendingPathComponent(name).path,
                        isDirectory: &isDirectory
                    ) && isDirectory.boolValue
            }
            .sorted()
    }

    private static func decode<T: Decodable>(_: [T].Type, at url: URL) -> [T] {
        decode([T]?.self, at: url).flatMap(\.self) ?? []
    }

    private static func decode<T: Decodable>(_: T.Type, at url: URL) -> T? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

/// The parts of `Scripts/`'s layout the setup import reads (`ScriptStore`
/// writes them).
enum ScriptsLayout {
    static let sharedFolder = "_shared"
    static let macrosFile = "macros.json"
    static let buttonBarFile = "buttonBar.json"

    static func scope(in scripts: URL) -> ScriptScope {
        guard let data = FileManager.default
            .contents(atPath: scripts.appendingPathComponent("scope.json").path),
            let scope = try? JSONDecoder().decode(ScriptScope.self, from: data)
        else { return ScriptScope() }
        return scope
    }
}
