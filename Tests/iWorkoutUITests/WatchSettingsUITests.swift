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

    /// Les aperçus montrent la zone en cours avec le temps de chacune, puis les courbes, comme la montre.
    func test03_drawn_previews() {
        launch("home", page: "watch")
        open("watch-sport-run")
        open("watch-screen-zones")
        let value = expect(any("watch-preview")).value as? String ?? ""
        XCTAssertTrue(value.hasPrefix("Zone ") && value.contains("Temps par zone"), value)
        shot("montre-zones")
        for screen in ["elevation", "power"] {
            back()
            reveal(any("watch-screen-" + screen))
            open("watch-screen-" + screen)
            XCTAssertTrue((expect(any("watch-preview")).value as? String ?? "").hasPrefix("Graphique"), screen)
            shot("montre-" + screen)
        }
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
