import XCTest

/// Page d'une séance de musculation : cartes, correction des séries et semaine.
final class StrengthUITests: ScreenCase {
    private func open_page(_ page: String, _ extra: [String] = []) {
        app.launchArguments = ["--demo-screen", "home", "--demo-sessions", "history", "--demo-page", page] + extra
        app.launch()
    }

    func testSessionCards() {
        open_page("strength-session")
        expect(any("session-layout"), 40)
        for card in ["muscles", "strengthFlow", "strengthEffort", "strengthSets", "strengthProgress", "strengthWeek"] {
            reveal(any("overview-" + card))
            scroll(180)
            shot(card)
        }
        // Une séance sans distance n'a ni splits, ni foulée.
        XCTAssertFalse(any("overview-card-splits").exists)
        XCTAssertFalse(app.staticTexts["Dynamique de course"].exists)
        for step in 0..<4 { scroll(420); scroll(420); shot("Suite \(step)") }
    }

    func testCorrection() {
        open_page("strength-session", ["--demo-index", "3"])
        expect(any("overview-muscles"), 40)
        let edit = app.buttons.matching(identifier: "strength-edit").firstMatch
        reveal(edit)
        edit.tap()
        expect(any("chip-calves")).tap()
        let add = any("add-set-calves")
        reveal(add)
        add.tap()
        let reps = app.textFields["reps-calves-1"].firstMatch
        reveal(reps)
        reps.tap()
        reps.typeText("15")
        app.buttons["strength-save"].tap()
        XCTAssertTrue(any("strength-save").waitForNonExistence(timeout: 8))
        expect(app.staticTexts["Mollets"].firstMatch)
        shot("Corrigée")
        // Retour aux séries de la montre.
        reveal(edit)
        edit.tap()
        let restore = app.buttons["Revenir aux séries de la montre"]
        for _ in 0..<12 where !restore.exists || !restore.isHittable { scroll(420) }
        restore.tap()
        XCTAssertTrue(restore.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Mollets"].waitForNonExistence(timeout: 5))
    }

    /// Toucher les abdos sur le mannequin de face les ajoute, toucher encore les retire.
    func testMannequinTap() {
        open_page("strength-editor", ["-strengthMannequin", "female"])
        let figure = expect(any("mannequin-female"), 40)
        let abs = figure.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0)).withOffset(.init(dx: -57, dy: 115))
        XCTAssertFalse(any("add-set-abs").exists)
        abs.tap()
        XCTAssertTrue(expect(any("chip-abs")).isSelected)
        shot("Abdos choisis")
        abs.tap()
        XCTAssertFalse(any("chip-abs").isSelected)
    }

    func testMannequinSetting() {
        launch("settings")
        open("profile-settings")
        expect(any("profile-sex"))
        expect(any("profile-age"))
        let picker = any("mannequin")
        reveal(picker)
        for name in ["Femme", "Homme"] {
            picker.tap()
            expect(app.buttons[name].firstMatch).tap()
            expect(app.descendants(matching: .any).matching(identifier: "mannequin").containing(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", name, name)).firstMatch)
            shot(name)
        }
    }

    func testProgressDark() {
        open_page("strength", ["-appAppearance", "dark"])
        expect(app.buttons["Semaine précédente"], 40).tap()
        shot("Semaine passée")
        reveal(any("strength-muscle"))
        scroll(200)
        shot("Progression")
    }
}
