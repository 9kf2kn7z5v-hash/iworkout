import Foundation
import HealthKit
import os.log

/// Conversions d'unités HealthKit sûres (toutes plateformes du module partagé).
/// `HKQuantity.doubleValue(for:)` lève une exception Objective-C non rattrapable si les
/// unités sont incompatibles : c'était la cause du crash montre au démarrage de séance
/// (IW-01-C01, FC stockée en count/min lue avec .count()). Ce helper renvoie nil au lieu
/// de lever l'exception quand l'unité réelle n'est pas compatible avec l'unité cible.
public enum HealthKitSafeUnits {

    private static let logger = Logger(subsystem: "fr.belmokhtar.iworkout", category: "healthkit-units")

    /// Convertit la quantité vers l'unité cible ; nil si absente ou unité incompatible.
    /// Le garde de compatibilité rend le `doubleValue(for:)` suivant sans exception
    /// (nom Swift réel de isCompatibleWithUnit: dans le SDK iOS 27 / watchOS 26).
    public static func double_value(_ quantity: HKQuantity?, in unit: HKUnit) -> Double? {
        var result: Double?
        if let quantity {
            if quantity.is(compatibleWith: unit) {
                let value = quantity.doubleValue(for: unit)
                if value.isFinite { result = value }
            } else {
                logger.warning("Unité HealthKit incompatible : la valeur ne peut pas être convertie en \(unit)")
            }
        }
        return result
    }
}
