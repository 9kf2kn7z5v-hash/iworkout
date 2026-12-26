import XCTest

/// Réglages › Apple Watch : écrans et données affichés pendant l'exercice.
final class WatchSettingsUITests: ScreenCase {
    func test01_menu_opens_from_settings() {
        launch("settings")
        reveal(any("watch-settings"))
        open("watch-settings")
        expect(any("watch-sport-run"))
        shot("montre-sports")
    }

    func test02_screens_and_metrics_are_edited_then_restored() {
        launch("home", page: "watch")
        open("watch-sport-run")
        expect(any("watch-screen-main"))
        // Un passage précédent peut avoir laissé un affichage personnalisé.
        restore()
        shot("montre-ecrans")
        XCTAssertEqual(any("watch-show-rings").value as? String, "Affiché")
        any("watch-show-rings").tap()
        XCTAssertEqual(any("watch-show-rings").value as? String, "Masqué")

        open("watch-screen-main")
        let first = expect(any("watch-metric-1"))
        XCTAssertTrue(first.label.contains("Distance"), first.label)
        shot("montre-donnees")
        first.tap()
        expect(app.buttons["Cadence"]).tap()
        XCTAssertTrue(expect(any("watch-metric-1")).label.contains("Cadence"))
        reveal(any("watch-compass"))
        app.buttons["Cap"].tap()
        shot("montre-boussole")
        back()

        // Les choix sont relus après un nouveau lancement.
        launch("home", page: "watch")
        open("watch-sport-run")
        XCTAssertEqual(expect(any("watch-show-rings")).value as? String, "Masqué")
        reveal(any("watch-add"))
        any("watch-add").tap()
        expect(any("watch-name"))
        expect(any("watch-metric-add"))
        shot("montre-ajout")
        back()
        restore()
        XCTAssertEqual(any("watch-show-rings").value as? String, "Affiché")
    }

    private func restore() {
        let button = any("watch-reset")
        reveal(button)
        guard button.isEnabled else { return }
        button.tap()
        expect(app.buttons["Rétablir"]).tap()
        reveal(any("watch-show-rings"))
    }
}
