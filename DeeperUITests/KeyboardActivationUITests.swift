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

        // iOS Simulator may expose a third-party keyboard as a single
        // accessibility container. Tap the known space-key position and
        // verify the text proxy actually received the space character.
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.91)).tap()
        XCTAssertTrue((editor.value as? String ?? "").contains(" "),
                      "The Deeper space-key tap did not insert a space. Editor value: \(String(describing: editor.value))")

        // UIKit keyboard extension controls can be surfaced by XCTest under
        // the host application's global accessibility tree rather than .keyboards.
        let tools = app.descendants(matching: .button).matching(
            NSPredicate(format: "label == %@", "Инструменты")
        ).firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 8),
                      "Deeper's toolbar button is missing from the host accessibility tree. App tree: \(app.debugDescription)")
        tools.tap()

        let clipboardAction = app.descendants(matching: .button).matching(
            NSPredicate(format: "label == %@", "Буфер обмена")
        ).firstMatch
        XCTAssertTrue(clipboardAction.waitForExistence(timeout: 8),
                      "The expanded tools menu did not render its Clipboard action. App tree: \(app.debugDescription)")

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
