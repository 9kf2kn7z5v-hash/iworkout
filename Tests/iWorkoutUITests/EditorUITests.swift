#if targetEnvironment(simulator)
import XCTest

/// Local demo fixtures only. Do not exercise writes on a paired phone.
@MainActor
final class EditorUITests: XCTestCase {
    private func open(_ tool: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo-screen", "detail", "--demo-sessions", "seed"]
        app.launch()
        let options = app.buttons["session-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        let tools = app.buttons["Modifier et outils"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 8))
        tools.tap()
        for id in [tool] {
            let item = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 12), id)
            item.tap()
        }
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }

    func testExtractAndArchive() {
        let app = open("session-editor")
        let picker = app.descendants(matching: .any)["edit-action"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        picker.tap()
        app.buttons["Extraire une portion"].firstMatch.tap()
        let start = app.sliders["edit-start"]
        reveal(start, in: app)
        let before = start.value as? String
        start.adjust(toNormalizedSliderPosition: 0.25)
        XCTAssertNotEqual(start.value as? String, before)
        shot(app, "Sélection")
        let preview = app.buttons["edit-preview"]
        reveal(preview, in: app)
        preview.tap()
        let save = app.buttons["edit-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        shot(app, "Avant et après")
        save.tap()
        let library = app.descendants(matching: .any)["edit-saved-library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 12))
        reveal(library, in: app)
        library.tap()
        let item = app.descendants(matching: .any)["edit-library-item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.press(forDuration: 1)
        app.buttons["Archiver"].firstMatch.tap()
        app.buttons["Archivées"].firstMatch.tap()
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.press(forDuration: 1)
        app.buttons["Restaurer"].firstMatch.tap()
        app.buttons["Enregistrées"].firstMatch.tap()
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(app.navigationBars["Version locale"].waitForExistence(timeout: 8))
        shot(app, "Version locale")
    }

    func testNotesPersist() {
        let app = open("journal")
        let tags = app.textFields["journal-tags"]
        XCTAssertTrue(tags.waitForExistence(timeout: 10))
        reveal(tags, in: app)
        tags.tap()
        let tag = String(UUID().uuidString.prefix(6))
        tags.typeText(tag)
        app.swipeUp()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Le clavier doit se ranger en défilant")
        let save = app.buttons["journal-save"]
        reveal(save, in: app)
        save.tap()
        let journal = app.descendants(matching: .any)["journal"].firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 6))
        journal.tap()
        XCTAssertTrue(tags.waitForExistence(timeout: 6))
        XCTAssertTrue((tags.value as? String)?.localizedCaseInsensitiveContains(tag) == true)
        shot(app, "Journal annoté")
    }
}
#endif
