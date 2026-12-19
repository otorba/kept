import XCTest

@MainActor
final class KeptUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(dark: Bool) {
        continueAfterFailure = false
        app.launchEnvironment["KEPT_UI_SET"] = """
        {"format":"flashcards/1","title":"Phrasal verbs - work","kind":"vocabulary","cards":[
            {"front":"ramp up","back":"to increase the level or speed of an activity"},
            {"front":"roll out","back":"to release a product or feature in steps"},
            {"front":"sign off","back":"to give formal approval"},
            {"front":"phase out","back":"to stop using something in steps"},
            {"front":"push back","back":"to disagree with a plan or a request"},
            {"front":"follow up","back":"to take more action after an earlier contact"}
        ]}
        """
        #if os(macOS)
        app.launchEnvironment["KEPT_UI_APPEARANCE"] = dark ? "dark" : "light"
        #else
        app.launchArguments = ["-appearance", dark ? "2" : "1"]
        #endif
        app.launch()
        XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 10), app.debugDescription)
    }

    private func button(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR title BEGINSWITH %@", title, title)).firstMatch
    }

    private func press(_ control: XCUIElement) {
        XCTAssertTrue(control.exists || control.waitForExistence(timeout: 4), app.debugDescription)
        #if os(macOS)
        control.click()
        #else
        control.tap()
        #endif
    }

    private func capture(_ name: String) {
        #if os(macOS)
        let shot = app.windows.firstMatch.screenshot()
        #else
        let shot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLibraryToSet() {
        for dark in [false, true] {
            launch(dark: dark)
            capture("Library")
            press(button("Phrasal verbs"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 5), app.debugDescription)
            capture("Set")
            press(button("Learn"))
            XCTAssertTrue(button("End session").waitForExistence(timeout: 5), app.debugDescription)
            capture("Learn")
            press(button("End session"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 5))
            app.terminate()
        }
    }
}
