import Foundation

/// Calculs liés aux zones cardiaques.
public enum ZoneCalculator {

    /// Répartition du temps passé dans chaque zone, en secondes.
    /// Chaque échantillon est rattaché à la zone de sa valeur ; la durée considérée
    /// est l'intervalle jusqu'à l'échantillon suivant (ou jusqu'à `end`, plafonné à 30 s).
    /// Les intervalles incohérents (négatifs ou > 30 s) sont ignorés.
    public static func accumulate_zone_seconds(
        heart_rate_samples samples: [MetricSample],
        zones: HeartRateZones,
        end: Date
    ) -> [Int: TimeInterval] {
        var result: [Int: TimeInterval] = [:]
        let maxSampleGap: TimeInterval = 30
        let count = samples.count
        for index in 0..<count {
            let sample = samples[index]
            var nextDate = end
            if index + 1 < count {
                nextDate = samples[index + 1].timestamp
            }
            let gap = nextDate.timeIntervalSince(sample.timestamp)
            // On ne compte que les intervalles cohérents (positifs et ≤ 30 s).
            if gap > 0 && gap <= maxSampleGap {
                let zoneIndex = zones.zone_index(for_bpm: sample.value)
                result[zoneIndex, default: 0] += gap
            }
        }
        return result
    }
}
