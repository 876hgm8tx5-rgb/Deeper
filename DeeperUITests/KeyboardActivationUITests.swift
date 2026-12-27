import XCTest

final class KeyboardActivationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeeperKeyboardCanBeEnabledAndRendered() throws {
        // Install and launch the containing app before opening Settings.
        // iOS only lists embedded keyboard extensions after the host app is installed.
        let app = XCUIApplication(bundleIdentifier: "com.deeperkeyboard.app")
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15),
                      "Deeper host app did not install and launch before keyboard registration.")

        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 12),
                      "iOS Settings did not enter foreground.")

        tapSettingsElement(containing: "General", in: settings)
        tapSettingsElement(containing: "Keyboard", in: settings)

        // On current iOS, General > Keyboard contains a row whose stable
        // accessibility identifier is KEYBOARDS. Tapping the StaticText
        // titled "Keyboards" only leaves us on the parent settings page.
        let keyboardsRow = settings.cells["KEYBOARDS"]
        XCTAssertTrue(keyboardsRow.waitForExistence(timeout: 8),
                      "General > Keyboard did not expose the KEYBOARDS navigation row.")
        keyboardsRow.tap()

        let addKeyboard = settings.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Add New Keyboard")
        ).firstMatch
        XCTAssertTrue(addKeyboard.waitForExistence(timeout: 8),
                      "The installed-keyboards screen did not show Add New Keyboard.")
        addKeyboard.tap()

        let deeper = settings.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Deeper")
        ).firstMatch
        XCTAssertTrue(deeper.waitForExistence(timeout: 8),
                      "Deeper is not listed among available keyboards.")
        deeper.tap()

        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10),
                      "Deeper host app did not return to foreground after enabling its keyboard.")

        let clipboardTab = app.tabBars.buttons["Clipboard"]
        XCTAssertTrue(clipboardTab.waitForExistence(timeout: 8),
                      "Deeper host app did not show its Clipboard tab.")
        clipboardTab.tap()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 8),
                      "Clipboard text editor is missing.")
        editor.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 12),
                      "No keyboard appeared after focusing the text editor.")

        // Third-party keyboard extensions are surfaced as an opaque keyboard
        // container in XCTest. Verify real text input using coordinate taps.
        let baselineHeight = keyboard.frame.height

        // Switch RU -> EN, type the first QWERTY key, then switch back and
        // type the first Russian key. Automatic word replacement is disabled.
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.06)).tap()
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.38)).tap()
        XCTAssertTrue((editor.value as? String ?? "").localizedCaseInsensitiveContains("q"),
                      "English layout did not insert q. Value: \(String(describing: editor.value))")

        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.06)).tap()
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.38)).tap()
        XCTAssertTrue((editor.value as? String ?? "").localizedCaseInsensitiveContains("й"),
                      "Russian layout did not insert й. Value: \(String(describing: editor.value))")

        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.91)).tap()
        XCTAssertTrue((editor.value as? String ?? "").contains(" "),
                      "The Deeper space-key tap did not insert a space.")

        // Expand the three-square tools menu and open the local clipboard panel.
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.06)).tap()
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.06)).tap()
        let clipboardExpanded = expectation(
            for: NSPredicate(format: "frame.height > %f", baselineHeight + 40),
            evaluatedWith: keyboard
        )
        wait(for: [clipboardExpanded], timeout: 8)

        // The wand opens the local proofreader panel and keeps the keyboard expanded.
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.06)).tap()
        let panelExpanded = expectation(
            for: NSPredicate(format: "frame.height > %f", baselineHeight + 90),
            evaluatedWith: keyboard
        )
        wait(for: [panelExpanded], timeout: 8)
        XCTAssertGreaterThan(keyboard.frame.width, 300)

        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Deeper-keyboard-active-expanded-tools"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tapSettingsElement(containing text: String, in app: XCUIApplication) {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let element = app.descendants(matching: .any).matching(predicate).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8),
                      "Could not find Settings element containing '\(text)'.")
        element.tap()
    }
}
