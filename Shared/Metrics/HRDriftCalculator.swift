import Foundation

/// Dérive cardiaque et découplage aérobie entre la première et la seconde moitié
/// de la partie active d'une séance.
///
/// Formules documentées :
///   hr_drift_percent = (hr_second_half − hr_first_half) / hr_first_half × 100
///   efficiency = vitesse (km/h) / FC (bpm), ou puissance (W) / FC si la puissance existe
///   decoupling_percent = (efficiency_first − efficiency_second) / efficiency_first × 100
///
/// Interprétation : ces indicateurs signalent une dégradation de l'efficacité,
/// mais ils ne sont PAS une mesure universelle de fatigue. Ils sont influencés par
/// la chaleur, l'humidité, le vent, le dénivelé, les arrêts, l'intensité, la durée,
/// la fatigue, l'hydratation et les variations de terrain.
public enum HRDriftCalculator {

    public static let formulaVersion = 2

    /// Durée active minimale pour que l'analyse soit présentée (secondes).
    public static let minActiveSeconds: TimeInterval = 20 * 60
    /// Couverture minimale des échantillons de FC sur la durée active (fraction).
    public static let minHeartRateCoverage = 0.8
    /// Durée minimale de FC dans chaque moitié (secondes).
    public static let minHalfCoverageSeconds: TimeInterval = 5 * 60

    /// Rapport de dérive / découplage.
    public struct Report: Codable, Hashable, Sendable {
        public let firstHalfHeartRateBpm: Double
        public let secondHalfHeartRateBpm: Double
        /// Écart relatif de FC en % (positif = FC plus haute en seconde moitié).
        public let heartRateDriftPercent: Double
        public let firstHalfSpeedKmh: Double?
        public let secondHalfSpeedKmh: Double?
        public let firstHalfPowerW: Double?
        public let secondHalfPowerW: Double?
        /// true si le découplage est basé sur puissance/FC (plus robuste que vitesse/FC).
        public let usedPower: Bool
        /// Découplage en % (positif = efficacité perdue en seconde moitié).
        public let decouplingPercent: Double?
        public let trace: MetricTrace
        /// Facteurs d'influence rappelés à l'affichage (jamais un diagnostic).
        public let influenceFactors: String

        public init(
            firstHalfHeartRateBpm: Double,
            secondHalfHeartRateBpm: Double,
            heartRateDriftPercent: Double,
            firstHalfSpeedKmh: Double?,
            secondHalfSpeedKmh: Double?,
            firstHalfPowerW: Double?,
            secondHalfPowerW: Double?,
            usedPower: Bool,
            decouplingPercent: Double?,
            trace: MetricTrace
        ) {
            self.firstHalfHeartRateBpm = firstHalfHeartRateBpm
            self.secondHalfHeartRateBpm = secondHalfHeartRateBpm
            self.heartRateDriftPercent = heartRateDriftPercent
            self.firstHalfSpeedKmh = firstHalfSpeedKmh
            self.secondHalfSpeedKmh = secondHalfSpeedKmh
            self.firstHalfPowerW = firstHalfPowerW
            self.secondHalfPowerW = secondHalfPowerW
            self.usedPower = usedPower
            self.decouplingPercent = decouplingPercent
            self.trace = trace
            self.influenceFactors = "Influencé par : chaleur, humidité, vent, dénivelé, arrêts, intensité, durée, fatigue, hydratation, terrain."
        }
    }

    /// Données minimales nécessaires.
    public struct Input: Sendable {
        public let startDate: Date
        public let endDate: Date
        public let pauses: [PauseInterval]
        public let heartRateSamples: [MetricSample]
        /// Distance cumulée (m) horodatée, croissante.
        public let distanceSamples: [MetricSample]
        public let powerSamples: [MetricSample]
        public let activeDuration: TimeInterval

        public init(
            startDate: Date,
            endDate: Date,
            pauses: [PauseInterval],
            heartRateSamples: [MetricSample],
            distanceSamples: [MetricSample],
            powerSamples: [MetricSample],
            activeDuration: TimeInterval
        ) {
            self.startDate = startDate
            self.endDate = endDate
            self.pauses = pauses
            self.heartRateSamples = heartRateSamples
            self.distanceSamples = distanceSamples
            self.powerSamples = powerSamples
            self.activeDuration = activeDuration
        }
    }

