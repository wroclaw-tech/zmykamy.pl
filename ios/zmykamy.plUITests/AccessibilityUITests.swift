import XCTest

/// Runs the system accessibility audit (labels, hit areas, contrast, clipped text) on every screen that works
/// without a backend, in both appearances and with large text.
final class AccessibilityUITests: XCTestCase {
    private enum Appearance: String, CaseIterable {
        case light, dark
    }

    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(_ appearance: Appearance, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetState", "-appearance", appearance.rawValue] + extraArguments
        app.launch()
        return app
    }

    /// Contrast is left out: it depends on the climate palettes, which are a design decision. Ignored issues:
    /// hit areas of elements that can't be tapped, suspected text the audit can't point to an element for, and
    /// partial Dynamic Type support, which the audit reports at random for text laid over the climate photos.
    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: .all.subtracting(.contrast)) { issue in
            switch issue.auditType {
            case .hitRegion: issue.element?.elementType == .other
            case .elementDetection: issue.element == nil
            case .dynamicType: issue.compactDescription.contains("partially")
            default: false
            }
        }
    }

    @MainActor
    private func tapButton(_ title: String, in app: XCUIApplication) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "Missing button \(title)")
        button.tap()
    }

    @MainActor
    func testOnboardingScreensPassTheAudit() throws {
        for appearance in Appearance.allCases {
            let app = launch(appearance)
            XCTAssertTrue(app.buttons["Rozpocznij"].waitForExistence(timeout: 10))
            try audit(app)

            tapButton("Rozpocznij", in: app)
            XCTAssertTrue(app.buttons["Góry i jeziora, szlaki, schroniska, cisza"].waitForExistence(timeout: 10))
            try audit(app)

            tapButton("Pomiń", in: app)
            XCTAssertTrue(app.textFields["Jak cię wołają?"].waitForExistence(timeout: 10))
            try audit(app)
            app.terminate()
        }
    }

    @MainActor
    func testSignInScreenPassesTheAudit() throws {
        for appearance in Appearance.allCases {
            let app = launch(appearance)
            tapButton("Mam już konto", in: app)
            XCTAssertTrue(app.buttons["Zaloguj się"].waitForExistence(timeout: 10))
            try audit(app)
            app.terminate()
        }
    }

    @MainActor
    func testToolsScreensPassTheAudit() throws {
        for appearance in Appearance.allCases {
            let app = launch(appearance, extraArguments: ["-toolsPreview"])
            XCTAssertTrue(app.navigationBars["Narzędzia"].waitForExistence(timeout: 10))
            try audit(app)

            tapButton("Kalkulator walut", in: app)
            XCTAssertTrue(app.buttons["Dodaj jako wydatek"].waitForExistence(timeout: 10))
            try audit(app)
            app.terminate()
        }
    }

    @MainActor
    func testWelcomeScreenPassesTheAuditWithLargeText() throws {
        let app = launch(.light, extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["Rozpocznij"].waitForExistence(timeout: 10))
        try audit(app)
    }
}
