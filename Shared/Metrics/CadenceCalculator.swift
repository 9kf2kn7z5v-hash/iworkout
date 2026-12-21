import Foundation

/// Calcul de la cadence de course (pas par minute).
/// HealthKit ne fournit pas de type « cadence course » ; la cadence est calculée
/// depuis la longueur de pas (`runningStrideLength`, distance d'UN pas) et la distance parcourue :
///   pas = Δdistance / longueur_de_pas
///   cadence (pas/min) = pas / Δt(en minutes)
public enum CadenceCalculator {

    /// Cadence en pas/min sur un intervalle. Renvoie nil si les données sont incohérentes.
    public static func cadence_spm(
        step_length_meters: Double,
        distance_delta_meters: Double,
        interval_seconds: TimeInterval
    ) -> Double? {
        var result: Double?
        if step_length_meters.isFinite && interval_seconds.isFinite && distance_delta_meters.isFinite && step_length_meters > 0 && interval_seconds > 0 && distance_delta_meters >= 0 {
            let steps = distance_delta_meters / step_length_meters
            let minutes = interval_seconds / 60.0
            let cadence = steps / minutes
            if cadence.isFinite { result = cadence }
        }
        return result
    }
}
