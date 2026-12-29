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

    @Test("Deux pages identiques sont toujours égales et s'écrivent de la même façon")
    func equality() {
        let raw = SessionLayout().rawValue
        for _ in 0..<200 {
            #expect(SessionLayout() == SessionLayout())
            #expect(SessionLayout().rawValue == raw)
        }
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

    @Test("La musculation a ses cartes par défaut, dans son ordre")
    func strengthDefaults() {
        let layout = SessionLayout(strength: true)
        #expect(layout.visible.filter { $0.suits(strength: true) } == [.muscles, .strengthSets, .strengthFlow, .strengthEffort, .map, .energy, .load, .focus,
                                                                       .strengthProgress, .strengthWeek, .context, .sleep, .memories])
        #expect(Set(layout.order) == Set(SessionCard.allCases) && layout.order.count == SessionCard.allCases.count)
        #expect(layout.isOriginalOrder)
        #expect(SessionLayout(rawValue: layout.rawValue) == layout)
        #expect(SessionLayout().hidden.isEmpty && layout != SessionLayout())
    }

    @Test("Déplacer une carte de musculation garde la page de musculation")
    func strengthReorder() {
        var layout = SessionLayout(strength: true), cards = layout.suited
        cards.swapAt(0, 1)
        layout.reorder(cards)
        #expect(layout.suited == cards && !layout.isOriginalOrder)
        #expect(SessionLayout(rawValue: layout.rawValue)?.isStrength == true)
    }
}
