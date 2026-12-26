import XCTest

/// Recherche dans les activités, et ce que la carte et la fiche montrent.
final class FilterUITests: ScreenCase {
    /// Nombre d'activités annoncé au-dessus de la liste.
    private var found: Int { Int(any("activity-filter-count").label.prefix { $0.isNumber }) ?? -1 }

    func testFilterFindsThenClears() {
        launch("activities")
        expect(app.buttons["activity-card"].firstMatch)
        open("activity-filter")
        let apply = expect(any("filter-apply"))
        let everything = apply.label
        shot("Filtre")

        // Distance d'au moins 8 km.
        open("filter-distance-min")
        expect(app.buttons["8 km"].firstMatch).tap()
        XCTAssertNotEqual(apply.label, everything)
        apply.tap()
        expect(any("activity-filter-count"))
        XCTAssertGreaterThan(found, 0)
        let long = found
        shot("Résultats")

        // Aucun favori parmi elles : la liste vide l'explique.
        open("activity-filter")
        reveal(any("filter-favorites"))
        any("filter-favorites").switches.firstMatch.tap()
        XCTAssertEqual(any("filter-apply").label, "Aucune activité")
        any("filter-apply").tap()
        expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Aucune activité ne remplit'")).firstMatch)
        XCTAssertLessThan(found, long)
        app.buttons["Effacer"].firstMatch.tap()
        expect(app.buttons["activity-card"].firstMatch)
        XCTAssertFalse(any("activity-filter-count").exists)
    }

    func testSkyFilterAndReset() {
        launch("activities")
        open("activity-filter")
        reveal(any("filter-sky-Nuages"))
        any("filter-sky-Nuages").tap()
        shot("Filtre météo")
        XCTAssertTrue(any("filter-clear").isEnabled)
        any("filter-clear").tap()
        XCTAssertFalse(any("filter-clear").isEnabled)
    }

    func testSourceAndVariabilityInDetail() {
        launch("activities")
        let card = expect(app.buttons["activity-card"].firstMatch)
        XCTAssertFalse(card.label.contains("iWorkout"), card.label)
        card.tap()
        expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'VFC 48 ms'")).firstMatch)
        shot("Badges")
        // Tout en bas d'une longue fiche.
        let source = app.staticTexts["Apple Watch Series 7 cellulaire"].firstMatch
        for _ in 0..<14 where !(source.exists && source.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(source.isHittable)
        expect(app.staticTexts["iWorkout"].firstMatch, 5)
        // Version de l'iPhone au jour de la séance.
        expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'iOS '")).firstMatch, 5)
        shot("Source")
    }

    func testSleepCardThenBothNights() {
        launch("detail")
        let card = any("overview-card-sommeil")
        for _ in 0..<14 where !(card.exists && card.isHittable) { app.swipeUp(velocity: .fast) }
        reveal(card)
        XCTAssertFalse(app.staticTexts["Nuit suivante"].exists)
        XCTAssertFalse(app.staticTexts["Température du poignet"].exists)
        shot("Carte sommeil haut")
        scroll(300)
        shot("Carte sommeil")
        reveal(card)
        card.tap()
        let next = expect(app.buttons["Nuit suivante"].firstMatch)
        shot("Détail nuit précédente")
        next.tap()
        XCTAssertTrue(next.isSelected)
        shot("Détail nuit suivante")
    }
}
