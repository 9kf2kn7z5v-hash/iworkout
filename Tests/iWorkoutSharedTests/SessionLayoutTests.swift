import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Page d'une activité modulable")
struct SessionLayoutTests {
    @Test("L'ordre et les cartes masquées sont relus à l'identique")
    func roundTrip() {
        var layout = SessionLayout()
        layout.order.swapAt(0, 5)
        layout.hidden = [.zones, .air]
        let read = SessionLayout(rawValue: layout.rawValue)
        #expect(read == layout)
        #expect(read?.visible.contains(.zones) == false)
        #expect(read?.isOriginalOrder == false)
    }

    @Test("Une carte inconnue est ignorée, une carte nouvelle prend sa place, un doublon disparaît")
    func upgrade() throws {
        let known = SessionCard.allCases.filter { $0 != .speed && $0 != .map }.map(\.rawValue)
        let data = try JSONEncoder().encode(["order": known + ["heart", "ancienne"], "hidden": ["ancienne", "load"]])
        let layout = try #require(SessionLayout(rawValue: String(decoding: data, as: UTF8.self)))
        #expect(layout.order == SessionCard.allCases)
        #expect(layout.hidden == [.load])
        #expect(SessionLayout(rawValue: "abîmé") == nil)
    }
}
