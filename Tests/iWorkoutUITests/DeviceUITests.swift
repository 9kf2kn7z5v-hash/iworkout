import XCTest

/// Séances réelles : lecture seule. Sans historique sur l'appareil, le test est signalé comme ignoré.
final class DeviceUITests: ScreenCase {
    func testRealSessionsOpen() throws {
        app.launchArguments = []
        app.launch()
        tab("Activités")
        let cards = app.buttons.matching(identifier: "activity-card")
        guard cards.firstMatch.waitForExistence(timeout: 12) else { throw XCTSkip("Aucune séance réelle sur cet appareil") }
        for index in 0..<min(20, cards.count) {
            let card = cards.element(boundBy: index)
            reveal(card)
            card.tap()
            expect(any("card-summary"), 30, "Séance réelle \(index + 1)")
            back()
            expect(card)
        }
    }
}
