import XCTest

/// Base commune des tests d'écran. Chaque lancement sème un jeu de séances de démonstration,
/// absent des lancements normaux. Les classes filles se partagent les écrans : Xcode peut
/// donc les lancer en parallèle.
@MainActor
class ScreenCase: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func launch(_ screen: String, page: String? = nil, extra: [String] = []) {
        app.launchArguments = ["--demo-screen", screen, "--demo-sessions", "seed"] + (page.map { ["--demo-page", $0] } ?? []) + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }

    /// Capture gardée dans le rapport de test.
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func any(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @discardableResult
    func expect(_ element: XCUIElement, _ timeout: TimeInterval = 15, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), message.isEmpty ? "\(element)" : message, file: file, line: line)
        return element
    }

    /// Défilement sans élan : le geste suivant n'est jamais absorbé par la fin du mouvement.
    func scroll(_ points: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: .init(dx: 0.03, dy: points > 0 ? 0.75 : 0.3))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(.init(dx: 0, dy: -points)), withVelocity: .fast, thenHoldForDuration: 0.1)
    }

    /// Place le centre de l'élément dans la partie dégagée de l'écran.
    func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        var last: CGFloat?
        for _ in 0..<30 {
            if element.exists {
                let middle = element.frame.midY / app.frame.height
                if middle > 0.17, middle < 0.8 { return }
                // Fin de page : l'élément ne monte plus, mais il est entier au-dessus des onglets.
                let bar = app.tabBars.firstMatch
                if middle >= 0.8, let last, abs(last - element.frame.midY) < 2, element.isHittable,
                   !bar.exists || element.frame.maxY <= bar.frame.minY { return }
                last = element.frame.midY
                scroll(middle <= 0.17 ? -250 : min(420, max(120, element.frame.midY - app.frame.height * 0.5)))
            } else {
                scroll(420)
            }
        }
        XCTFail("Élément hors d'atteinte : \(element)", file: file, line: line)
    }

    func open(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        expect(any(identifier), 15, identifier, file: file, line: line).tap()
    }

    func back() { app.navigationBars.buttons.firstMatch.tap() }

    /// Menu « … » d'une séance, une fois sa lecture terminée.
    func option(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        open("session-options", file: file, line: line)
        let item = app.buttons[name].firstMatch
        expect(item, 8, name, file: file, line: line)
        XCTAssertTrue(item.isEnabled, "\(name) indisponible", file: file, line: line)
        item.tap()
    }

    func tab(_ name: String) { expect(app.tabBars.buttons[name]).tap() }
}
