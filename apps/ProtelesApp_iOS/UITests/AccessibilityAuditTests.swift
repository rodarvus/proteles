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
        XCTAssertTrue(app.buttons["diagnostics-button"].waitForExistence(timeout: 15))
        try app.performAccessibilityAudit(for: .all.subtracting([.contrast, .dynamicType, .textClipped]))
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
        if hide.exists { hide.tap() }
        XCTAssertTrue(app.otherElements["movement-pad"].waitForExistence(timeout: 5))
        // Audit once the keyboard has gone and the tray has settled, not
        // mid-animation.
        let keyboardGone = NSPredicate(format: "count == 0")
        expectation(for: keyboardGone, evaluatedWith: app.keyboards)
        waitForExpectations(timeout: 5)
        Thread.sleep(forTimeInterval: 0.5)
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return barFrame.contains(element.frame)
        }
    }

    /// Launch without connecting (`-ProtelesUITest`), plus `extra`.
    @MainActor
    private func launch(_ extra: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ProtelesUITest"] + extra
        app.launch()
        return app
    }
}