    /// Calcule le rapport ; renvoie nil si la séance est trop courte ou les données insuffisantes.
    public static func compute(_ input: Input) -> Report? {
        var result: Report?
        let active = input.activeDuration
        if active >= minActiveSeconds {
            // Instant mural du milieu de la partie active (en tenant compte des pauses).
            let midWall = wall_time_at_active_fraction(0.5, input: input)
            if let midWall {
                let first = RunningMath.covered_statistics(samples: input.heartRateSamples, start: input.startDate, end: midWall, pauses: input.pauses)
                let second = RunningMath.covered_statistics(samples: input.heartRateSamples, start: midWall, end: input.endDate, pauses: input.pauses)
                let measuredCoverage = first.coveredSeconds + second.coveredSeconds
                let coverage = min(1, measuredCoverage / active)
                if let firstHr = first.mean, let secondHr = second.mean, firstHr > 0, secondHr > 0 {
                    if coverage >= minHeartRateCoverage &&
                        first.coveredSeconds >= minHalfCoverageSeconds && second.coveredSeconds >= minHalfCoverageSeconds {
                        let drift = (secondHr - firstHr) / firstHr * 100.0
                        let firstSpeed = speed_over(input.startDate, midWall, input: input)
                        let secondSpeed = speed_over(midWall, input.endDate, input: input)
                        let firstPower = average_power(input.startDate, midWall, input: input)
                        let secondPower = average_power(midWall, input.endDate, input: input)
                        var decoupling: Double?
                        var usedPower = false
                        if let firstPower, let secondPower, firstPower > 0 {
                            // Puissance disponible : on privilégie puissance/FC.
                            let efficiencyFirst = firstPower / firstHr
                            let efficiencySecond = secondPower / secondHr
                            if efficiencyFirst > 0 {
                                decoupling = (efficiencyFirst - efficiencySecond) / efficiencyFirst * 100.0
                            }
                            usedPower = true
                        } else if let firstSpeed, let secondSpeed, firstSpeed > 0 {
                            let efficiencyFirst = firstSpeed / firstHr
                            let efficiencySecond = secondSpeed / secondHr
                            if efficiencyFirst > 0 {
                                decoupling = (efficiencyFirst - efficiencySecond) / efficiencyFirst * 100.0
                            }
                        }
                        let reliability = reliability(powerBased: usedPower, coverage: coverage)
                        let trace = MetricTrace(
                            source: .calculated,
                            reliability: reliability,
                            sampleCount: input.heartRateSamples.count,
                            coveredSeconds: measuredCoverage,
                            formulaVersion: Self.formulaVersion,
                            limitations: usedPower ? nil : "Basé sur vitesse/FC (pas de puissance) ; indicateur orientatif, pas un diagnostic."
                        )
                        result = Report(
                            firstHalfHeartRateBpm: firstHr,
                            secondHalfHeartRateBpm: secondHr,
                            heartRateDriftPercent: drift,
                            firstHalfSpeedKmh: firstSpeed,
                            secondHalfSpeedKmh: secondSpeed,
                            firstHalfPowerW: firstPower,
                            secondHalfPowerW: secondPower,
                            usedPower: usedPower,
                            decouplingPercent: decoupling,
                            trace: trace
                        )
                    }
                }
            }
        }
        return result
    }

    private static func reliability(powerBased: Bool, coverage: Double) -> MetricReliability {
        var result: MetricReliability
        if powerBased {
            result = .high
        } else if coverage >= 0.95 {
            result = .medium
        } else {
            result = .low
        }
        return result
    }

    // MARK: - Helpers temporels

    /// Instant mural correspondant à une fraction (0...1) du temps actif,
    /// en parcourant les intervalles actifs (pauses exclues).
    private static func wall_time_at_active_fraction(_ fraction: Double, input: Input) -> Date? {
        var result: Date?
        let target = input.activeDuration * fraction
        let blocks = SplitCalculator.active_intervals(start: input.startDate, end: input.endDate, pauses: input.pauses)
        var consumed: TimeInterval = 0
        for block in blocks {
            let blockLength = block.1.timeIntervalSince(block.0)
            if consumed + blockLength >= target {
                let remaining = target - consumed
                result = block.0.addingTimeInterval(remaining)
                break
            }
            consumed += blockLength
        }
        return result
    }

    /// Vitesse moyenne (km/h) sur [from, to[ depuis la série de distance cumulée.
    private static func speed_over(_ from: Date, _ to: Date, input: Input) -> Double? {
        var result: Double?
        let series = input.distanceSamples
        if series.count >= 2 {
            let startValue = value_at(from, series: series)
            let endValue = value_at(to, series: series)
            let interval = RunningMath.active_duration(start: from, end: to, pauses: input.pauses)
            if let startValue, let endValue, interval > 0 {
                let meters = endValue - startValue
                if meters > 0 {
                    result = RunningMath.speed_kmh(distance_meters: meters, seconds: interval)
                }
            }
        }
        return result
    }

    /// Utilise la puissance uniquement si les deux demi-séances sont suffisamment couvertes.
    private static func average_power(_ from: Date, _ to: Date, input: Input) -> Double? {
        let stats = RunningMath.covered_statistics(samples: input.powerSamples, start: from, end: to, pauses: input.pauses)
        let active = RunningMath.active_duration(start: from, end: to, pauses: input.pauses)
        if active > 0, stats.coveredSeconds / active >= minHeartRateCoverage {
            return stats.mean
        }
        return nil
    }

    /// Valeur interpolée d'une série cumulative à un instant (bornée aux extrémités).
    private static func value_at(_ time: Date, series: [MetricSample]) -> Double? {
        var result: Double?
        let count = series.count
        if count >= 1 {
            if time <= series.first!.timestamp {
                result = series.first!.value
            } else if time >= series[count - 1].timestamp {
                result = series[count - 1].value
            } else {
                var i = 0
                while i + 1 < count {
                    let lower = series[i]
                    let upper = series[i + 1]
                    if time >= lower.timestamp && time <= upper.timestamp {
                        let span = upper.timestamp.timeIntervalSince(lower.timestamp)
                        if span > 0 {
                            let fraction = time.timeIntervalSince(lower.timestamp) / span
                            result = lower.value + (upper.value - lower.value) * fraction
                        } else {
                            result = upper.value
                        }
                        break
                    }
                    i += 1
                }
            }
        }
        return result
    }
}
