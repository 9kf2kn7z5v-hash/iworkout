import Foundation

/// Provenance de la série de distance effective utilisée pour l'analyse et l'affichage.
public enum DistanceSeriesSource: String, Codable, Hashable, Sendable {
    /// Série horodatée enregistrée par le moteur (distance cumulée HealthKit).
    case recorded
    /// Dérivée du tracé GPS accepté (séances enregistrées avant le schéma v2).
    case derivedFromGps
    /// Aucune série exploitable.
    case none
}

/// Série de distance effective d'une séance : la série enregistrée si elle existe,
/// sinon une dérivation du tracé GPS accepté (haversine successifs, points déjà validés
/// par le filtre). C'est ce qui rend splits, temps standards et dérive disponibles
/// pour les séances antérieures au schéma v2, sans jamais inventer de donnée.
public enum DistanceSeriesResolver {

    public static func resolve(_ session: RunningSession) -> (samples: [MetricSample], source: DistanceSeriesSource) {
        var samples = SessionRecords.normalized_distance_series(session.distanceSamples)
        var source: DistanceSeriesSource = .none
        if samples.count >= 2 {
            source = .recorded
        }
        // Une série Santé peut ne couvrir qu'une partie du workout. Si le
        // tracé GPS couvre la séance et concorde avec le total déclaré,
        // l'utiliser pour les abscisses et les splits manquants.
        let total = session.distanceMeters
        let recordedTotal = samples.last?.value ?? 0
        if session.gpsPoints.count >= 2,
           source == .none || (total.isFinite && total > 0 && recordedTotal < total * 0.95) {
            let gps = TrackSeries.cumulative_distance_samples(from: session.gpsPoints)
            if let first = gps.first, let last = gps.last,
               first.timestamp.timeIntervalSince(session.startDate) <= 120,
               session.endDate.timeIntervalSince(last.timestamp) <= 120,
               last.value > 0,
               (source == .none || (total > 0 && abs(last.value - total) <= total * 0.05)) {
                samples = gps
                source = .derivedFromGps
            }
        }
        return (samples: samples, source: source)
    }

    /// Distance totale à utiliser pour les seuils de splits et les temps standards :
    /// la plus grande entre la distance système et la valeur finale de la série
    /// effective. Corrige le cas où les deux divergent (ex. série HealthKit ou tracé
    /// GPS légèrement plus long que la statistique système) : sans ce repli, les
    /// derniers kilomètres complets ne franchissent aucun seuil et les splits manquent.
    public static func effective_total_meters(_ session: RunningSession) -> Double {
        let resolved = resolve(session)
        var result = session.distanceMeters.isFinite ? max(0, session.distanceMeters) : 0
        if let last = resolved.samples.last {
            result = max(result, last.value)
        }
        return result
    }
}
