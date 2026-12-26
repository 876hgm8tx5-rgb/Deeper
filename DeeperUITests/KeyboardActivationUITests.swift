import XCTest

final class KeyboardActivationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeeperKeyboardCanBeEnabledAndRendered() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 15),
                      "iOS Settings did not enter foreground.")
        print("SETTINGS_ACCESSIBILITY_TREE_BEGIN")
        print(settings.debugDescription)
        print("SETTINGS_ACCESSIBILITY_TREE_END")

        // Settings' hierarchy differs between simulator/iOS releases. Search all
        // accessible element types, not only table cells.
        tapSettingsElement(containing: "General", in: settings)
        tapSettingsElement(containing: "Keyboard", in: settings)
        tapSettingsElement(containing: "Keyboards", in: settings)
        tapSettingsElement(containing: "Add New Keyboard", in: settings)

        let deeper = settings.cells.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Deeper")
        ).firstMatch
        XCTAssertTrue(deeper.waitForExistence(timeout: 10), "Deeper is not listed among available keyboards in iOS Settings.")
        deeper.tap()

        let app = XCUIApplication(bundleIdentifier: "com.deeperkeyboard.app")
        app.launch()

        let clipboardTab = app.tabBars.buttons["Clipboard"]
        XCTAssertTrue(clipboardTab.waitForExistence(timeout: 10), "Deeper host app did not show its tab bar.")
        clipboardTab.tap()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "Clipboard editor is missing.")
        editor.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 15), "No keyboard appeared after focusing the text editor.")

        let space = keyboard.buttons["Пробел"]
        XCTAssertTrue(space.waitForExistence(timeout: 5), "The system keyboard appeared, but Deeper's custom keyboard key 'Пробел' was not found.")
        space.tap()

        let tools = keyboard.buttons["Инструменты"]
        XCTAssertTrue(tools.waitForExistence(timeout: 5), "Deeper's toolbar button is missing.")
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
        XCTAssertTrue(element.waitForExistence(timeout: 20),
                      "Could not find Settings element containing '\(text)'. Accessibility tree: \(app.debugDescription)")
        element.tap()
    }
}
