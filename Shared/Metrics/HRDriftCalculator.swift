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

    public static let formulaVersion = 1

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
                let firstHr = average_hr(from: input.startDate, to: midWall, samples: input.heartRateSamples)
                let secondHr = average_hr(from: midWall, to: input.endDate, samples: input.heartRateSamples)
                if let firstHr, let secondHr, firstHr > 0 {
                    let coverage = heart_rate_coverage(input: input)
                    let firstHalfOk = half_coverage(from: input.startDate, to: midWall, samples: input.heartRateSamples)
                    let secondHalfOk = half_coverage(from: midWall, to: input.endDate, samples: input.heartRateSamples)
                    if coverage >= minHeartRateCoverage && firstHalfOk && secondHalfOk {
                        let drift = (secondHr - firstHr) / firstHr * 100.0
                        let firstSpeed = speed_over(input.startDate, midWall, input: input)
                        let secondSpeed = speed_over(midWall, input.endDate, input: input)
                        let firstPower = average_power(input.startDate, midWall, samples: input.powerSamples)
                        let secondPower = average_power(midWall, input.endDate, samples: input.powerSamples)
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
                            coveredSeconds: active,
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

    /// Moyenne des FC dans [from, to[ (nil si aucun échantillon).
    private static func average_hr(from: Date, to: Date, samples: [MetricSample]) -> Double? {
        var sum = 0.0
        var count = 0
        for sample in samples {
            if sample.timestamp >= from && sample.timestamp < to {
                sum += sample.value
                count += 1
            }
        }
        var result: Double?
        if count > 0 {
            result = sum / Double(count)
        }
        return result
    }

    /// Couverture globale des FC sur la durée active (fraction 0...1).
    private static func heart_rate_coverage(input: Input) -> Double {
        var total: TimeInterval = 0
        for sample in input.heartRateSamples {
            if sample.timestamp >= input.startDate && sample.timestamp < input.endDate {
                total += 1
            }
        }
        var result = 0.0
        if input.activeDuration > 0 {
            // Les échantillons sont ~1 Hz : le nombre d'échantillons ≈ la couverture en secondes.
            result = min(1, Double(total) / input.activeDuration)
        }
        return result
    }

    /// true si la moitié contient au moins `minHalfCoverageSeconds` de FC.
    private static func half_coverage(from: Date, to: Date, samples: [MetricSample]) -> Bool {
        var count = 0
        for sample in samples {
            if sample.timestamp >= from && sample.timestamp < to {
                count += 1
            }
        }
        return Double(count) >= minHalfCoverageSeconds
    }

    /// Vitesse moyenne (km/h) sur [from, to[ depuis la série de distance cumulée.
    private static func speed_over(_ from: Date, _ to: Date, input: Input) -> Double? {
        var result: Double?
        let series = input.distanceSamples
        if series.count >= 2 {
            let startValue = value_at(from, series: series)
            let endValue = value_at(to, series: series)
            let interval = max(0, to.timeIntervalSince(from))
            if let startValue, let endValue, interval > 0 {
                let meters = endValue - startValue
                if meters > 0 {
                    result = RunningMath.speed_kmh(distance_meters: meters, seconds: interval)
                }
            }
        }
        return result
    }

    /// Moyenne de la puissance sur [from, to[ (nil si aucun échantillon).
    private static func average_power(_ from: Date, _ to: Date, samples: [MetricSample]) -> Double? {
        var sum = 0.0
        var count = 0
        for sample in samples {
            if sample.timestamp >= from && sample.timestamp < to {
                sum += sample.value
                count += 1
            }
        }
        var result: Double?
        if count > 0 {
            result = sum / Double(count)
        }
        return result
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
