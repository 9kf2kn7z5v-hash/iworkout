import XCTest

/// Toute carte qui résume une page l'ouvre, où qu'on la touche, sans prendre le toucher de ses autres commandes.
final class CardsUITests: ScreenCase {
    /// Amène le titre dans le tiers haut de l'écran, sous la barre : ce qui le suit est alors visible.
    /// La position est relue après chaque geste, car les cartes du dessus grandissent pendant la lecture.
    private func place(_ card: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let title = any(card)
        reveal(title, file: file, line: line)
        for _ in 0..<8 {
            let middle = title.frame.midY / app.frame.height
            if middle > 0.18, middle < 0.62 { break }
            scroll(middle < 0.4 ? -120 : 120)
        }
        return title
    }

    /// Touche la carte sous son titre et vérifie que sa page s'ouvre.
    private func opensBelowTitle(_ card: String, _ page: String, right: CGFloat = 120, by points: CGFloat = 60, file: StaticString = #filePath, line: UInt = #line) {
        let title = place(card, file: file, line: line)
        title.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0.5)).withOffset(.init(dx: right, dy: points)).tap()
        expect(app.navigationBars[page], 8, "\(card) → \(page)", file: file, line: line)
        back()
        expect(title, 10, card, file: file, line: line)
    }

    func testHomeCards() {
        let layout = #""{\"order\":[\"readiness\",\"fitness\",\"load\",\"observations\",\"level\",\"tools\",\"recent\"],\"hidden\":[\"conditions\",\"sleep\",\"progress\",\"favorites\"],\"version\":3}""#
        launch("home", extra: ["-homeLayout", layout])
        expect(any("energy-gauge"), 30)
        opensBelowTitle("readiness-card", "Énergie du jour")
        opensBelowTitle("fitness-card", "Niveau et seuils")
        // Le graphique aussi : un toucher bref ouvre la page.
        reveal(any("home-load-chart"))
        any("home-load-chart").tap()
        expect(app.navigationBars["Charge d’entraînement"], 8)
        back()
        // À droite du point info de la première ligne.
        opensBelowTitle("home-level", "Niveau et seuils", right: 210, by: 45)
        // Un raccourci ouvre sa propre page, pas celle de la carte.
        reveal(any("shortcut-journal"))
        any("shortcut-journal").tap()
        expect(app.navigationBars.firstMatch, 8)
        XCTAssertFalse(app.navigationBars["Outils"].waitForExistence(timeout: 2))
        back()
        // Un point info aussi.
        reveal(any("fitness-card"))
        app.buttons["guide-fitness"].firstMatch.tap()
        expect(app.buttons["OK"], 8)
        XCTAssertFalse(app.navigationBars["Niveau et seuils"].exists)
    }

    func testStatsCards() {
        app.launchArguments = ["--demo-screen", "stats", "--demo-sessions", "history"]
        app.launch()
        expect(any("stats-distance"), 40)
        reveal(any("stats-distance"))
        any("stats-distance").tap()
        expect(app.navigationBars["Volume par sport"], 8)
        back()
        // Le sélecteur de mesure change la mesure sans ouvrir la page.
        reveal(any("volume-measure"))
        app.segmentedControls.buttons["Durée"].tap()
        expect(any("stats-duration"), 5)
        XCTAssertFalse(app.navigationBars["Volume par sport"].exists)
        for _ in 0..<12 where !any("theme-Course").isHittable { scroll(-420) }
        open("theme-Course")
        opensBelowTitle("efficiency-card", "Endurance et efficacité")
        opensBelowTitle("technique-card", "Technique de course")
        opensBelowTitle("media-card", "Musique et allure")
        opensBelowTitle("terrain-card", "Terrain et météo", by: 45)
        opensBelowTitle("routes-card", "Parcours habituels")
    }

    func testSessionCards() {
        launch("detail")
        expect(any("card-summary"))
        for card in ["overview-card-splits", "overview-card-zones", "overview-card-qualite"] {
            let title = place(card)
            title.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0.5)).withOffset(.init(dx: 120, dy: 80)).tap()
            XCTAssertTrue(any("card-summary").waitForNonExistence(timeout: 8) || !title.isHittable, card)
            shot(card)
            back()
            expect(title, 10, card)
        }
        // Un toucher bref sur une courbe ouvre sa page.
        let heart = app.buttons["preview-page-heart"]
        for _ in 0..<20 where !heart.exists || heart.frame.midY < app.frame.height * 0.4 { scroll(-420) }
        heart.tap()
        any("preview-chart-heart").tap()
        expect(any("detail-metric-chart"), 8)
    }
}
