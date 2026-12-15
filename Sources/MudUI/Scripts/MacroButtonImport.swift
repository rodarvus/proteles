import Foundation
import MudCore

/// After a setup import on iOS, the Mac's macros become buttons (D-143),
/// labelled with their key ("F5") when they have no name.
public enum MacroButtonImport {
    @discardableResult
    public static func convert(home: URL) throws -> Int {
        try SetupBundle.convertMacrosToButtons(
            inScripts: home.appendingPathComponent("Scripts", isDirectory: true),
            keyName: KeyChordFormatter.describe
        )
    }
}
