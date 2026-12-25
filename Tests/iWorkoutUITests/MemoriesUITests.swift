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
        expect(any("palette-orchidee")).tap()
        expect(app.staticTexts["Orchidée"], 5)
        app.buttons["Liquide"].firstMatch.tap()
        shot("Liquide Orchidée")
        app.buttons["Sombre"].firstMatch.tap()
        shot("Liquide Orchidée sombre")
        XCTAssertTrue(any("palette-orchidee").isSelected)
        tab("Accueil")
        shot("Accueil liquide")
        // Les réglages survivent au lancement suivant.
        launch("settings")
        XCTAssertTrue(expect(any("palette-orchidee")).isSelected)
        app.buttons["Simple"].firstMatch.tap()
        app.buttons["Système"].firstMatch.tap()
        for (palette, title) in [("menthe", "Menthe"), ("citron", "Citron vert"), ("encre", "Encre")] {
            any("palette-" + palette).tap()
            expect(app.staticTexts[title], 5)
            shot(title)
        }
        any("palette-classique").tap()
        expect(app.staticTexts["Classique"], 5)
    }

    func testMediaOfASession() {
        launch("home", page: "session-media")
        expect(any("session-media"))
        expect(app.staticTexts["Écouté pendant la séance"])
        shot("Écoutes")
    }
}
