import XCTest

/// Vidéo du parcours : chaque style se crée et peut être partagé.
final class VideoUITests: ScreenCase {
    private func create(_ slug: String) {
        launch("home", page: "video")
        let choice = expect(app.buttons["video-style-" + slug])
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        shot("Vidéo \(slug), création")
        let share = expect(app.buttons["video-share"]), ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: share)
        wait(for: [ready], timeout: 150)
        shot("Vidéo \(slug)")
        XCTAssertFalse(app.buttons["Réessayer"].exists)
    }

    func testCityVideo() { create("ville") }
    func testPlanetVideo() { create("planete") }
    func testNightVideo() { create("nuit") }
    func testPlansVideo() { create("plans") }
}
