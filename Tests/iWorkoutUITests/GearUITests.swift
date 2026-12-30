import XCTest

/// Chaussures et vélos : ajout depuis les réglages, séance, archives.
final class GearUITests: ScreenCase {
    private func fill(_ identifier: String, _ text: String) {
        let field = any(identifier)
        reveal(field)
        field.tap()
        field.typeText(text)
    }

    /// Un interrupteur de formulaire se touche sur sa partie droite.
    private func turnOn(_ sport: String) {
        let toggle = app.switches["gear-sport-" + sport].firstMatch
        reveal(toggle)
        // Le clavier recouvre la ligne : le toucher tomberait sur une touche.
        let done = app.buttons["gear-keyboard-done"].firstMatch
        if done.exists { done.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4)); reveal(toggle) }
        toggle.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap()
        let isOn = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [isOn], timeout: 4), .completed, sport)
    }

    func testAddAssignAndArchive() {
        let name = "Essai\(Int.random(in: 1_000...9_999))"
        launch("settings")
        reveal(any("gear-settings"))
        any("gear-settings").tap()
        open("gear-add-shoes")
        fill("gear-brand", "Nike")
        fill("gear-model", name)
        fill("gear-limit", "700")
        turnOn("Course à pied")
        turnOn("Marche")
        XCTAssertEqual(any("gear-limit").value as? String, "700")
        fill("gear-notes", "Taille 43")
        shot("Formulaire")
        any("gear-save").tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        expect(row)
        shot("Liste")
        row.tap()
        expect(any("gear-distance"))
        XCTAssertTrue(app.staticTexts["Taille 43"].exists)
        shot("Fiche")

        // Affectation à la main : la séance la plus récente s'ajoute au kilométrage.
        let before = any("gear-distance").label
        reveal(any("gear-sessions"))
        any("gear-sessions").tap()
        let session = expect(any("gear-session-row"))
        let wasSelected = session.isSelected
        session.tap()
        XCTAssertNotEqual(session.isSelected, wasSelected)
        shot("Affectation")
        any("gear-sessions-save").tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: any("gear-distance"))
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)

        reveal(any("gear-archive"))
        any("gear-archive").tap()
        expect(app.buttons["Réactiver"].firstMatch)
        shot("Archivée")
        back()
        // Dernière rubrique : hors de l'écran quand la liste est longue.
        expect(any("gear-row"))
        for _ in 0..<4 where !app.staticTexts["Archives"].firstMatch.exists { app.swipeUp() }
        expect(app.staticTexts["Archives"].firstMatch)

        launch("detail")
        expect(any("card-summary"))
        shot("Séance")

        // Archivée, la paire permet toujours de retrouver ses séances.
        launch("activities")
        open("activity-filter")
        let chip = any("filter-shoes-Nike " + name)
        reveal(chip)
        chip.tap()
        XCTAssertTrue(chip.isSelected)
        shot("Filtre chaussures")
        any("filter-apply").tap()
        let count = expect(any("activity-filter-count"))
        XCTAssertGreaterThan(Int(count.label.prefix { $0.isNumber }) ?? 0, 0, count.label)
    }

    /// Depuis une séance : l'usure de la paire, puis sa fiche.
    func testSessionWear() {
        let name = "Usure\(Int.random(in: 1_000...9_999))"
        launch("settings", page: "gear")
        open("gear-add-shoes")
        fill("gear-model", name)
        fill("gear-initial", "400")
        fill("gear-limit", "800")
        any("gear-keyboard-done").tap()
        any("gear-save").tap()
        expect(app.staticTexts[name].firstMatch)

        launch("detail")
        expect(any("card-summary"))
        let choice = any("session-gear-shoes")
        reveal(choice)
        choice.tap()
        expect(app.buttons[name].firstMatch).tap()
        let wear = expect(any("session-gear-wear-shoes"))
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '/ 800'"), object: wear)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 10), .completed, wear.label)
        XCTAssertTrue(wear.label.contains("%"), wear.label)
        shot("Usure sur la séance")
        wear.tap()
        XCTAssertTrue(expect(any("gear-distance")).label.contains("/ 800"))
        XCTAssertTrue(expect(any("gear-wear")).label.contains("reste"))
        shot("Fiche usure")
        app.buttons["Fermer"].firstMatch.tap()
        expect(choice)
    }

    func testAddBike() {
        launch("settings", page: "gear")
        reveal(any("gear-add-bike"))
        open("gear-add-bike")
        fill("gear-model", "Gravel")
        turnOn("Cyclisme")
        any("gear-save").tap()
        expect(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Gravel'")).firstMatch)
    }

    /// Limite déjà dépassée : la notification part à l'enregistrement et ouvre l'équipement.
    func testLimitNotificationPhotoAndSessionChoice() {
        let name = "Limite\(Int.random(in: 1_000...9_999))"
        launch("home", extra: ["--demo-notify", "1"])
        tab("Réglages")
        reveal(any("gear-settings"))
        any("gear-settings").tap()
        open("gear-add-shoes")
        fill("gear-model", name)
        fill("gear-initial", "812")
        fill("gear-limit", "800")
        any("gear-keyboard-done").tap()
        // Dernière ligne du formulaire : elle reste en bas de l'écran.
        app.swipeUp()
        app.swipeUp()
        any("gear-photo-add").tap()
        expect(app.buttons["Collections"].firstMatch, 20, "Sélecteur de photos")
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.46)).tap()
        let done = app.buttons.matching(NSPredicate(format: "label IN {'Ajouter', 'Add', 'OK'}")).firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        expect(app.buttons["Retirer la photo"].firstMatch, 20, "Photo ajoutée au formulaire")
        shot("Photo")
        any("gear-save").tap()

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label IN {'Autoriser', 'Allow'}")).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let banner = system.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        expect(banner, 15, "Notification")
        shot("Notification")
        banner.tap()
        expect(app.buttons["Fermer"].firstMatch, 10, "Équipement ouvert depuis la notification")
        shot("Ouvert depuis la notification")
        app.buttons["Fermer"].firstMatch.tap()

        launch("detail")
        expect(any("card-summary"))
        let choice = any("session-gear-shoes")
        reveal(choice)
        choice.tap()
        expect(app.buttons[name].firstMatch).tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", name), object: choice)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed)
        shot("Choix sur la séance")
    }

    /// Une chaîne est ajoutée à un vélo, puis remise à zéro ; un accessoire libre se coche sur une séance.
    func testPartAndAccessory() {
        let bike = "Vélo\(Int.random(in: 1_000...9_999))", strap = "Ceinture\(Int.random(in: 1_000...9_999))"
        launch("settings", page: "gear")
        reveal(any("gear-add-bike"))
        open("gear-add-bike")
        fill("gear-model", bike)
        any("gear-save").tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", bike)).firstMatch
        expect(row).tap()
        open("gear-add-part")
        open("gear-suggestions")
        expect(app.buttons["Chaîne"].firstMatch).tap()
        XCTAssertEqual(any("gear-limit").value as? String, "4000")
        shot("Formulaire pièce")
        any("gear-save").tap()
        expect(any("gear-part"))
        shot("Vélo et pièce")
        any("gear-part").tap()
        open("gear-reset")
        shot("Confirmation")
        expect(any("gear-reset-confirm")).tap()
        expect(app.staticTexts["Remises à zéro"].firstMatch)
        shot("Pièce remise à zéro")

        launch("settings", page: "gear")
        reveal(any("gear-add-accessory"))
        any("gear-add-accessory").tap()
        fill("gear-label", strap)
        fill("gear-limit", "12")
        any("gear-keyboard-done").tap()
        any("gear-limit-unit").tap()
        expect(app.buttons["mois"].firstMatch).tap()
        shot("Accessoire en mois")
        any("gear-save").tap()
        expect(app.staticTexts[strap].firstMatch)
        shot("Liste complète")

        launch("detail")
        expect(any("card-summary"))
        let choice = any("session-gear-accessory")
        reveal(choice)
        choice.tap()
        expect(app.buttons[strap].firstMatch).tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", strap), object: choice)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed)
        shot("Accessoire sur séance")
    }
}
