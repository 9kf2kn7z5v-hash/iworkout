import Foundation
import Testing
import iWorkoutShared

@Suite("Cadence")
struct CadenceCalculatorTests {

    @Test("Cadence moyenne sur le temps actif de la séance")
    func average_active_cadence() {
        let cadence = CadenceCalculator.average_spm(totalSteps: 8226, activeSeconds: 2859)
        #expect(abs((cadence ?? 0) - 172.6338) < 0.001)
        #expect(CadenceCalculator.average_spm(totalSteps: nil, activeSeconds: 60) == nil)
        #expect(CadenceCalculator.average_spm(totalSteps: 100, activeSeconds: 0) == nil)
    }

    @Test("Cadence : 60 pas en 1 minute = 60 spm")
    func basic_cadence() {
        // Longueur de pas 1 m, 60 m parcourus en 60 s → 60 pas/min
        let cadence = CadenceCalculator.cadence_spm(
            step_length_meters: 1.0,
            distance_delta_meters: 60.0,
            interval_seconds: 60
        )
        #expect(cadence != nil)
        if let cadence {
            #expect(abs(cadence - 60) < 0.001)
        }
    }

    @Test("Cadence : pas de 1,1 m sur 5,5 km/h")
    func realistic_cadence() {
        // 5,5 km/h = 1,527 m/s ; pas de 1,1 m → ~1,388 pas/s → ~83 spm
        let cadence = CadenceCalculator.cadence_spm(
            step_length_meters: 1.1,
            distance_delta_meters: 100.0,
            interval_seconds: 65.5
        )
        #expect(cadence != nil)
        if let cadence {
            #expect(abs(cadence - 83.9) < 1.0, "cadence obtenue : \(cadence)")
        }
    }

    @Test("Cadence : données incohérentes → nil")
    func invalid_inputs() {
        #expect(CadenceCalculator.cadence_spm(step_length_meters: 0, distance_delta_meters: 10, interval_seconds: 10) == nil)
        #expect(CadenceCalculator.cadence_spm(step_length_meters: 1, distance_delta_meters: 10, interval_seconds: 0) == nil)
        #expect(CadenceCalculator.cadence_spm(step_length_meters: 1, distance_delta_meters: -10, interval_seconds: 10) == nil)
    }
    @Test("Cadence live : un lot foulée distinct du lot distance est exploitable")
    func asynchronous_cadence() {
        let start = Date(timeIntervalSince1970: 1000)
        var tracker = LiveCadenceTracker()
        #expect(tracker.ingest_distance(0, at: start) == nil)
        tracker.ingest_stride(1, at: start.addingTimeInterval(2))
        let derived = tracker.ingest_distance(30, at: start.addingTimeInterval(10))
        #expect(derived?.value == 180)
        #expect(tracker.current(at: start.addingTimeInterval(12))?.value == 180)
        #expect(tracker.current(at: start.addingTimeInterval(31)) == nil)
    }

    @Test("Cadence live : priorité au compteur HealthKit sans double comptage")
    func native_cadence_priority() {
        let start = Date(timeIntervalSince1970: 1000)
        var tracker = LiveCadenceTracker()
        tracker.ingest_stride(1, at: start)
        #expect(tracker.ingest_steps(0, at: start) == nil)
        #expect(tracker.ingest_distance(0, at: start) == nil)
        #expect(tracker.ingest_steps(20, at: start.addingTimeInterval(10))?.value == 120)
        #expect(tracker.ingest_distance(30, at: start.addingTimeInterval(10)) == nil)
        #expect(tracker.current(at: start.addingTimeInterval(10))?.value == 120)
        #expect(tracker.ingest_steps(10, at: start.addingTimeInterval(11)) == nil)
    }

    @Test("Cadence live : pas de calcul à travers une pause ou un trou prolongé")
    func reset_and_gap() {
        let start = Date(timeIntervalSince1970: 1000)
        var tracker = LiveCadenceTracker()
        _ = tracker.ingest_distance(100, at: start)
        tracker.ingest_stride(1, at: start)
        #expect(tracker.ingest_distance(300, at: start.addingTimeInterval(60)) == nil)
        tracker.reset()
        #expect(tracker.current(at: start.addingTimeInterval(61)) == nil)
        #expect(tracker.ingest_distance(300, at: start.addingTimeInterval(61)) == nil)
        tracker.ingest_stride(1, at: start.addingTimeInterval(62))
        #expect(tracker.ingest_distance(330, at: start.addingTimeInterval(71))?.value == 180)
    }
}
