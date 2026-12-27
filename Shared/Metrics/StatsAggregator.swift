import Foundation

/// Calcul des statistiques agrégées d'une séance à partir de ses échantillons.
/// Fonction pure : appliquée à la finalisation normale et à la récupération après interruption.
public enum StatsAggregator {

    /// Recalcule l'ensemble des agrégats d'une séance depuis ses séries temporelles.
    public static func apply_statistics(to session: inout RunningSession) {
        let start = session.startDate
        let end = session.endDate
        let pauses = session.pauses
        func valid(_ samples: [MetricSample], positive: Bool = false) -> [MetricSample] {
            samples.filter { sample in
                sample.value.isFinite && sample.value >= 0 && (!positive || sample.value > 0)
                    && sample.timestamp >= start && sample.timestamp <= end
                    && !pauses.contains { $0.start <= sample.timestamp && sample.timestamp < $0.end }
            }.sorted { $0.timestamp < $1.timestamp }
        }
        let heartRates = valid(session.heartRateSamples, positive: true)
        let powers = valid(session.powerSamples).map(\.value)
        let steps = valid(session.cadenceSamples, positive: true).filter { $0.value <= 300 }
        let cadences = steps.map(\.value)
        let active = RunningMath.active_duration(start: start, end: end, pauses: pauses)
        /// Moyenne sur le temps, la montre ne mesurant pas à intervalle régulier. Si les mesures sont trop
        /// espacées pour couvrir la séance, la moyenne simple reste la plus représentative.
        func time_mean(_ samples: [MetricSample]) -> Double? {
            let covered = RunningMath.covered_statistics(samples: samples, start: start, end: end, pauses: pauses)
            return covered.coveredSeconds >= 0.8 * active ? covered.mean ?? finite_mean(samples.map(\.value)) : finite_mean(samples.map(\.value))
        }

        // Conserver les agrégats valides déjà présents si une séance rétablie
        // ne possède plus la série brute (sans inventer un zéro).
        if !heartRates.isEmpty {
            let values = heartRates.map(\.value)
            session.avgHeartRate = time_mean(heartRates)
            session.maxHeartRate = values.max()
            session.minHeartRate = values.min()
            session.startHeartRate = heartRates.first?.value
            session.endHeartRate = heartRates.last?.value
        } else {
            session.avgHeartRate = valid_summary(session.avgHeartRate, positive: true)
            session.maxHeartRate = valid_summary(session.maxHeartRate, positive: true)
            session.minHeartRate = valid_summary(session.minHeartRate, positive: true)
            session.startHeartRate = valid_summary(session.startHeartRate, positive: true)
            session.endHeartRate = valid_summary(session.endHeartRate, positive: true)
        }
        let powerMean = RunningMath.covered_statistics(samples: valid(session.powerSamples),
            start: start, end: end, pauses: pauses).mean
        session.avgPower = powers.isEmpty ? valid_summary(session.avgPower) : (powerMean ?? finite_mean(powers))
        session.maxPower = powers.isEmpty ? valid_summary(session.maxPower) : powers.max()
        session.avgCadence = cadences.isEmpty ? valid_summary(session.avgCadence) : time_mean(steps)
        session.maxCadence = cadences.isEmpty ? valid_summary(session.maxCadence) : cadences.max()
        session.minCadence = cadences.isEmpty ? valid_summary(session.minCadence) : cadences.filter { $0 > 0 }.min()

        session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
            heart_rate_samples: session.heartRateSamples,
            zones: session.heartRateZones,
            end: session.endDate,
            start: session.startDate,
            pauses: session.pauses
        )
    }
    private static func finite_mean(_ values: [Double]) -> Double? {
        RunningMath.mean(values).flatMap { $0.isFinite ? $0 : nil }
    }

    private static func valid_summary(_ value: Double?, positive: Bool = false) -> Double? {
        value.flatMap { $0.isFinite && $0 >= 0 && (!positive || $0 > 0) ? $0 : nil }
    }
}

public struct RunVolume: Identifiable, Sendable {
    public let id: Date
    public var meters = 0.0
    public var seconds = 0.0

    /// Une passe sur les activités déjà dédoublonnées. L’addition calendaire
    /// respecte les jours de 23/25 heures et les mois de longueurs différentes.
    public static func buckets(_ sessions: [RunningSession], from start: Date, until end: Date,
                               daily: Bool, calendar: Calendar = .current) -> [Self] {
        let component: Calendar.Component = daily ? .day : .month
        guard start <= end, let first = calendar.dateInterval(of: component, for: start)?.start else { return [] }
        var values: [Date: Self] = [:]
        for run in sessions where run.startDate >= start && run.startDate <= end {
            guard let date = calendar.dateInterval(of: component, for: run.startDate)?.start else { continue }
            if run.distanceMeters.isFinite && run.distanceMeters > 0 {
                values[date, default: Self(id: date)].meters += run.distanceMeters
            }
            if run.activeDuration.isFinite && run.activeDuration > 0 {
                values[date, default: Self(id: date)].seconds += run.activeDuration
            }
        }
        var result: [Self] = []
        var cursor = first
        while cursor <= end, let next = calendar.date(byAdding: component, value: 1, to: cursor), next > cursor {
            result.append(values[cursor] ?? Self(id: cursor))
            cursor = next
        }
        return result
    }
}
