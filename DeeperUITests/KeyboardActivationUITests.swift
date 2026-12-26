import XCTest

final class KeyboardActivationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeeperKeyboardCanBeEnabledAndRendered() throws {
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

        let app = XCUIApplication(bundleIdentifier: "com.deeperkeyboard.app")
        app.launch()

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

        // Third-party keyboard controls belong to XCUI's active keyboard
        // hierarchy, not the containing app's buttons collection.
        let space = keyboard.buttons.matching(
            NSPredicate(format: "label == %@", "Пробел")
        ).firstMatch
        XCTAssertTrue(space.waitForExistence(timeout: 8),
                      "Deeper keyboard is visible but its space key is missing. Keyboard tree: \\(keyboard.debugDescription)")
        space.tap()

        let tools = keyboard.buttons["Инструменты"]
        XCTAssertTrue(tools.waitForExistence(timeout: 5),
                      "Deeper's toolbar button is missing.")
        tools.tap()

        XCTAssertTrue(keyboard.buttons["Буфер обмена"].waitForExistence(timeout: 5),
                      "The expanded tools menu did not render its Clipboard action.")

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
