import XCTest

/// Page d'une activité : points info et cartes choisies.
final class SessionLayoutUITests: ScreenCase {
    func testHideAndRestoreCard() {
        // Sans argument de lancement : il l'emporterait sur le choix enregistré par l'écran.
        launch("detail")
        openEditor()
        let reset = app.buttons["Rétablir la page d’origine"]
        reach_end(reset)
        if reset.isEnabled { reset.tap() }
        app.buttons["OK"].tap()
        reveal(any("overview-heart"))
        openEditor()
        let heart = app.switches["Fréquence cardiaque"]
        expect(heart).switches.firstMatch.tap()
        shot("Personnaliser")
        app.buttons["OK"].tap()
        XCTAssertTrue(any("overview-heart").waitForNonExistence(timeout: 5))
        shot("Sans la carte")
        openEditor()
        reach_end(reset)
        reset.tap()
        XCTAssertFalse(reset.isEnabled)
        app.buttons["OK"].tap()
        expect(any("overview-heart"))
    }

    /// Dernière ligne de la liste, au ras du bas de la fiche.
    private func reach_end(_ element: XCUIElement) {
        for _ in 0..<8 where !element.exists || element.frame.maxY > app.frame.height - 20 { scroll(420) }
        shot("Bas de la liste")
    }

    private func openEditor() { option("Personnaliser cette page") }

    /// Cartes masquées et réordonnées au lancement : la page suit, sans titres de rubrique.
    func testStoredLayout() {
        launch("detail", extra: ["-sessionLayout", #""{\"order\":[\"energy\",\"map\"],\"hidden\":[\"context\",\"splits\"]}""#])
        // Entre guillemets : sans eux, iOS lirait les accolades comme une liste de propriétés.
        let energy = expect(any("overview-energy"))
        XCTAssertLessThan(energy.frame.minY, app.frame.height * 1.2)
        XCTAssertFalse(any("overview-card-splits").exists)
        XCTAssertFalse(app.staticTexts["Allure et parcours"].exists)
        shot("Ordre choisi")
        reveal(any("overview-card-zones"))
        XCTAssertLessThan(any("overview-card-zones").frame.height, 30, "Le titre tient sur une ligne")
        shot("Zones")
    }

    /// Toucher la VFC montre la plage habituelle.
    func testVariabilityRange() {
        launch("detail")
        let badge = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'VFC'")).firstMatch
        expect(badge, 25).tap()
        expect(any("variability-range"))
        expect(any("variability-verdict"))
        shot("VFC")
    }

    func testInfoPointOpensGuide() {
        launch("detail")
        // La page est complète : plus rien ne bouge sous le doigt.
        expect(any("session-layout"), 25)
        let header = any("overview-elevation")
        reveal(header)
        // Premier « i » sous l'en-tête, et non la ligne entière qui porte le même nom.
        let dots = app.buttons.matching(identifier: "guide-ascent").allElementsBoundByIndex
            .filter { $0.frame.width < 60 && $0.frame.minY > header.frame.maxY - 4 }
        dots.first?.tap()
        expect(any("guide-plain"))
        expect(app.navigationBars["Dénivelé"])
        shot("Fiche")
        app.buttons["OK"].tap()
        XCTAssertTrue(any("guide-plain").waitForNonExistence(timeout: 5))
        // Toucher la carte, hors de l'en-tête et du point info, ouvre toujours sa page.
        header.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.5)).withOffset(.init(dx: 0, dy: 28)).tap()
        expect(any("detail-metric-chart"), 10)
    }
}
