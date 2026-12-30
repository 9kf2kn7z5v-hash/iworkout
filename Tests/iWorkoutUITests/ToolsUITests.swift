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
        open("home-tools")
        shot("Outils")
        open("route-workshop")
        expect(app.navigationBars["Parcours et chrono"])
        expect(any("import-course"))
    }

    func testTrainingComposer() {
        launch("home")
        open("home-tools")
        open("training-planner")
        shot("Entraînements")
        open("training-new")
        expect(app.textFields["training-name"])
        shot("Séance à composer")
        choose_sport("Marche en extérieur")
        shot("Séance de marche")
        reveal(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Marche libre'")).firstMatch)
        shot("Étapes de marche")
        app.swipeDown(velocity: .fast)
        app.buttons["Annuler"].tap()
        expect(app.buttons["Abandonner"]).tap()
        // Un modèle de côtes contient du dénivelé : le tapis propose de l'adapter.
        let hills = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Côtes'")).firstMatch
        reveal(hills); hills.tap()
        expect(app.buttons["Personnaliser une copie"]).tap()
        choose_sport("Course sur tapis")
        expect(any("training-adapt"))
        XCTAssertFalse(app.buttons["training-save"].isEnabled)
        any("training-adapt").tap()
        XCTAssertTrue(app.buttons["training-save"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
    }

    /// Muscles, séries, répétitions et poids d'une séance de musculation.
    func testStrengthComposer() {
        launch("home")
        open("home-tools")
        open("strength-planner")
        expect(app.navigationBars["Séances de musculation"])
        shot("Séances de musculation")
        open("training-new")
        XCTAssertFalse(expect(app.buttons["training-save"]).isEnabled)
        // Glisser vers le bas range le clavier, sans passer par la touche retour.
        expect(any("training-name")).tap()
        expect(app.keyboards.firstMatch)
        app.swipeDown()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Le clavier doit se ranger en glissant")
        XCTAssertTrue(app.navigationBars["Musculation"].exists, "La fiche doit rester ouverte")
        any("chip-chest").tap()
        any("chip-back").tap()
        any("chip-abs").tap()
        any("chip-abs").tap()
        XCTAssertTrue(expect(any("training-total")).label.contains("2 muscles · 6 séries"), any("training-total").label)
        shot("Muscles choisis")
        reveal(any("exercise-chest"))
        any("exercise-chest").tap()
        // Répétitions × kilos × séries, sur une ligne. Le pas s'ajoute à la valeur tapée.
        type("8", in: "reps-chest-1")
        type("50", in: "kilos-chest-1")
        app.buttons["kilos-more-chest-1"].tap()
        XCTAssertEqual(any("kilos-chest-1").value as? String, "52,5")
        app.buttons["times-more-chest-1"].tap()
        XCTAssertEqual(any("times-chest-1").value as? String, "4")
        choose_rest("1:30", "rest-chest-1")
        XCTAssertEqual(any("rest-chest-1").value as? String, "1:30")
        shot("Séries d'un muscle")
        reveal(any("exercise-next"))
        any("exercise-next").tap()
        expect(any("set-add-back")).tap()
        type("6", in: "reps-back-2")
        app.buttons["reps-less-back-2"].tap()
        shot("Une série réglée à part")
        reveal(any("exercise-next"))
        any("exercise-next").tap()
        XCTAssertTrue(expect(any("exercise-chest")).label.contains("(8 × 52,5 kg) × 4"), any("exercise-chest").label)
        XCTAssertTrue(expect(any("exercise-back")).label.contains("10 rép. × 3\n5 rép. × 3"), any("exercise-back").label)
        shot("Séance préparée")
        app.buttons["training-save"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pectoraux et dos' AND label CONTAINS '2 exercices'")).firstMatch
        expect(saved).tap()
        expect(any("training-activity"))
        shot("Détail de la séance")
        // Les chiffres suivent les exercices, puis vient la programmation : la date ne s'affiche qu'à la demande.
        reveal(expect(any("strength-figures")))
        shot("Exercices et chiffres")
        reveal(any("training-schedule"))
        XCTAssertLessThan(any("strength-figures").frame.minY, any("training-schedule").frame.minY)
        XCTAssertFalse(any("training-date").exists)
        any("training-schedule").tap()
        expect(any("training-date")); expect(any("training-time"))
        shot("Date et heure")
        reveal(any("training-schedule-confirm"))
        any("training-schedule-confirm").tap()
        expect(any("training-planned"))
        XCTAssertFalse(any("training-date").exists)
        shot("Séance programmée")
        for _ in 0..<4 where !any("training-activity").exists { scroll(-420) }
        back()
        // La suppression est immédiate, sans confirmation.
        let all = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pectoraux et dos' AND label CONTAINS '2 exercices'"))
        expect(all.firstMatch)
        let count = all.count
        all.firstMatch.swipeLeft(velocity: .slow)
        let delete = expect(app.buttons["Supprimer"].firstMatch)
        shot("Actions de balayage")
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 5))
        XCTAssertEqual(all.count, count - 1)
    }

    /// L'exemple complet se lit d'un coup ; un modèle fourni se supprime de la liste ou de sa fiche, et se rétablit.
    func testBuiltInTemplates() {
        launch("home")
        open("home-tools"); reveal(any("strength-planner")); any("strength-planner").tap()
        func model(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        reveal(expect(model("Exemple complet"))); shot("Modèles")
        model("Exemple complet").tap()
        expect(any("training-activity")); shot("Exemple 1")
        reveal(any("strength-figures")); shot("Exemple 2")
        reveal(any("training-delete")); shot("Exemple 3")
        any("training-delete").tap()
        expect(app.buttons["Supprimer"].firstMatch).tap()
        XCTAssertTrue(any("training-activity").waitForNonExistence(timeout: 5))
        XCTAssertFalse(model("Exemple complet").exists)
        reveal(model("Bas du corps")); model("Bas du corps").swipeLeft()
        shot("Modèle balayé")
        expect(app.buttons["Supprimer"].firstMatch).tap()
        XCTAssertTrue(model("Bas du corps").waitForNonExistence(timeout: 5))
        // Le choix est gardé en quittant la page, et se défait en un geste.
        back(); reveal(any("strength-planner")); any("strength-planner").tap()
        reveal(any("training-restore")); shot("Modèles supprimés")
        XCTAssertFalse(model("Exemple complet").exists)
        any("training-restore").tap()
        expect(model("Exemple complet")); expect(model("Bas du corps"))
        XCTAssertTrue(any("training-restore").waitForNonExistence(timeout: 5))
    }

    /// Une séance programmée s'annule depuis sa fiche, date par date ou en une fois, ou depuis l'agenda.
    func testCancelPlannedTraining() {
        launch("home")
        open("home-tools"); reveal(any("strength-planner")); any("strength-planner").tap()
        let model = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bas du corps'")).firstMatch
        let dates = app.descendants(matching: .any).matching(identifier: "training-planned")
        func show() { reveal(expect(model)); model.tap(); expect(any("training-activity")) }
        func plan(times: Int = 1) {
            reveal(any("training-schedule")); any("training-schedule").tap()
            expect(any("training-date"))
            for _ in 1..<times { app.steppers.firstMatch.buttons.element(boundBy: 1).tap() }
            reveal(any("training-schedule-confirm")); any("training-schedule-confirm").tap()
            reveal(dates.firstMatch)
        }
        func leave() { for _ in 0..<4 where !any("training-activity").exists { scroll(-420) }; back() }
        show(); plan()
        XCTAssertFalse(any("training-unplan-all").exists, "Une seule date : un seul bouton")
        // La date reste visible, donc annulable, en revenant sur la fiche.
        leave(); show()
        reveal(dates.firstMatch); shot("Date à annuler")
        any("training-unplan").tap()
        XCTAssertTrue(dates.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(expect(any("training-schedule")).label, "Programmer la séance")
        plan(times: 4)
        reveal(any("training-unplan-all")); shot("Plusieurs dates")
        XCTAssertEqual(any("training-unplan-all").label, "Annuler les 4 dates")
        app.buttons.matching(identifier: "training-unplan").firstMatch.tap()
        XCTAssertTrue(any("training-unplan-all").wait(for: \.label, toEqual: "Annuler les 3 dates", timeout: 5))
        any("training-unplan-all").tap()
        expect(app.buttons["Annuler toutes les dates"].firstMatch).tap()
        XCTAssertTrue(dates.firstMatch.waitForNonExistence(timeout: 5))
        // Depuis l'agenda, la fiche de la date a le même bouton, puis se ferme.
        plan(); leave()
        app.buttons["Agenda"].tap()
        reveal(expect(model)); model.tap()
        reveal(any("training-unplan")); shot("Séance de l'agenda")
        any("training-unplan").tap()
        XCTAssertTrue(any("training-activity").waitForNonExistence(timeout: 5))
        XCTAssertFalse(model.exists)
    }

    /// Une ligne s'ajoute entre deux autres, se glisse par sa poignée et se supprime.
    func testStrengthLineOrder() {
        launch("home", page: "strength-composer")
        reveal(expect(any("exercise-chest"))); any("exercise-chest").tap()
        let reps = { (count: Int) in (1...count).map { self.any("reps-chest-\($0)").value as? String ?? "?" } }
        XCTAssertFalse(any("set-handle-chest-1").exists, "Une ligne seule ne se déplace pas")
        expect(any("set-add-chest")).tap()
        type("5", in: "reps-chest-2")
        any("set-insert-chest-1").tap()
        expect(any("reps-chest-3"))
        type("8", in: "reps-chest-2")
        app.buttons["times-less-chest-2"].tap()
        XCTAssertEqual(reps(3), ["10", "8", "5"])
        choose_rest("3:00", "rest-chest-2")
        reveal(any("set-handle-chest-2"))
        shot("Trois lignes")
        any("set-handle-chest-3").press(forDuration: 0.1, thenDragTo: any("set-handle-chest-1"), withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(reps(3), ["5", "10", "8"])
        XCTAssertEqual(any("rest-chest-3").value as? String, "3:00", "Le repos suit sa ligne")
        shot("Ligne déplacée")
        any("set-handle-chest-1").tap()
        expect(app.buttons["Descendre"].firstMatch)
        shot("Gestes d'une ligne")
        app.buttons["Supprimer cette ligne"].firstMatch.tap()
        XCTAssertTrue(any("reps-chest-3").waitForNonExistence(timeout: 5))
        XCTAssertEqual(reps(2), ["10", "8"])
    }

    /// Ordre des muscles, deuxième exercice, et réglages retrouvés quand un muscle est remis.
    func testStrengthProgramOrder() {
        launch("home", page: "strength-composer", extra: ["--demo-index", "1", "--demo-appearance", "dark"])
        let quads = expect(any("exercise-quads")), hams = expect(any("exercise-hamstrings"))
        shot("Modèle à modifier")
        reveal(hams)
        quads.press(forDuration: 1, thenDragTo: hams, withVelocity: .slow, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(hams.frame.minY, quads.frame.minY, "Le muscle glissé doit changer de place")
        quads.tap()
        reveal(any("exercise-add"))
        any("exercise-add").tap()
        reveal(any("times-more-quads-x2-1"))
        any("times-more-quads-x2-1").tap()
        shot("Deux exercices")
        reveal(any("exercise-next"))
        XCTAssertTrue(any("training-total").label.contains("4 muscles · 17 séries"), any("training-total").label)
        // La page est longue : ses premières lignes n'existent plus tant qu'elle n'est pas remontée.
        for _ in 0..<6 where !any("chip-quads").isHittable { scroll(-420) }
        any("chip-quads").tap()
        XCTAssertTrue(any("training-total").label.contains("3 muscles · 9 séries"), any("training-total").label)
        any("chip-quads").tap()
        XCTAssertTrue(any("training-total").label.contains("4 muscles · 17 séries"), any("training-total").label)
    }

    private func type(_ text: String, in identifier: String) {
        let field = expect(any(identifier))
        field.tap()
        // La valeur affichée est sélectionnée au toucher : elle est remplacée.
        Thread.sleep(forTimeInterval: 0.5)
        field.typeText(text)
    }

    private func choose_rest(_ value: String, _ identifier: String) {
        expect(any(identifier)).tap()
        expect(app.buttons[value].firstMatch).tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func choose_sport(_ title: String) {
        expect(any("training-sport")).tap()
        expect(app.buttons[title].firstMatch).tap()
        Thread.sleep(forTimeInterval: 0.6)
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
        open("home-tools")
        open("session-comparison")
        expect(app.navigationBars["Comparaison"])
        expect(any("comparison-add"))
        shot("Comparaison")
    }
}
