import XCTest

/// Fiche d'une séance.
final class DetailUITests: ScreenCase {
    /// Chaque rubrique s'ouvre, affiche son titre et permet de revenir. La séance de démonstration
    /// n'a ni puissance, ni dynamique de course, ni météo : ces rubriques ne doivent pas y apparaître.
    func testEveryMetricPage() {
        launch("detail")
        expect(any("card-summary"))
        let pages = [("overview-pace", "Allure"), ("overview-card-splits", "Splits et temps de passage"),
                     ("overview-heart", "Fréquence cardiaque"), ("overview-card-zones", "Zones cardiaques"),
                     ("overview-elevation", "Dénivelé"),
                     ("overview-energy", "Énergie"), ("overview-load", "Charge d’entraînement"), ("overview-card-qualite", "Qualité des données")]
        for (identifier, title) in pages {
            let card = any(identifier)
            reveal(card)
            card.tap()
            expect(app.navigationBars[title], 10, title)
            shot(title)
            back()
            expect(any(identifier), 10)
        }
        for identifier in ["overview-power", "overview-dynamics", "overview-card-meteo"] { XCTAssertFalse(any(identifier).exists, identifier) }
    }

    func testMetricSelection() {
        launch("detail")
        let pace = any("overview-pace")
        reveal(pace)
        pace.tap()
        let plot = expect(any("detail-metric-chart"))
        plot.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        // Un toucher montre la valeur, puis elle s'efface d'elle-même.
        expect(any("metric-selection-value"), 5)
        XCTAssertTrue(any("metric-selection-value").waitForNonExistence(timeout: 6))
    }

    /// Glisser lentement lit une valeur ; balayer vite change de courbe.
    func testPreviewChartGestures() {
        launch("detail")
        let heart = app.buttons["preview-page-heart"], relief = app.buttons["preview-page-elevation"]
        expect(heart)
        reveal(heart)
        heart.tap()
        let chart = expect(any("preview-chart-heart"))
        reveal(chart)
        chart.coordinate(withNormalizedOffset: .init(dx: 0.75, dy: 0.5))
            .press(forDuration: 0.35, thenDragTo: chart.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)))
        // La courbe n'a pas changé de page, et la valeur s'efface dès que le doigt se lève.
        XCTAssertTrue(any("preview-selection-heart").waitForNonExistence(timeout: 3))
        XCTAssertEqual(heart.value as? String, "Sélectionné")
        relief.tap()
        XCTAssertEqual(relief.value as? String, "Sélectionné")
        let reliefChart = expect(any("preview-chart-elevation"))
        reliefChart.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: reliefChart.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.5)))
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "Sélectionné"), object: relief)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed)
    }

    func testFullscreenMap() {
        launch("detail")
        let mini = any("route-mini")
        expect(mini)
        reveal(mini)
        mini.tap()
        expect(any("route-fullscreen"), 15, "Carte plein écran")
        for mode in ["pace", "heartRate", "none"] {
            let button = app.buttons["route-mode-" + mode]
            expect(button, 8, mode).tap()
            XCTAssertTrue(button.isSelected, mode)
            shot("Carte \(mode)")
        }
        app.buttons["route-recenter"].tap()
        app.buttons["route-close"].tap()
        expect(any("card-summary"), 10)
    }

    /// Une donnée se décoche d'un appui et se recoche de même ; le choix est gardé.
    func testStoryElements() {
        launch("detail")
        option("Story Instagram")
        expect(app.buttons["story-share"])
        let time = expect(app.buttons["story-element-time"])
        if !time.isSelected { time.tap() }
        XCTAssertTrue(time.isSelected)
        time.tap()
        XCTAssertFalse(time.isSelected)
        shot("Story sans le temps")
        time.tap()
        XCTAssertTrue(time.isSelected)
    }

    func testStoryTemplates() {
        launch("detail")
        option("Story Instagram")
        let share = expect(app.buttons["story-share"])
        for index in 0..<11 {
            let template = app.buttons["story-template-\(index)"]
            expect(template, 5, "Modèle \(index)")
            func visible() -> Bool { app.frame.insetBy(dx: 24, dy: 0).contains(CGPoint(x: template.frame.midX, y: template.frame.midY)) }
            for _ in 0..<8 where !visible() {
                let y = template.frame.midY / app.frame.height
                app.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: y))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.35, dy: y)))
            }
            XCTAssertTrue(visible(), "Modèle \(index) hors d'atteinte")
            template.tap()
            XCTAssertTrue(share.waitForExistence(timeout: 10))
            if index == 3 || index == 8 || index == 10 { shot("Story \(index)") }
        }
    }
}
