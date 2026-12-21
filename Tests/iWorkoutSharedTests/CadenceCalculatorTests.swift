import Foundation
import Testing
import iWorkoutShared

@Suite("Cadence")
struct CadenceCalculatorTests {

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
}
