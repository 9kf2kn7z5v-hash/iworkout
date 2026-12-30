import XCTest

/// Commentaire, photos, image de la séance, thèmes et écoutes.
final class MemoriesUITests: ScreenCase {
    func testCommentStaysAfterRelaunch() {
        launch("detail")
        reveal(any("session-comment-edit"))
        any("session-comment-edit").tap()
        let field = expect(any("session-comment-field"))
        let text = "Essai \(Int.random(in: 1_000...9_999))"
        field.tap()
        field.typeText(text + " ")
        shot("Commentaire")
        any("session-comment-save").tap()
        let comment = any("session-comment")
        expect(comment)
        XCTAssertTrue(comment.label.contains(text))
        launch("detail")
        reveal(any("session-comment-edit"))
        XCTAssertTrue(expect(any("session-comment")).label.contains(text))
    }

    func testAddAndRemovePhoto() {
        launch("detail")
        reveal(any("session-photo-add"))
        let before = app.buttons.matching(identifier: "session-photo").count
        any("session-photo-add").tap()
        // Le sélecteur appartient au système : on vise la deuxième photo de sa grille.
        expect(app.buttons["Collections"].firstMatch, 20, "Sélecteur de photos")
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.46)).tap()
        let done = app.buttons.matching(NSPredicate(format: "label IN {'Ajouter', 'Add', 'Terminé', 'Done', 'OK'}")).firstMatch
        expect(done).tap()
        let photos = app.buttons.matching(identifier: "session-photo")
        let added = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { photos.count > before } }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [added], timeout: 20), .completed)
        shot("Photo ajoutée")
        photos.firstMatch.tap()
        expect(any("session-photo-delete")).tap()
        expect(app.buttons["Retirer"].firstMatch).tap()
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { photos.count == before } }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 15), .completed)
    }

    func testPictureOfTheWholeSession() {
        launch("detail")
        expect(any("card-summary"))
        option("Photo")
        expect(any("session-picture"), 40, "Image de la séance")
        XCTAssertTrue(any("picture-share").isEnabled)
        XCTAssertTrue(any("picture-save").isEnabled)
        shot("Image de la séance")
    }

    func testThemesChangeInPlace() {
        launch("settings")
        reveal(any("appearance-settings"))
        open("appearance-settings")
        reveal(any("palette-orchidee"))
        any("palette-orchidee").tap()
        expect(app.staticTexts["Orchidée"], 5)
        reveal(app.buttons["Liquide"].firstMatch)
        app.buttons["Liquide"].firstMatch.tap()
        shot("Liquide Orchidée")
        reveal(app.buttons["Sombre"].firstMatch)
        app.buttons["Sombre"].firstMatch.tap()
        shot("Liquide Orchidée sombre")
        XCTAssertTrue(any("palette-orchidee").isSelected)
        tab("Accueil")
        shot("Accueil liquide")
        // Les réglages survivent au lancement suivant.
        launch("settings")
        reveal(any("appearance-settings"))
        open("appearance-settings")
        reveal(any("palette-orchidee"))
        XCTAssertTrue(any("palette-orchidee").isSelected)
        reveal(app.buttons["Simple"].firstMatch)
        app.buttons["Simple"].firstMatch.tap()
        reveal(app.buttons["Système"].firstMatch)
        app.buttons["Système"].firstMatch.tap()
        for (palette, title) in [("menthe", "Menthe"), ("citron", "Citron vert"), ("encre", "Encre")] {
            reveal(any("palette-" + palette))
            any("palette-" + palette).tap()
            expect(app.staticTexts[title], 5)
            XCTAssertTrue(any("palette-" + palette).isHittable, "Changer de thème a fait défiler la page")
            shot(title)
        }
        reveal(any("palette-classique"))
        any("palette-classique").tap()
        expect(app.staticTexts["Classique"], 5)
    }

    /// Un titre de « Musique et allure » mène à sa séance, où la même écoute est affichée.
    func testMediaLeadsToItsSession() {
        launch("home", page: "media")
        shot("Musique et allure")
        expect(any("media-title")).tap()
        // Entendu dans plusieurs séances, le titre en propose d'abord la liste.
        expect(any("media-session-row")).tap()
        reveal(any("session-media"))
        expect(any("session-media"))
        shot("Séance du titre")
    }

    func testMediaOfASession() {
        launch("home", page: "session-media")
        expect(any("session-media"))
        expect(app.staticTexts["Écouté pendant la séance"])
        // Les titres sont rangés sous leur app ; un son sans titre coupé cinq secondes ne fait qu'une ligne.
        expect(app.staticTexts["Apple Music"])
        reveal(app.staticTexts["Écouté pendant la séance"])
        shot("Écoutes")
        reveal(app.staticTexts["iOS ne communique ni l’app ni le titre des sons non identifiés."])
        let unnamed = any("session-media").staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "App non identifiée"))
        XCTAssertEqual(Set(unnamed.allElementsBoundByIndex.map { Int($0.frame.minY / 30) }).count, 1, "Un son coupé quelques secondes ne fait qu'une ligne")
    }
}
