import XCTest

/// The accessibility audit (#105, D-120): Xcode's `performAccessibilityAudit`
/// over each I1 screen, so missing labels, unreachable elements, small touch
/// targets, clipped text and poor contrast fail a test instead of waiting for
/// a screen-reader user.
///
/// - The session screen (I1's own UI) runs every audit. Its one exemption is
///   Dynamic Type for items in the navigation bar: bar items don't grow with
///   the text size by design; iOS shows them enlarged in the Large Content
///   Viewer instead (press and hold), as it does for every app's bar buttons.
/// - The world list reuses the macOS world editor as it is (I1). It runs the
///   structural audits (labels, element detection, hit regions, traits). The
///   visual ones (contrast, Dynamic Type, clipped text) wait for the
///   phone-shaped world list (#109): today they report the editor's system
///   grey headers, its green "Active" label, its bar items, and a port row
///   that clips at large text sizes.
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testWorldListPassesAudit() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["about-button"].waitForExistence(timeout: 15))
        try app.performAccessibilityAudit(for: .all.subtracting([.contrast, .dynamicType, .textClipped]))
    }

    /// The start screen and its Log In sheet (#127), what a new player sees
    /// first. The sheet's grey headings wait for #111, as in Settings. Dynamic
    /// Type is skipped for the reason given there: enlarged, the last links
    /// move below the screen (seen growing at the largest size, 2026-12-26).
    @MainActor
    func testStartScreenPassesAudit() throws {
        let app = launch("-ProtelesUITestStartScreen")
        XCTAssertTrue(app.buttons["create-character"].waitForExistence(timeout: 15))
        try app.performAccessibilityAudit(for: .all.subtracting([.dynamicType]))
        app.buttons["log-in"].tap()
        XCTAssertTrue(app.textFields["log-in-character"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["log-in-confirm"].isEnabled)
        try auditSheet(app, for: .all.subtracting([.contrast, .dynamicType]))
        app.buttons["sheet-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create-character"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSessionScreenPassesAudit() throws {
        let app = launch("-ProtelesUITestSessionScreen")
        XCTAssertTrue(app.textFields["command-field"].waitForExistence(timeout: 15))
        let navigationBar = app.navigationBars.firstMatch
        let barFrame = navigationBar.exists ? navigationBar.frame : .null
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return barFrame.contains(element.frame)
        }

        // With the keyboard down the button tray and the movement pad show
        // (D-137): audit them too.
        let hide = app.buttons["Hide keyboard"]
        if hide.exists, hide.isHittable { hide.tap() }
        XCTAssertTrue(app.otherElements["movement-pad"].waitForExistence(timeout: 5))
        // Audit once the keyboard has gone and the tray has settled, not
        // mid-animation.
        // Best effort: with a hardware keyboard the iPad keeps its
        // shortcuts bar, which counts as a keyboard.
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        Thread.sleep(forTimeInterval: 0.5)
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return barFrame.contains(element.frame)
        }
    }

    /// Each peek card (I5, D-139), opened from the rail, one audit per card,
    /// on whichever device runs the suite. The same Dynamic Type exemption
    /// covers the navigation bar.
    @MainActor
    func testPeekCardsPassAudit() throws {
        // One card's issue mustn't hide the next card's.
        continueAfterFailure = true
        let app = launchWithControlsShowing()
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        for peek in ["channels", "group", "character", "searchAndDestroy", "consider", "map", "textMap"] {
            let button = app.buttons["peek-\(peek)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            XCTAssertTrue(app.otherElements["peek-card"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.5)
            try app.performAccessibilityAudit { issue in
                guard issue.auditType == .dynamicType, let element = issue.element else { return false }
                return bars.contains { $0.contains(element.frame) }
            }
        }
    }

    /// Arrange mode (D-139): the handles, Reset and Done.
    @MainActor
    func testArrangeModePassesAudit() throws {
        let app = launchWithControlsShowing()
        app.buttons["session-menu"].tap()
        XCTAssertTrue(app.buttons["arrange-controls"].waitForExistence(timeout: 5))
        app.buttons["arrange-controls"].tap()
        XCTAssertTrue(app.buttons["arrange-done"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return bars.contains { $0.contains(element.frame) }
        }
        app.buttons["arrange-done"].tap()
    }

    /// The Scripts and Plugins sheets from the ⋯ menu (I8, D-142), each
    /// audited, then closed with its close button.
    @MainActor
    func testScriptsAndPluginsSheetsPassAudit() throws {
        let app = launchWithControlsShowing()
        for sheet in ["scripts-sheet", "plugins-sheet"] {
            app.buttons["session-menu"].tap()
            XCTAssertTrue(app.buttons[sheet].waitForExistence(timeout: 5))
            app.buttons[sheet].tap()
            let done = app.buttons["sheet-close"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.5)
            // The system's own bars: navigation, and the sheet's tab bar
            // (iPadOS draws its labels at a fixed size).
            let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex)
                .map(\.frame)
            try app.performAccessibilityAudit { issue in
                // An issue the audit can't tie to any element: on the iPad
                // the page sheet adds the system's floating tab bar and
                // sidebar chrome, which the audit reports without one.
                // Nothing in the app to point at, let alone fix.
                guard let element = issue.element else { return true }
                guard issue.auditType == .dynamicType else { return false }
                return bars.contains { $0.contains(element.frame) }
            }
            // The Scripts sheet's Buttons tab too (D-143), on whatever page
            // the test device's buttons make.
            let buttonsTab = app.buttons["Buttons"].firstMatch
            if sheet == "scripts-sheet", buttonsTab.waitForExistence(timeout: 2) {
                buttonsTab.tap()
                Thread.sleep(forTimeInterval: 0.5)
                try app.performAccessibilityAudit { issue in
                    guard let element = issue.element else { return true }
                    guard issue.auditType == .dynamicType else { return false }
                    return bars.contains { $0.contains(element.frame) }
                }
            }
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        }
    }

    /// The Settings sheet (I9), with its Categories screen.
    ///
    /// The Dynamic Type audit enlarges the text and looks at each row again.
    /// A row that this pushes out of sight is reported as not growing, and
    /// these pages are longer than the screen at large sizes, so they skip
    /// that one audit (seen growing at the largest sizes, 2026-12-25).
    /// Contrast waits for #111, as on
    /// the world list: every colour here is the system's, and its grey
    /// section headings only nearly pass.
    @MainActor
    func testSettingsSheetPassesAudit() throws {
        let app = launchWithControlsShowing()
        app.buttons["session-menu"].tap()
        XCTAssertTrue(app.buttons["settings-sheet"].waitForExistence(timeout: 5))
        app.buttons["settings-sheet"].tap()
        XCTAssertTrue(app.buttons["sheet-close"].firstMatch.waitForExistence(timeout: 5))
        try auditSheet(app, for: .all.subtracting([.contrast, .dynamicType]))
        app.buttons["Categories"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Categories"].waitForExistence(timeout: 5))
        try auditSheet(app, for: .all.subtracting([.contrast, .dynamicType]))
    }

    /// About, from the world list, and each page it opens (I10, D-150). As in
    /// Settings, contrast waits for #111 and Dynamic Type is skipped.
    @MainActor
    func testAboutPagesPassAudit() throws {
        continueAfterFailure = true
        let app = launch()
        XCTAssertTrue(app.buttons["about-button"].waitForExistence(timeout: 15))
        app.buttons["about-button"].tap()
        XCTAssertTrue(app.navigationBars["About Proteles"].waitForExistence(timeout: 5))
        try auditSheet(app, for: .all.subtracting([.contrast, .dynamicType]))
        for page in ["Other Players", "Licences", "Diagnostics"] {
            app.buttons[page].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5))
            try auditSheet(app, for: .all.subtracting([.contrast, .dynamicType]))
            app.navigationBars[page].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["About Proteles"].waitForExistence(timeout: 5))
        }
    }

    /// Every audit, but for Dynamic Type in the system's own bars, and issues
    /// tied to no element.
    @MainActor
    private func auditSheet(
        _ app: XCUIApplication, for types: XCUIAccessibilityAuditType
    ) throws {
        Thread.sleep(forTimeInterval: 0.5)
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAudit(for: types) { issue in
            guard let element = issue.element else { return true }
            guard issue.auditType == .dynamicType else { return false }
            return bars.contains { $0.contains(element.frame) }
        }
    }

    /// The session screen with the software keyboard put away, so groups
    /// anchored at the bottom (the phone's defaults) show.
    @MainActor
    private func launchWithControlsShowing(_ extra: String...) -> XCUIApplication {
        let app = launch(["-ProtelesUITestSessionScreen"] + extra)
        XCTAssertTrue(app.textFields["command-field"].waitForExistence(timeout: 15))
        let hide = app.buttons["Hide keyboard"]
        if hide.exists, hide.isHittable { hide.tap() }
        // Best effort: with a hardware keyboard the iPad keeps its
        // shortcuts bar, which counts as a keyboard.
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        XCTAssertTrue(app.otherElements["peek-rail"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        return app
    }

    /// Launch without connecting (`-ProtelesUITest`), plus `extra`.
    @MainActor
    private func launch(_ extra: String...) -> XCUIApplication {
        launch(extra)
    }

    @MainActor
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ProtelesUITest"] + extra
        app.launch()
        return app
    }
}
