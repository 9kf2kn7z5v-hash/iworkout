import Foundation

/// Calcul de la cadence de course (pas par minute).
/// HealthKit ne fournit pas de type « cadence course » ; la cadence est calculée
/// depuis la longueur de pas (`runningStrideLength`, distance d'UN pas) et la distance parcourue :
///   pas = Δdistance / longueur_de_pas
///   cadence (pas/min) = pas / Δt(en minutes)
public enum CadenceCalculator {

    /// Moyenne sur le temps actif déclaré par la séance.
    public static func average_spm(totalSteps: Double?, activeSeconds: TimeInterval) -> Double? {
        guard let totalSteps, totalSteps.isFinite, totalSteps > 0,
              activeSeconds.isFinite, activeSeconds > 0 else { return nil }
        let cadence = totalSteps * 60 / activeSeconds
        return cadence.isFinite && cadence <= 300 ? cadence : nil
    }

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

/// Rapproche les compteurs cumulés et les longueurs de pas qui arrivent dans
/// des lots HealthKit indépendants. Aucun intervalle n'est prolongé au-delà
/// de la dernière mesure ni à travers une pause.
public struct LiveCadenceTracker: Sendable {
    public static let maxGapSeconds: TimeInterval = 30
    public static let freshnessSeconds: TimeInterval = 20

    private var stride: MetricSample?
    private var distance: MetricSample?
    private var steps: MetricSample?
    private var nativeCadence: MetricSample?
    private var derivedCadence: MetricSample?

    public init() {}

    public mutating func reset() {
        self = LiveCadenceTracker()
    }

    public mutating func ingest_stride(_ meters: Double, at date: Date) {
        guard meters.isFinite, meters > 0, date.timeIntervalSinceReferenceDate.isFinite,
              stride.map({ date > $0.timestamp }) ?? true else { return }
        stride = MetricSample(timestamp: date, value: meters)
    }

    /// Compteur HealthKit de pas, prioritaire lorsqu'il est disponible et récent.
    public mutating func ingest_steps(_ total: Double, at date: Date) -> MetricSample? {
        guard total.isFinite, total >= 0, date.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let current = MetricSample(timestamp: date, value: total)
        guard let previous = steps else { steps = current; return nil }
        guard date > previous.timestamp, total >= previous.value else { return nil }
        steps = current
        let interval = date.timeIntervalSince(previous.timestamp)
        guard interval <= Self.maxGapSeconds else { nativeCadence = nil; return nil }
        let cadence = (total - previous.value) * 60 / interval
        guard cadence.isFinite, cadence <= 300 else { nativeCadence = nil; return nil }
        let sample = MetricSample(timestamp: date, value: cadence)
        nativeCadence = sample
        return sample
    }

    /// Repli : distance réellement mesurée et dernière longueur de pas récente.
    /// La durée est celle des deux relevés de distance, pas celle des relevés de foulée.
    public mutating func ingest_distance(_ meters: Double, at date: Date) -> MetricSample? {
        guard meters.isFinite, meters >= 0, date.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let current = MetricSample(timestamp: date, value: meters)
        guard let previous = distance else { distance = current; return nil }
        guard date > previous.timestamp, meters >= previous.value else { return nil }
        distance = current
        let interval = date.timeIntervalSince(previous.timestamp)
        guard interval <= Self.maxGapSeconds, let stride,
              date >= stride.timestamp, date.timeIntervalSince(stride.timestamp) <= Self.freshnessSeconds,
              let cadence = CadenceCalculator.cadence_spm(step_length_meters: stride.value,
                  distance_delta_meters: meters - previous.value, interval_seconds: interval),
              cadence <= 300 else { derivedCadence = nil; return nil }
        let sample = MetricSample(timestamp: date, value: cadence)
        derivedCadence = sample
        if let nativeCadence, date.timeIntervalSince(nativeCadence.timestamp) <= Self.freshnessSeconds { return nil }
        return sample
    }

    public func current(at date: Date) -> MetricSample? {
        for sample in [nativeCadence, derivedCadence] {
            if let sample, date >= sample.timestamp, date.timeIntervalSince(sample.timestamp) <= Self.freshnessSeconds {
                return sample
            }
        }
        return nil
    }
}
