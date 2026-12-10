import Foundation

/// CAPTURE-PANELS STOPGAP (#110). Delete this file, `capturePanelsPresented`,
/// the gate in `applyModuleEnabled`, the iOS app's call and
/// `CapturePanelsStopgapTests` once the iOS app has Help and Marketplace views.
/// `git grep "CAPTURE-PANELS STOPGAP"` finds every piece.
public extension SessionController {
    /// Tell the session the app shows no Help or Marketplace view (the iOS app
    /// in I1). The Help and Marketplace modules then never capture: `help`
    /// articles and `lbid`/`market` listings stay in the main output as plain
    /// text instead of vanishing into a view that doesn't exist. Module
    /// settings are left as the user saved them. One-way: call it at launch,
    /// before connecting.
    func withholdCapturePanels() async {
        capturePanelsPresented = false
        await setHelpCaptureEnabled(false)
        setMarketCaptureEnabled(false)
    }
}

extension SessionController {
    /// What the main output shows for `line`: with the panels withheld, a help
    /// article's keyword line loses its inline `{helpkeywords}` tag, which the
    /// Help window would otherwise have removed. Otherwise `line` unchanged.
    func withheldPanelsDisplayLine(_ line: Line) -> Line {
        capturePanelsPresented ? line : HelpParser.strippingKeywordsTag(line)
    }
}
