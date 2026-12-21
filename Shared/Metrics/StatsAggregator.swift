import Foundation

/// Calcul des statistiques agrégées d'une séance à partir de ses échantillons.
/// Fonction pure : appliquée à la finalisation normale et à la récupération après interruption.
public enum StatsAggregator {

    /// Recalcule l'ensemble des agrégats d'une séance depuis ses séries temporelles.
    public static func apply_statistics(to session: inout RunningSession) {
        let heartRates = session.heartRateSamples.map(\.value)
        session.avgHeartRate = RunningMath.mean(heartRates)
        session.maxHeartRate = heartRates.max()

        let powers = session.powerSamples.map(\.value)
        session.avgPower = RunningMath.mean(powers)
        session.maxPower = powers.max()

        let cadences = session.cadenceSamples.map(\.value)
        session.avgCadence = RunningMath.mean(cadences)
        session.maxCadence = cadences.max()

        session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
            heart_rate_samples: session.heartRateSamples,
            zones: session.heartRateZones,
            end: session.endDate,
            start: session.startDate,
            pauses: session.pauses
        )
    }
}
