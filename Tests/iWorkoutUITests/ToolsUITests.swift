import XCTest

/// Outils : parcours, entraînements, copies, comparaison.
final class ToolsUITests: ScreenCase {
    func testRouteFromActivity() {
        launch("detail")
        option("Modifier et outils")
        open("route-workshop")
        expect(app.navigationBars["Parcours et chrono"])
        shot("Parcours repris d'une séance")
        for identifier in ["save-course", "activate-course"] { reveal(any(identifier)) }
        shot("Objectif")
    }

    /// Enregistre un parcours, le retrouve, le renomme, le duplique, puis supprime les deux exemplaires.
    func testCourseLibrary() {
        launch("detail")
        option("Modifier et outils")
        open("route-workshop")
        // Dépend du réseau : sans réponse, la suite du test reste valable.
        let weather = app.buttons["Consulter Open-Meteo"].firstMatch
        reveal(weather)
        weather.tap()
        let wind = app.staticTexts["Vent sur le parcours"].firstMatch
        if wind.waitForExistence(timeout: 12) { reveal(wind); shot("Vent") }
        reveal(any("save-course"))
        any("save-course").tap()
        expect(app.alerts.buttons["OK"], 8, "L'enregistrement doit être confirmé").tap()
        let library = any("course-library")
        for _ in 0..<12 where !(library.exists && library.frame.midY > 150) { scroll(-420) }
        library.tap()
        let items = app.buttons.matching(identifier: "course-item")
        expect(items.firstMatch)
        let count = items.count
        let name = "Essai " + UUID().uuidString.prefix(4)
        items.firstMatch.press(forDuration: 1)
        expect(app.buttons["Renommer"].firstMatch).tap()
        let field = expect(app.alerts.textFields.firstMatch)
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40) + name)
        app.alerts.buttons["Enregistrer"].tap()
        let renamed = app.buttons.matching(NSPredicate(format: "identifier == 'course-item' AND label CONTAINS %@", name))
        expect(renamed.firstMatch, 8, "Parcours renommé")
        renamed.firstMatch.press(forDuration: 1)
        expect(app.buttons["Dupliquer"].firstMatch).tap()
        let doubled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count + 1), object: items)
        XCTAssertEqual(XCTWaiter.wait(for: [doubled], timeout: 8), .completed)
        shot("Mes parcours")
        for _ in 0..<2 {
            renamed.firstMatch.press(forDuration: 1)
            expect(app.buttons["Supprimer"].firstMatch).tap()
            expect(app.buttons["Supprimer le parcours"].firstMatch, 8, "La suppression doit demander confirmation").tap()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(renamed.count, 0)
    }

    func testRouteWorkshopEmpty() {
        launch("home")
        expect(any("workout-tools"))
        reveal(any("workout-tools"))
        open("workout-tools")
        shot("Outils")
        open("route-workshop")
        expect(app.navigationBars["Parcours et chrono"])
        expect(any("import-course"))
    }

    func testTrainingComposer() {
        launch("home")
        expect(any("workout-tools"))
        reveal(any("workout-tools"))
        open("workout-tools")
        open("training-planner")
        shot("Entraînements")
        open("training-new")
        expect(app.textFields["training-name"])
        shot("Séance à composer")
    }

    func testCopyPreview() {
        launch("detail")
        option("Modifier et outils")
        open("session-editor")
        expect(app.navigationBars["Modifier ou copier"])
        reveal(any("edit-preview"))
        any("edit-preview").tap()
        expect(app.buttons["edit-save"])
        shot("Avant et après")
    }

    /// La course officielle se découpe sans toucher à l'original : rien n'est enregistré ici.
    func testOfficialRace() {
        launch("detail")
        option("Modifier et outils")
        open("session-editor")
        open("edit-action")
        expect(app.buttons["Extraire la course officielle"].firstMatch).tap()
        let race = any("race-5000")
        expect(race)
        reveal(race)
        race.tap()
        reveal(any("edit-preview"))
        any("edit-preview").tap()
        expect(app.buttons["edit-save"])
        expect(app.staticTexts["5,0 km"].firstMatch, 5, "La portion doit mesurer 5 km")
        shot("Course officielle")
    }

    func testComparison() {
        launch("home")
        expect(any("workout-tools"))
        reveal(any("workout-tools"))
        open("workout-tools")
        open("session-comparison")
        expect(app.navigationBars["Comparaison"])
        expect(any("comparison-add"))
        shot("Comparaison")
    }
}
