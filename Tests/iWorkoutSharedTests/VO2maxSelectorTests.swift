import Foundation
import Testing
import iWorkoutShared

@Suite("Sélection du VO2max réellement enregistré (IW-01-C03)")
struct VO2maxSelectorTests {

    private let reference = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Échantillon le plus proche de la référence gagne")
    func closest_sample_wins() {
        let samples = [
            VO2maxSelector.Sample(date: reference.addingTimeInterval(-100), valueMlPerKgMin: 50.0),
            VO2maxSelector.Sample(date: reference.addingTimeInterval(-10), valueMlPerKgMin: 52.5),
            VO2maxSelector.Sample(date: reference.addingTimeInterval(60), valueMlPerKgMin: 51.0)
        ]
        let selected = VO2maxSelector.select(samples: samples, reference: reference)
        #expect(selected != nil)
        if let selected {
            #expect(selected.valueMlPerKgMin == 52.5)
            #expect(selected.date == reference.addingTimeInterval(-10))
        }
    }

    @Test("Échantillon hors fenêtre : aucun résultat (jamais une valeur lointaine)")
    func out_of_window_returns_nil() {
        let samples = [
            VO2maxSelector.Sample(date: reference.addingTimeInterval(-300), valueMlPerKgMin: 50.0)
        ]
        #expect(VO2maxSelector.select(samples: samples, reference: reference) == nil)
    }

    @Test("Fenêtre bornée : un échantillon à ±120 s est accepté")
    func window_border_is_inclusive() {
        let samples = [
            VO2maxSelector.Sample(date: reference.addingTimeInterval(120), valueMlPerKgMin: 48.0)
        ]
        let selected = VO2maxSelector.select(samples: samples, reference: reference)
        #expect(selected != nil)
        if let selected {
            #expect(selected.valueMlPerKgMin == 48.0)
        }
    }

    @Test("Liste vide : nil")
    func empty_samples_return_nil() {
        #expect(VO2maxSelector.select(samples: [], reference: reference) == nil)
    }

    @Test("Fenêtre personnalisée respectée")
    func custom_window() {
        let samples = [
            VO2maxSelector.Sample(date: reference.addingTimeInterval(-30), valueMlPerKgMin: 50.0)
        ]
        #expect(VO2maxSelector.select(samples: samples, reference: reference, windowSeconds: 10) == nil)
        #expect(VO2maxSelector.select(samples: samples, reference: reference, windowSeconds: 60) != nil)
    }
}
