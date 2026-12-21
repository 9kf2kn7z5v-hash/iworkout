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
        end: Date,
        start: Date? = nil,
        pauses: [PauseInterval] = []
    ) -> [Int: TimeInterval] {
        var result: [Int: TimeInterval] = [:]
        let maxSampleGap: TimeInterval = 30
        let ordered = samples.sorted { $0.timestamp < $1.timestamp }
        let count = ordered.count
        for index in 0..<count {
            let sample = ordered[index]
            guard sample.value.isFinite, sample.value > 0, sample.timestamp < end else { continue }
            var nextDate = end
            if index + 1 < count {
                nextDate = min(end, ordered[index + 1].timestamp)
            }
            let gap = nextDate.timeIntervalSince(sample.timestamp)
            // On ne compte que les intervalles cohérents (positifs et ≤ 30 s).
            if gap > 0 && gap <= maxSampleGap {
                let lower = max(start ?? sample.timestamp, sample.timestamp)
                let active = RunningMath.active_duration(start: lower, end: nextDate, pauses: pauses)
                if active > 0 {
                    let zoneIndex = zones.zone_index(for_bpm: sample.value)
                    result[zoneIndex, default: 0] += active
                }
            }
        }
        return result
    }
}
