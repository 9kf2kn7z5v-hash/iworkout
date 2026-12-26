import Foundation
import HealthKit
import iWorkoutShared

/// Conversions d'unités HealthKit pour la récupération post-séance.
/// Les unités cibles sont celles de la source principale (Apple Watch) et de la
/// convention déjà validée sur appareil dans le lecteur d'activités :
/// FC et respiration en taux par minute (« count/min »), HRV SDNN en « ms », SpO2 en « % ».
/// `doubleValue(for:)` lève une exception Objective-C non rattrapable sur unité
/// incompatible : les cibles ci-dessous sont donc des conversions de taux ou identités,
/// jamais un passage entre dimension plate et taux.
public enum HealthKitUnits {

    /// Fréquence cardiaque en bpm (taux par minute, même lecture que le lecteur d'activités).
    public static func heart_rate_bpm(_ quantity: HKQuantity) -> Double? {
        HealthKitSafeUnits.double_value(quantity, in: HKUnit.count().unitDivided(by: .minute()))
    }

    /// Taux par minute (ex. fréquence respiratoire) depuis l'unité réelle de l'échantillon.
    public static func per_minute_value(_ quantity: HKQuantity) -> Double? {
        HealthKitSafeUnits.double_value(quantity, in: HKUnit.count().unitDivided(by: .minute()))
    }

    /// HRV SDNN en millisecondes (unité canonique « ms »).
    public static func hrv_sdnn_ms(_ quantity: HKQuantity) -> Double? {
        HealthKitSafeUnits.double_value(quantity, in: HKUnit(from: "ms"))
    }

    /// Saturation de 0 à 100 : l'unité « % » de Santé va de 0 à 1.
    public static func percent_value(_ quantity: HKQuantity) -> Double? {
        HealthKitSafeUnits.double_value(quantity, in: .percent()).map { $0 * 100 }
    }

    /// Température du poignet (sommeil) en °C (IW-UI-01-C02).
    public static func celsius_value(_ quantity: HKQuantity) -> Double? {
        HealthKitSafeUnits.double_value(quantity, in: HKUnit.degreeCelsius())
    }
}
