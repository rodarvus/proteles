import Foundation
@testable import MudCore
import Testing

/// CAPTURE-PANELS STOPGAP (#110): delete with `withholdCapturePanels()`.
///
/// An app with no Help or Marketplace view (iOS, I1) withholds them, and
/// `help`/`lbid` output then stays in the main output instead of vanishing.
@Suite("SessionController — capture panels withheld (stopgap #110)", .serialized)
struct CapturePanelsStopgapTests {
    private func line(_ id: UInt64, _ text: String) -> Line {
        Line(id: LineID(id), text: text)
    }

    private func store() -> NativePluginStore {
        NativePluginStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("proteles-stopgap-\(UUID().uuidString).json"))
    }

    @Test("Withheld, a tagged help article reaches the main output")
    func helpPassesThrough() async {
        let session = SessionController()
        await session.withholdCapturePanels()
        var displayed: [Int] = []
        for (id, text) in [(1, "{help}"), (2, "Syntax: consider <monster>"), (3, "{/help}")] {
            await displayed.append(session.appendLineThroughScripts(line(UInt64(id), text)).displayed)
        }
        #expect(displayed == [1, 1, 1])
    }

    @Test("Withheld, a market command's output reaches the main output")
    func marketPassesThrough() async {
        let session = SessionController()
        await session.withholdCapturePanels()
        await session.armMarketCapture(for: "lbid 63213")
        let result = await session.appendLineThroughScripts(line(1, "| Market Item Number : 63213 |"))
        #expect(result.displayed == 1)
    }

    @Test("Loading a profile with both modules on keeps them withheld, and their settings untouched")
    func profileLoadKeepsThemWithheld() async {
        let session = SessionController()
        await session.withholdCapturePanels()
        let profile = store()
        await session.attachNativePluginStore(profile)

        #expect(await session.isModuleEnabled(id: SessionController.helpModuleID) == false)
        #expect(await session.isModuleEnabled(id: SessionController.marketplaceModuleID) == false)
        let open = await session.appendLineThroughScripts(line(1, "{help}"))
        #expect(open.displayed == 1)
        let saved = await profile.document.enabled
        #expect(saved[SessionController.helpModuleID] != false)
        #expect(saved[SessionController.marketplaceModuleID] != false)
    }

    @Test("Withheld, the keyword line loses its inline {helpkeywords} tag and keeps its colour")
    func keywordsTagStripped() async {
        let session = SessionController()
        await session.withholdCapturePanels()
        let tag = "{helpkeywords}"
        let text = tag + "Help Keywords : CONSIDER."
        let yellow = StyleAttributes(foreground: .named(.yellow))
        let run = StyledRun(utf16Range: tag.utf16.count..<text.utf16.count, style: yellow)
        _ = await session.appendLineThroughScripts(Line(id: LineID(1), text: text, runs: [run]))

        let shown = await session.scrollbackStore.snapshot()
        #expect(shown.map(\.text) == ["Help Keywords : CONSIDER."])
        #expect(shown.first?.runs == [StyledRun(utf16Range: 0..<25, style: yellow)])
    }

    @Test("Not withheld (macOS), a keyword line outside a capture is left as it came")
    func keywordsTagKeptWhenNotWithheld() async {
        let session = SessionController()
        await session.setHelpCaptureEnabled(false)
        _ = await session.appendLineThroughScripts(line(1, "{helpkeywords}Help Keywords : CONSIDER."))
        let shown = await session.scrollbackStore.snapshot().map(\.text)
        #expect(shown == ["{helpkeywords}Help Keywords : CONSIDER."])
    }
}
