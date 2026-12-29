import XCTest

/// Onglets et réglages.
final class ScreensUITests: ScreenCase {
    func testTabsOpen() {
        launch("home")
        expect(any("conditions-card"))
        expect(any("readiness-card"))
        XCTAssertFalse(any("workout-tools").exists, "Mes outils est masqué à l'origine")
        shot("Accueil")
        for (name, title) in [("Activités", "Activités"), ("Statistiques", "Statistiques"), ("Réglages", "Réglages")] {
            let button = app.tabBars.buttons[name]
            guard button.exists else { XCTFail("Onglet absent : \(name)"); continue }
            button.tap()
            expect(app.navigationBars[title], 10, title)
            shot(name)
        }
    }

    func testActivityCards() {
        launch("activities")
        let cards = app.buttons.matching(identifier: "activity-card")
        expect(cards.element(boundBy: 2))
        // Séance incomplète, puis activité importée de Santé : la fiche doit s'ouvrir dans les deux cas.
        for index in 1...2 {
            reveal(cards.element(boundBy: index))
            cards.element(boundBy: index).tap()
            expect(any("card-summary"), 15, "Fiche \(index)")
            shot("Fiche \(index)")
            if index == 1 {
                open("overview-weather")
                expect(app.navigationBars["Météo"])
                shot("Météo")
                back()
            }
            back()
            expect(cards.element(boundBy: index))
        }
    }

    /// Ouvre dix fois la même fiche : un débordement de pile faisait planter l'app ici.
    func testDetailOpensRepeatedly() {
        launch("activities")
        let card = app.buttons.matching(identifier: "activity-card").firstMatch
        for turn in 1...10 {
            expect(card).tap()
            expect(any("card-summary"), 15, "Ouverture \(turn)")
            back()
        }
    }

    /// La barre du bas reste là pendant la fiche, se replie au défilement et revient entière à la sortie.
    func testTabBarStaysBehindDetail() {
        launch("activities")
        expect(app.buttons.matching(identifier: "activity-card").firstMatch).tap()
        expect(any("card-summary"), 15)
        XCTAssertTrue(app.tabBars.firstMatch.exists)
        shot("Barre fiche")
        app.swipeUp(); app.swipeUp()
        sleep(1)
        shot("Barre repliée")
        back()
        let button = app.tabBars.buttons["Statistiques"]
        XCTAssertTrue(button.waitForExistence(timeout: 4) && button.isHittable)
        shot("Barre sortie")
        button.tap()
        XCTAssertTrue(app.navigationBars["Statistiques"].waitForExistence(timeout: 8))
    }

    /// Annuler ne supprime rien ; confirmer retire la séance de la liste.
    func testDeleteSession() {
        launch("activities")
        let cards = app.buttons.matching(identifier: "activity-card")
        expect(cards.firstMatch)
        let label = cards.firstMatch.label
        for confirms in [false, true] {
            cards.firstMatch.tap()
            expect(any("card-summary"), 15)
            any("session-options").tap()
            expect(app.buttons["Supprimer la séance"]).tap()
            let alert = app.alerts["Supprimer cette séance ?"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            if confirms { shot("Suppression") }
            alert.buttons[confirms ? "Supprimer" : "Annuler"].tap()
            if !confirms { back() }
            expect(cards.firstMatch, 10)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier == 'activity-card' AND label == %@", label)).firstMatch.waitForExistence(timeout: 2), !confirms)
        }
    }

    func testLiveBanner() {
        launch("live")
        open("live-banner")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(any("live-status").waitForExistence(timeout: 8))
        for removed in ["Vitesse", "Vitesse moy.", "Pas"] { XCTAssertFalse(app.staticTexts[removed].exists, removed) }
        shot("Séance en direct")
        // Un contact involontaire ne termine pas la séance de la montre.
        open("live-stop")
        expect(app.buttons["Terminer et enregistrer"], 5)
        shot("Confirmation d'arrêt")
    }

    /// Sans connexion directe à Strava, le fichier et la page d'import sont proposés.
    func testStravaFile() {
        launch("home", page: "strava")
        expect(any("strava-gpx"), 25)
        expect(any("Ouvrir l’import Strava"))
        any("strava-gpx").tap()
        expect(app.navigationBars["UIActivityContentView"].exists ? app.navigationBars["UIActivityContentView"] : any("ActivityListView"), 15)
        shot("Partage du fichier GPX")
    }

    /// Les unités changent partout, puis reviennent au métrique.
    func testImperialUnits() {
        launch("settings")
        let imperial = app.segmentedControls.buttons["Impérial"]
        reveal(imperial)
        imperial.tap()
        tab("Activités")
        let card = app.buttons.matching(identifier: "activity-card").firstMatch
        expect(card)
        shot("Activités en miles")
        XCTAssertTrue(card.label.contains("mi"), card.label)
        XCTAssertFalse(card.label.contains("/km"), card.label)
        tab("Réglages")
        app.segmentedControls.buttons["Métrique"].tap()
    }

    /// Les zones et la FC maximale ont leur page ; chaque appui change la valeur d'un battement.
    func testHeartProfile() {
        launch("settings")
        reveal(any("heart-settings"))
        open("heart-settings")
        let row = expect(any("max-heart"))
        let before = row.value as? String ?? ""
        row.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, before)
        shot("Zones et profil cardiaque")
        row.coordinate(withNormalizedOffset: .init(dx: 0.78, dy: 0.5)).tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", before), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed, before)
    }

