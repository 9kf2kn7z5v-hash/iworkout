import XCTest

/// Carte Sommeil, sa page et le lien du widget.
final class SleepUITests: ScreenCase {
    private let link = URL(string: "iworkout-action://sleep")!

    func testCardOpensDetail() {
        launch("home")
        reveal(any("sleep-card"))
        shot("Carte sommeil")
        // Toute la carte ouvre la page : le toucher vise le bas, loin du titre.
        any("sleep-card").coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.85)).tap()
        let title = expect(any("sleep-night-title"))
        XCTAssertEqual(title.label, "Cette nuit")
        for name in ["Horaires", "Phases", "Réveils", "Fréquence cardiaque", "Respiration", "Troubles respiratoires", "Variabilité cardiaque", "Oxygène dans le sang", "Température du poignet", "Besoin et dette", "Tes dernières nuits"] {
            reveal(app.staticTexts[name].firstMatch)
            shot("Sommeil \(name)")
        }
        // Une heure ronde ou courte garde ses deux chiffres de minutes.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "\\d{2}:\\d")).firstMatch.exists)
        reveal(any("sleep-trend-kind"))
        any("sleep-trend-kind").tap()
        expect(app.buttons["Horaires"]).tap()
        app.swipeUp()
        shot("Sommeil graphique des horaires")
    }

    func testOtherNight() {
        launch("home", page: "sleep")
        let title = expect(any("sleep-night-title"))
        XCTAssertFalse(app.buttons["Nuit suivante"].isEnabled)
        app.buttons["Nuit précédente"].tap()
        XCTAssertTrue(title.label.hasPrefix("Nuit du"))
        expect(app.staticTexts["Horaires"])
        app.buttons["Nuit suivante"].tap()
        XCTAssertEqual(title.label, "Cette nuit")
    }

    /// Avant-veille simulée : levé 65 minutes, puis rendormi. Une seule nuit, le lever à part.
    func testResumedNight() {
        launch("home", page: "sleep")
        expect(any("sleep-night-title"))
        app.buttons["Nuit précédente"].tap()
        app.buttons["Nuit précédente"].tap()
        sleep(2)
        shot("Nuit en deux phases")
        let up = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Levé, ")).firstMatch
        expect(up)
        reveal(up)
        shot("Nuit en deux phases, horaires")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Autre sommeil")).firstMatch.exists)
    }

    /// Santé mesure parfois un sommeil sans en donner les phases : il doit apparaître dans le graphe.
    func testUnstagedSleep() {
        launch("home", page: "sleep")
        expect(any("sleep-night-title"))
        for _ in 0..<3 { app.buttons["Nuit précédente"].tap() }
        let note = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Sans phase :")).firstMatch
        expect(note)
        shot("Nuit avec sommeil sans phase")
        reveal(note)
        expect(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sans phase, ")).firstMatch)
        shot("Nuit avec sommeil sans phase, tuiles")
    }

    /// Depuis une page ouverte sur l'accueil, puis depuis un autre onglet.
    func testWidgetLinkShowsCard() {
        launch("home")
        reveal(any("sleep-card"))
        // Sur la barre des phases.
        any("sleep-card").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        expect(any("sleep-night-title"))
        app.open(link)
        expectCard("Lien depuis une page")
        tab("Réglages")
        app.open(link)
        expectCard("Lien depuis un onglet")
    }

    func testWidgetLinkOpensPageWhenCardIsHidden() {
        // Entre guillemets : sans eux, iOS lirait les accolades comme une liste de propriétés.
        let layout = #""{\"order\":[\"conditions\",\"sleep\"],\"hidden\":[\"sleep\"],\"version\":2}""#
        launch("home", extra: ["-homeLayout", layout])
        expect(any("workout-tools"))
        XCTAssertFalse(any("sleep-card").exists)
        app.open(link)
        expect(any("sleep-night-title"))
    }

    private func expectCard(_ name: String) {
        let card = expect(any("sleep-card"))
        XCTAssertTrue(app.navigationBars["Accueil"].waitForExistence(timeout: 5))
        sleep(4)
        shot(name)
        XCTAssertTrue(card.isHittable && card.frame.midY < app.frame.height * 0.35, "\(card.frame)")
    }
}
