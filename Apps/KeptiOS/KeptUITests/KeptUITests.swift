import XCTest

@MainActor
final class KeptUITests: XCTestCase {
    private let app = XCUIApplication()
    private let sessionID = UUID().uuidString

    private func launch(dark: Bool, count: Int = 6) {
        let cards = [
            #"{"id":"ramp","front":"ramp up","back":"to increase the level or speed of an activity","example":"We ramp up production in June."}"#,
            #"{"id":"roll","front":"roll out","back":"to release a product or feature in steps"}"#,
            #"{"front":"sign off","back":"to give formal approval"}"#,
            #"{"front":"phase out","back":"to stop using something in steps"}"#,
            #"{"front":"push back","back":"to disagree with a plan or a request"}"#,
            #"{"front":"follow up","back":"to take more action after an earlier contact"}"#
        ]
        app.launchEnvironment["KEPT_UI_SET"] = """
        {"format":"flashcards/1","title":"Phrasal verbs - work","kind":"vocabulary",
         "cards":[\(cards.prefix(count).joined(separator: ","))]}
        """
        start(dark: dark)
        XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 10), app.debugDescription)
    }

    private func start(dark: Bool) {
        continueAfterFailure = false
        app.launchEnvironment["KEPT_UI_SESSION"] = sessionID
        #if os(macOS)
        app.launchEnvironment["KEPT_UI_APPEARANCE"] = dark ? "dark" : "light"
        app.launchArguments = []
        #else
        app.launchArguments = ["-appearance", dark ? "2" : "1"]
        #endif
        app.launchArguments += ["-speaksAnswers", "NO", "-playsSounds", "NO"]
        app.launch()
    }

    private func relaunch(dark: Bool) {
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "KEPT_UI_SET")
        start(dark: dark)
    }

    private func openVaultSettings() {
        #if os(macOS)
        press(button("Vault"))
        #else
        press(button("Settings"))
        #endif
    }

    func testReconnectsWithoutReopeningOrForgettingTheVault() {
        app.launchEnvironment["KEPT_UI_OUTAGE"] = "1"
        launch(dark: false)
        XCTAssertTrue(app.staticTexts["Reconnecting to vault…"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertFalse(button("New set").isEnabled)
        XCTAssertTrue(app.staticTexts["Reconnecting to vault…"].waitForNonExistence(timeout: 14))
        XCTAssertTrue(button("New set").isEnabled)
        press(button("Phrasal verbs"))
        XCTAssertTrue(button("Edit set").waitForExistence(timeout: 3))
        relaunch(dark: true)
        XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 5))
        app.terminate()
    }

    func testReopenAndForgetVault() {
        launch(dark: false)
        relaunch(dark: true)
        XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 5), app.debugDescription)
        openVaultSettings()
        press(button("Open another vault"))
        XCTAssertTrue(button("Create a new vault").waitForExistence(timeout: 4))
        relaunch(dark: false)
        XCTAssertTrue(button("Open a vault").waitForExistence(timeout: 4))
        app.terminate()
    }

    func testDeleteAndRecoverSet() {
        for dark in [false, true] {
            launch(dark: dark, count: 2)
            press(button("Phrasal verbs"))
            press(button("Edit set"))
            press(button("Delete set"))
            press(app.buttons["Keep set"])
            XCTAssertTrue(button("Delete set").exists)
            press(button("Delete set"))
            press(app.buttons["Delete"])
            XCTAssertTrue(button("New set").waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(button("Phrasal verbs").exists)
            XCTAssertFalse(button("Continue to sort").exists)
            capture("Empty library")
            openVaultSettings()
            press(button("Backups"))
            XCTAssertTrue(button("Before deletion").waitForExistence(timeout: 4), app.debugDescription)
            capture("Backups")
            press(button("Before deletion"))
            press(app.buttons["Restore copy"])
            XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 6), app.debugDescription)
            XCTAssertTrue(button("Recovered").exists)
            capture("Recovered vault")
            relaunch(dark: dark)
            XCTAssertTrue(button("Phrasal verbs").waitForExistence(timeout: 6))
            XCTAssertTrue(button("Recovered").exists)
            app.terminate()
        }
    }

    #if KEPT_NOTIFICATION_TESTS
    func testReminderDeliveryAndCancellation() {
        app.launchEnvironment["KEPT_UI_NOTIFICATION"] = "1"
        app.launchEnvironment["KEPT_UI_SET"] = """
        {"format":"flashcards/1","title":"Notification test","kind":"general",
         "cards":[{"front":"Question","back":"Answer"}]}
        """
        start(dark: false)
        #if targetEnvironment(simulator)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 6) { allow.tap() }
        #endif
        XCTAssertTrue(button("Notification test").waitForExistence(timeout: 110), app.debugDescription)
        app.terminate()
    }
    #endif

    func testDailyBackup() {
        launch(dark: false, count: 1)
        openVaultSettings()
        press(button("Backups"))
        press(button("Daily backup"))
        press(app.buttons["Cancel"])
        XCTAssertTrue(button("Daily backup").exists)
        press(button("Daily backup"))
        press(app.buttons["Restore copy"])
        XCTAssertTrue(button("Recovered").waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(button("Phrasal verbs").exists)
        app.terminate()
    }

    func testWelcome() {
        for dark in [false, true] {
            start(dark: dark)
            XCTAssertTrue(button("Open a vault").waitForExistence(timeout: 5))
            XCTAssertTrue(button("Create a new vault").isHittable)
            capture("Welcome")
            app.terminate()
        }
    }

    private func button(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR title BEGINSWITH %@", title, title)).firstMatch
    }

    #if os(iOS)
    private var answerButtons: [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@",
            ".*(ramp up|roll out|sign off|phase out|push back|follow up).*")).allElementsBoundByIndex
    }
    #endif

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

    func testStatistics() {
        for dark in [false, true] {
            let now = Date.now
            let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
            let time = now.formatted(format)
            let earlier = [45, 37, 34, 32, 25, 18, 17, 15, 11, 6, 5, 3, 2].enumerated().map { index, days in
                let stamp = Calendar.current.date(byAdding: .day, value: -days, to: now)!.formatted(format)
                let id = index < 5 ? "roll" : "ramp"
                let grade = index.isMultiple(of: 3) ? 1 : 3
                return "{\"at\":\"\(stamp)\",\"card\":\"\(id)\",\"type\":\"review\",\"grade\":\(grade)}"
            }.joined(separator: "\n")
            app.launchEnvironment["KEPT_UI_PROGRESS"] = """
            \(earlier)
            {"at":"\(time)","card":"ramp","type":"practice","attempt":{"mode":"learn","prompt":"choice","outcome":"correct"}}
            {"at":"\(time)","card":"ramp","type":"review","grade":1,"attempt":{"mode":"write","prompt":"typing","outcome":"wrong"}}
            """
            launch(dark: dark, count: 2)
            XCTAssertTrue(button("Statistics").waitForExistence(timeout: 3))
            press(button("Statistics"))
            XCTAssertTrue(app.staticTexts["Activity"].waitForExistence(timeout: 5))
            capture("Statistics")
            let detail = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "1 review · 1 practice answer ·", "1 review · 1 practice answer ·")).firstMatch
            XCTAssertTrue(detail.exists)
            let today = app.buttons.matching(NSPredicate(format: "value == %@", "2 study actions")).firstMatch
            press(app.buttons.matching(NSPredicate(format: "value == %@", "0 study actions")).firstMatch)
            XCTAssertFalse(detail.exists)
            press(today)
            XCTAssertTrue(detail.exists)
            #if os(iOS)
            XCTAssertGreaterThanOrEqual(today.frame.height, 44)
            press(app.buttons["12 weeks"])
            #else
            press(app.radioButtons["12 weeks"])
            #endif
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Last 12 weeks", "Last 12 weeks")).firstMatch.waitForExistence(timeout: 5))
            capture("Trends")
            press(button("Edit goals"))
            press(button("Daily goal"))
            press(button("Weekly goal"))
            capture("Goals")
            press(button("Save goals"))
            XCTAssertTrue(app.staticTexts["1 of 10 reviews"].waitForExistence(timeout: 4))
            press(button("Word history"))
            press(button("ramp up"))
            XCTAssertTrue(button("Practice this word").waitForExistence(timeout: 3))
            capture("Word history")
            press(button("Practice this word"))
            let field = app.textFields.firstMatch
            press(field)
            field.typeText("ramp up")
            press(button("Check"))
            press(button("Continue"))
            XCTAssertTrue(app.staticTexts["Activity"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["1 of 10 reviews"].exists)
            app.terminate()
        }
    }

    func testStatisticsEmptyAndForgottenWords() {
        launch(dark: false, count: 2)
        press(button("Statistics"))
        XCTAssertTrue(app.staticTexts.matching(identifier: "0 active days").firstMatch.waitForExistence(timeout: 5))
        capture("No data")
        press(button("Word history"))
        press(button("roll out"))
        XCTAssertTrue(app.staticTexts["No attempts recorded yet."].waitForExistence(timeout: 3))
        app.terminate()

        let stamp = Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt))
        app.launchEnvironment["KEPT_UI_PROGRESS"] = """
        {"at":"\(stamp)","card":"ramp","type":"review","grade":1,"attempt":{"mode":"write","prompt":"typing","outcome":"wrong"}}
        """
        launch(dark: true, count: 2)
        press(button("Statistics"))
        XCTAssertTrue(app.staticTexts["Activity"].waitForExistence(timeout: 5))
        #if os(iOS)
        app.swipeUp()
        app.swipeUp()
        #else
        app.staticTexts["Activity"].scroll(byDeltaX: 0, deltaY: -1200)
        #endif
        capture("Statistics practice")
        press(button("ramp up"))
        XCTAssertTrue(button("Practice this word").waitForExistence(timeout: 3))
        app.terminate()
    }

    func testVocabularyTools() {
        for dark in [false, true] {
            app.launchEnvironment["KEPT_UI_PROGRESS"] = """
            {"at":"2026-01-10T12:00:00.000Z","card":"ramp","type":"review","grade":1,"attempt":{"mode":"learn","prompt":"choice","outcome":"wrong","confusedWith":"roll"}}
            """
            launch(dark: dark, count: 2)
            press(button("Phrasal verbs"))
            press(button("Focus practice"))
            XCTAssertTrue(button("roll out").waitForExistence(timeout: 3))
            capture("Contrast")
            press(button("ramp up"))
            press(button("Continue"))
            XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 3))
            press(button("End session"))
            press(button("Spelling"))
            XCTAssertTrue(button("Hear word").waitForExistence(timeout: 3))
            press(button("Hear word"))
            capture("Spelling")
            press(button("I do not know"))
            XCTAssertTrue(app.staticTexts["ramp up"].waitForExistence(timeout: 3))
            press(button("End session"))
            press(button("Edit set"))
            press(button("More answers and examples"))
            #if os(iOS)
            XCTAssertGreaterThanOrEqual(button("Add answer").frame.height, 44)
            XCTAssertGreaterThanOrEqual(button("Add example").frame.height, 44)
            #endif
            press(button("Add answer"))
            let alias = app.descendants(matching: .any).matching(identifier: "Alternative answer").firstMatch
            press(alias)
            alias.typeText("accelerate")
            press(button("Add example"))
            let example = app.descendants(matching: .any).matching(identifier: "Additional example").firstMatch
            press(example)
            example.typeText("They ramp up hiring.")
            capture("Vocabulary editor")
            press(button("Done"))
            press(button("Write"))
            let answer = app.textFields.firstMatch
            press(answer)
            answer.typeText("accelerate")
            press(button("Check"))
            XCTAssertTrue(app.staticTexts["Correct"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.staticTexts["They ramp up hiring."].exists)
            capture("Vocabulary feedback")
            press(button("End session"))
            app.terminate()
        }
    }

    /// Space on Mac, the button on iPhone.
    private func proceed(_ title: String) {
        XCTAssertTrue(button(title).waitForExistence(timeout: 4), app.debugDescription)
        #if os(macOS)
        app.typeKey(.space, modifierFlags: [])
        #else
        press(button(title))
        #endif
    }

    func testStudyMixesQuestionsAndCelebrates() {
        for dark in [false, true] {
            launch(dark: dark, count: 2)
            press(button("Phrasal verbs"))
            press(app.buttons["mode.Study"])
            proceed("Next word")
            proceed("Start practice")
            XCTAssertTrue(app.staticTexts["1 of 2"].exists || app.staticTexts["Round 1"].exists)
            for step in 0..<12 {
                if button("I do not know").exists {
                    let field = app.textFields.firstMatch
                    press(field)
                    field.typeText("typo")
                    press(button("Check"))
                    capture("Study recall \(step)")
                    press(button("I was correct"))
                } else if button("True").exists {
                    capture("Study true or false \(step)")
                    let truths = ["“ramp up” means “to increase", "“roll out” means “to release"]
                    let isTrue = truths.contains { text(containing: $0).exists }
                    press(button(isTrue ? "True" : "False"))
                    XCTAssertFalse(button("I was correct").exists)
                    proceed("Continue")
                } else if button("ramp up").exists {
                    press(button(text(containing: "to increase").exists ? "ramp up" : "roll out"))
                    proceed("Continue")
                } else { break }
            }
            XCTAssertTrue(button("Edit set").waitForExistence(timeout: 4), app.debugDescription)
            capture("Session complete")
            openSounds()
            capture("Sound settings")
            app.terminate()
        }
    }

    private func text(containing part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", part, part)).firstMatch
    }

    private func openSounds() {
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        let toggle = app.staticTexts.matching(NSPredicate(format: "value == %@", "Say the word after each answer")).firstMatch
        #else
        press(button("Library"))
        press(button("Settings"))
        let toggle = app.switches["Say the word after each answer"]
        #endif
        XCTAssertTrue(toggle.waitForExistence(timeout: 4), app.debugDescription)
    }

    func testRepeatedTermNeedsConfirmation() {
        launch(dark: false, count: 1)
        press(button("New set"))
        for (index, text) in ["Second set", "RAMP UP", "to raise"].enumerated() {
            let field = app.textFields.element(boundBy: index)
            press(field)
            field.typeText(text)
        }
        press(button("Done"))
        press(app.buttons["Go back"])
        XCTAssertTrue(button("Done").exists)
        press(button("Done"))
        press(app.buttons["Save anyway"])
        XCTAssertTrue(button("Edit set").waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Second set"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'due today' OR value CONTAINS 'due today'")).firstMatch.exists)
        app.terminate()
    }

    func testLibraryToSet() {
        for dark in [false, true] {
            launch(dark: dark)
            capture("Library")
            XCTAssertLessThan(button("Open Review").frame.minY, button("Continue").frame.minY)
            #if os(iOS)
            XCTAssertTrue(button("Study Vault").exists)
            XCTAssertGreaterThanOrEqual(button("Settings").frame.height, 44)
            XCTAssertLessThanOrEqual(button("Phrasal verbs").frame.height, 85)
            #else
            let mark = app.staticTexts.matching(NSPredicate(format: "value == 'Kept'")).firstMatch
            let vault = button("Study Vault")
            XCTAssertTrue(mark.exists)
            XCTAssertGreaterThan(mark.frame.minY, vault.frame.maxY)
            XCTAssertLessThan(mark.frame.maxY, button("Review").frame.minY)
            XCTAssertLessThan(mark.frame.minX - vault.frame.minX, 40)
            #endif
            press(button("Phrasal verbs"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 5), app.debugDescription)
            capture("Set")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(
                format: "label CONTAINS '6 due today' OR value CONTAINS '6 due today'")).firstMatch.exists)
            #if os(iOS)
            XCTAssertGreaterThan(button("Learn").frame.minY, button("Flashcards").frame.minY)
            XCTAssertGreaterThan(button("Test").frame.width, app.frame.width * 0.8)
            #endif
            press(button("Learn"))
            XCTAssertTrue(button("End session").waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(app.staticTexts["ramp up"].waitForExistence(timeout: 3), app.debugDescription)
            XCTAssertTrue(app.staticTexts["to increase the level or speed of an activity"].exists)
            XCTAssertTrue(app.staticTexts["We ramp up production in June."].exists)
            XCTAssertFalse(button("Check").exists)
            capture("First exposure")
            for _ in 1..<5 { press(button("Next word")) }
            XCTAssertTrue(app.staticTexts["push back"].exists)
            press(button("Start practice"))
            capture("Learn")
            #if os(iOS)
            XCTAssertTrue(app.staticTexts["1 of 6"].exists)
            let choices = answerButtons
            XCTAssertEqual(choices.count, 4)
            for choice in choices {
                XCTAssertGreaterThan(choice.frame.width, app.frame.width * 0.8)
                XCTAssertTrue(choice.isHittable)
            }
            #endif
            press(button("End session"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testStudyControls() {
        for dark in [false, true] {
            launch(dark: dark)
            press(button("Open Review"))
            capture("Review")
            #if os(iOS)
            XCTAssertGreaterThan(button("Start review").frame.width, app.frame.width * 0.75)
            #endif
            press(button("Library"))
            press(button("Continue"))
            press(button("New to me"))
            capture("Sort")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1 New' OR value CONTAINS '1 New'")).firstMatch.exists)
            press(button("Undo"))
            press(button("Stop and continue later"))
            press(button("Flashcards"))
            capture("Flashcards")
            #if os(iOS)
            XCTAssertGreaterThanOrEqual(button("Show answer").frame.height, 54)
            XCTAssertTrue(app.staticTexts["Tap the card to see the answer"].exists)
            #endif
            #if os(macOS)
            app.typeKey(.space, modifierFlags: [])
            #else
            press(button("Show answer"))
            #endif
            let again = button("Again")
            XCTAssertTrue(again.waitForExistence(timeout: 3), app.debugDescription)
            capture("Grades")
            XCTAssertEqual(again.frame.minY, button("Easy").frame.minY, accuracy: 1)
            #if os(macOS)
            app.typeKey("3", modifierFlags: [])
            #else
            press(button("Good"))
            #endif
            XCTAssertTrue(app.staticTexts["2 of 6"].waitForExistence(timeout: 3), app.debugDescription)
            press(button("End session"))
            press(button("Match"))
            capture("Match")
            #if os(iOS)
            let tiles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'to ' OR label IN %@",
                ["ramp up", "roll out", "sign off", "phase out", "push back", "follow up"]))
            XCTAssertEqual(tiles.count, 12)
            XCTAssertTrue(tiles.allElementsBoundByIndex.allSatisfy { app.frame.contains($0.frame) })
            #endif
            let term = button("ramp up")
            let definition = button("to increase")
            press(term)
            press(definition)
            capture("Matched")
            XCTAssertTrue(term.exists && !term.isEnabled)
            XCTAssertTrue(definition.exists && !definition.isEnabled)
            app.terminate()
        }
    }

    func testEditorWriteAndTest() {
        for dark in [false, true] {
            launch(dark: dark)
            press(button("Phrasal verbs"))
            press(button("Edit set"))
            capture("Editor")
            #if os(iOS)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            #endif
            press(button("Cancel"))
            press(button("Write"))
            capture("Write")
            press(button("I do not know"))
            capture("Feedback")
            #if os(iOS)
            XCTAssertEqual(button("Continue").frame.minY, button("I was correct").frame.minY, accuracy: 1)
            #endif
            press(button("I was correct"))
            XCTAssertTrue(app.staticTexts["2 of 6"].waitForExistence(timeout: 3))
            press(button("End session"))
            press(button("Test"))
            capture("Test")
            #if os(iOS)
            let options = answerButtons
            XCTAssertGreaterThanOrEqual(options.count, 4)
            for option in options.prefix(4) {
                XCTAssertGreaterThan(option.frame.width, app.frame.width * 0.7)
            }
            #endif
            press(button("Submit"))
            capture("Result")
            #if os(iOS)
            XCTAssertTrue(app.staticTexts["Test result"].exists)
            XCTAssertGreaterThan(button("Study the").frame.width, app.frame.width * 0.75)
            #endif
            press(button("New test"))
            press(button("End test"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    func testMasteredVocabulary() {
        app.launchEnvironment["KEPT_UI_PROGRESS"] = """
        {"at":"2025-01-01T10:00:00.000Z","card":"ramp","type":"review","grade":4}
        {"at":"2025-01-11T10:00:00.000Z","card":"ramp","type":"review","grade":4}
        """
        for dark in [false, true] {
            launch(dark: dark, count: 1)
            press(button("Phrasal verbs"))
            press(button("Learn"))
            XCTAssertTrue(app.staticTexts["We ______ production in June."].waitForExistence(timeout: 3), app.debugDescription)
            XCTAssertFalse(app.staticTexts["We ramp up production in June."].exists)
            capture("In context")
            for _ in 0..<2 {
                press(button("I do not know"))
                XCTAssertTrue(app.staticTexts["We ramp up production in June."].waitForExistence(timeout: 3))
                press(button("Continue"))
                XCTAssertFalse(app.staticTexts["We ______ production in June."].exists)
            }
            XCTAssertTrue(app.staticTexts["Starts with r"].waitForExistence(timeout: 3))
            capture("Recall hint")
            let field = app.textFields.firstMatch
            press(field)
            field.typeText("ramp up")
            press(button("Check"))
            press(button("Continue"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    func testVocabularyReview() {
        for dark in [false, true] {
            launch(dark: dark, count: 2)
            press(button("Open Review"))
            press(button("Start review"))
            press(button("Next word"))
            press(button("Start practice"))
            let firstPrompt = app.staticTexts["to increase the level or speed of an activity"]
            for _ in 0..<2 {
                let term = firstPrompt.exists ? "ramp up" : "roll out"
                press(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR title CONTAINS %@", term, term)).firstMatch)
                XCTAssertTrue(app.staticTexts["The card moves to Typing."].waitForExistence(timeout: 3))
                press(button("Continue"))
            }
            capture("Recall")
            press(button("I do not know"))
            press(button("Continue"))
            for _ in 0..<2 {
                let field = app.textFields.firstMatch
                press(field)
                field.typeText(firstPrompt.exists ? "ramp up" : "roll out")
                press(button("Check"))
                XCTAssertTrue(app.staticTexts["Correct"].waitForExistence(timeout: 3))
                press(button("Continue"))
            }
            XCTAssertTrue(app.staticTexts["1 missed"].waitForExistence(timeout: 4), app.debugDescription)
            XCTAssertTrue(app.staticTexts["1 correct at the first try"].exists)
            capture("Recall summary")
            app.terminate()
        }
    }

    func testReviewAndRestore() {
        for dark in [false, true] {
            launch(dark: dark, count: 1)
            press(button("Open Review"))
            press(button("Review settings"))
            capture("Review settings")
            press(button("Cancel"))
            press(button("Start review"))
            press(button("Start practice"))
            press(button("I do not know"))
            press(button("Continue"))
            let field = app.textFields.firstMatch
            press(field)
            field.typeText("ramp up")
            press(button("Check"))
            press(button("Continue"))
            XCTAssertTrue(app.staticTexts["Review complete"].waitForExistence(timeout: 4), app.debugDescription)
            capture("Summary")
            #if os(iOS)
            XCTAssertGreaterThan(button("Done").frame.width, app.frame.width * 0.8)
            XCTAssertGreaterThan(button("Done").frame.minY, button("Study the missed").frame.minY)
            #endif
            press(button("Done"))
            press(button("Library"))
            press(button("Phrasal verbs"))
            press(button("Flashcards"))
            press(button("Set aside"))
            #if os(iOS)
            press(button("Set aside 1"))
            #else
            press(app.radioButtons["Set aside 1"])
            #endif
            capture("Set aside")
            #if os(iOS)
            XCTAssertGreaterThanOrEqual(app.buttons["Restore"].frame.width, 88)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'One check on '")).firstMatch.exists)
            #endif
            press(button("Restore all"))
            XCTAssertTrue(button("Flashcards").waitForExistence(timeout: 3))
            press(button("Library"))
            #if os(iOS)
            press(button("Settings"))
            capture("Settings")
            press(button("Import JSON"))
            #else
            press(button("Vault"))
            capture("Vault")
            press(button("Import"))
            #endif
            XCTAssertTrue(button("Check").waitForExistence(timeout: 3))
            capture("Import")
            #if os(iOS)
            press(button("Cancel"))
            XCTAssertTrue(button("Import JSON").waitForExistence(timeout: 3))
            press(button("Review settings"))
            press(button("Cancel"))
            XCTAssertTrue(button("Import JSON").waitForExistence(timeout: 3))
            #endif
            app.terminate()
        }
    }
}