    /// La fusion se trouve dans le menu, et pas seulement par un appui long.
    func testActivityMenu() {
        launch("activities")
        expect(app.buttons.matching(identifier: "activity-card").firstMatch)
        open("activity-options")
        expect(app.buttons["Synchroniser avec Santé et la montre"], 5)
        app.buttons["Fusionner des activités"].tap()
        XCTAssertFalse(expect(any("selection-merge")).isEnabled)
        open("selection-cancel")
        XCTAssertTrue(any("selection-merge").waitForNonExistence(timeout: 5))
        open("activity-options")
        expect(app.buttons["Comparer des séances"], 5).tap()
        XCTAssertTrue(app.navigationBars["Activités"].waitForNonExistence(timeout: 5))
    }

    /// Les raccourcis de l'accueil ouvrent chacun leur page.
    func testToolShortcuts() {
        // Carte masquée à l'origine. Entre guillemets : sans eux, iOS lirait les accolades comme une liste de propriétés.
        launch("home", extra: ["-homeLayout", #""{\"order\":[\"conditions\",\"tools\"],\"hidden\":[],\"version\":3}""#])
        for name in ["planner", "routes", "journal"] {
            let shortcut = any("shortcut-" + name)
            reveal(shortcut)
            shortcut.tap()
            XCTAssertTrue(app.navigationBars["Accueil"].waitForNonExistence(timeout: 8), name)
            back()
            expect(app.navigationBars["Accueil"], 8)
        }
    }

    /// L'archive est créée, puis proposée dans la feuille de partage.
    func testDataExport() {
        launch("settings")
        let export = any("export-data")
        reveal(export)
        shot("Réglages, mes données")
        export.tap()
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'iWorkout-20'")).firstMatch
        expect(file, 30, "Archive absente de la feuille de partage")
        shot("Partage de l’archive")
        XCTAssertFalse(app.alerts["Export impossible"].exists)
    }

    func testLargeText() {
        launch("home", extra: ["--demo-large-text"])
        expect(any("conditions-card"))
        shot("Accueil, grands caractères")
        tab("Activités")
        expect(app.buttons.matching(identifier: "activity-card").firstMatch)
        shot("Activités, grands caractères")
    }

    func testRecordsAndBars() {
        launch("stats")
        for key in ["stats-distance", "pace-trend-chart"] { expect(any(key)) }
        open("theme-Records")
        for name in ["Semi-marathon", "15 km"] { reveal(any("record.\(name)")) }
        shot("Records")
    }

    func testStatisticsPeriods() {
        launch("stats")
        for (name, title) in [("7 jours", "7 derniers jours"), ("Semaine", "Cette semaine, depuis lundi"), ("Mois", "Ce mois-ci"), ("Année", "Depuis le 1er janvier"), ("12 mois", "12 derniers mois")] {
            expect(app.segmentedControls.buttons[name], 10, name).tap()
            expect(app.staticTexts[title].firstMatch, 5, title)
            shot("Statistiques \(name)")
        }
    }

    /// Un seul onglet : chaque carte des anciennes pages Statistiques et Tendances se trouve dans un thème.
    func testStatisticsThemes() {
        // L'historique complet contient aussi des séances de musculation.
        app.launchArguments = ["--demo-screen", "stats", "--demo-sessions", "history"]
        app.launch()
        expect(any("theme-Bilan"), 40)
        for (theme, cards) in [("Bilan", ["volume-card", "sport-volumes", "pace-trend-chart", "heart-trend-chart"]),
                               ("Forme", ["fitness-card", "observations-card", "load-card", "strength-card"]),
                               ("Course", ["efficiency-card", "technique-card", "terrain-card", "routes-card", "heatmap"]),
                               ("Records", ["records.header", "record.5 km"])] {
            for _ in 0..<12 where !any("theme-" + theme).isHittable { scroll(-420) }
            open("theme-" + theme)
            XCTAssertTrue(any("theme-" + theme).isSelected, theme)
            shot("Thème \(theme)")
            for card in cards { reveal(any(card)) }
        }
    }

    /// Distance et durée partagent la même carte.
    func testVolumeMeasure() {
        launch("stats")
        expect(any("stats-distance"))
        reveal(any("volume-measure"))
        app.segmentedControls.buttons["Durée"].tap()
        expect(any("stats-duration"), 5)
        XCTAssertFalse(any("stats-distance").exists)
        open("volume-card")
        expect(app.navigationBars["Volume par sport"], 8)
    }

    /// Un geste vertical commencé sur un graphique fait défiler la page.
    func testVerticalDragOnCharts() {
        for (screen, chart) in [("stats", "pace-trend-chart"), ("home", "home-progress-chart"), ("detail", "preview-chart-heart")] {
            launch(screen)
            let plot = any(chart)
            expect(plot)
            reveal(plot)
            let before = plot.frame.midY
            let origin = plot.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            origin.press(forDuration: 0.02, thenDragTo: origin.withOffset(.init(dx: 4, dy: -155)), withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertLessThan(plot.frame.midY, before - 60, "Le geste vertical doit déplacer la page : \(chart)")
        }
    }
}
