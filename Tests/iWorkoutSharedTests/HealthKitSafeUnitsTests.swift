import Foundation
import HealthKit
import Testing
import iWorkoutShared

/// Tests de régression IW-01-C01 : crash montre au démarrage d'une séance.
/// Cause racine : `.doubleValue(for: .count())` appliqué à une fréquence cardiaque
/// stockée en count/min → exception Objective-C non rattrapable → SIGABRT.
/// La conversion doit utiliser l'unité réelle (count/min) et tolérer sans lever
/// d'exception toute unité incompatible.
struct HealthKitSafeUnitsTests {

    /// Unité canonique de la FC (même convention que le reste du projet).
    private static let bpmUnit = HKUnit.count().unitDivided(by: .minute())

    @Test func heart_rate_count_per_minute_is_read_as_bpm() {
        // Cas nominal du builder live : la FC arrive en count/min.
        let quantity = HKQuantity(unit: Self.bpmUnit, doubleValue: 152)
        let bpm = HealthKitSafeUnits.double_value(quantity, in: Self.bpmUnit)
        #expect(bpm == 152.0)
    }

    @Test func heart_rate_per_second_is_converted_to_bpm() {
        // Taux compatibles : 2,5 count/s = 150 bpm (conversion, pas de repli).
        let perSecondUnit = HKUnit.count().unitDivided(by: .second())
        let quantity = HKQuantity(unit: perSecondUnit, doubleValue: 2.5)
        let bpm = HealthKitSafeUnits.double_value(quantity, in: Self.bpmUnit)
        #expect(abs((bpm ?? 0) - 150.0) < 0.001)
    }

    @Test func incompatible_unit_returns_nil_without_raising() {
        // Le motif exact du crash : unité incompatible avec l'unité cible.
        // Avant le correctif, cette lecture levait NSInvalidArgumentException.
        let quantity = HKQuantity(unit: .meter(), doubleValue: 1200)
        let bpm = HealthKitSafeUnits.double_value(quantity, in: Self.bpmUnit)
        #expect(bpm == nil)
    }

    @Test func nil_quantity_returns_nil() {
        let value = HealthKitSafeUnits.double_value(nil, in: Self.bpmUnit)
        #expect(value == nil)
    }

    @Test func energy_kilocalorie_is_read_directly() {
        let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: 42.5)
        let kcal = HealthKitSafeUnits.double_value(quantity, in: .kilocalorie())
        #expect(kcal == 42.5)
    }
}
