import Foundation

/// Estimation de la charge cardiovasculaire : TRIMP de Banister.
///
/// Formule documentée (par intervalle entre deux échantillons de FC consécutifs) :
///   HRR = (FC − FC_repos) / (FC_max − FC_repos)
///   Homme  : TRIMP_i = durée_min × HRR × 0.64 × exp(1.92 × HRR)
///   Femme  : TRIMP_i = durée_min × HRR × 0.60 × exp(1.67 × HRR)
/// Le TRIMP total est la somme des contributions ; il est pondéré par la durée réelle
/// de chaque intervalle (jamais une simple FC moyenne).
///
/// C'est une ESTIMATION de charge, pas une valeur médicale.
public enum TrimpCalculator {

    public static let formulaVersion = 2

    /// Sexe utilisé pour la constante de la formule de Banister.
    public enum Gender: String, Codable, CaseIterable, Sendable {
        case male
        case female
    }

    /// Bornes physiologiques plausibles de la FC (bpm) ; en dehors, l'échantillon est rejeté.
    public static let minPhysiologicalBpm = 40.0
    public static let maxPhysiologicalBpm = 230.0
    /// Durée maximale d'un intervalle exploitable (secondes) : au-delà, la FC est considérée manquante.
    public static let maxIntervalSeconds: TimeInterval = 60
    /// Nombre minimal d'intervalles valides pour produire un résultat.
    public static let minValidIntervals = 30
    /// Écart minimal FC_max − FC_repos pour que la formule soit exploitable.
    public static let minHrRangeBpm = 20.0

    /// Rapport de charge.
    public struct Report: Codable, Hashable, Sendable {
        public let totalTrimp: Double
        /// TRIMP / kilomètre (nil si distance nulle).
        public let trimpPerKm: Double?
        /// TRIMP / minute active.
        public let trimpPerMinute: Double?
        /// TRIMP attribué à chaque zone (clé = index de zone), selon la FC de l'intervalle.
        public let trimpByZone: [Int: Double]
        public let validIntervalCount: Int
        public let rejectedSampleCount: Int
        public let gender: Gender
        public let trace: MetricTrace

        public init(
            totalTrimp: Double,
            trimpPerKm: Double?,
            trimpPerMinute: Double?,
            trimpByZone: [Int: Double],
            validIntervalCount: Int,
            rejectedSampleCount: Int,
            gender: Gender,
            trace: MetricTrace
        ) {
            self.totalTrimp = totalTrimp
            self.trimpPerKm = trimpPerKm
            self.trimpPerMinute = trimpPerMinute
            self.trimpByZone = trimpByZone
            self.validIntervalCount = validIntervalCount
            self.rejectedSampleCount = rejectedSampleCount
            self.gender = gender
            self.trace = trace
        }
    }

    /// Données nécessaires.
    public struct Input: Sendable {
        public let heartRateSamples: [MetricSample]
        public let zones: HeartRateZones
        public let restingHeartRateBpm: Double
        public let maxHeartRateBpm: Double
        public let gender: Gender
        public let activeDuration: TimeInterval
        public let distanceMeters: Double
        public let pauses: [PauseInterval]
        public let startDate: Date?
        public let endDate: Date?

        public init(
            heartRateSamples: [MetricSample],
            zones: HeartRateZones,
            restingHeartRateBpm: Double,
            maxHeartRateBpm: Double,
            gender: Gender,
            activeDuration: TimeInterval,
            distanceMeters: Double,
            pauses: [PauseInterval] = [],
            startDate: Date? = nil,
            endDate: Date? = nil
        ) {
            self.heartRateSamples = heartRateSamples
            self.zones = zones
            self.restingHeartRateBpm = restingHeartRateBpm
            self.maxHeartRateBpm = maxHeartRateBpm
            self.gender = gender
            self.activeDuration = activeDuration
            self.distanceMeters = distanceMeters
            self.pauses = pauses
            self.startDate = startDate
            self.endDate = endDate
        }
    }

    /// Calcule le TRIMP ; renvoie nil si les données sont insuffisantes ou incohérentes.
    public static func compute(_ input: Input) -> Report? {
        var result: Report?
        let hrRange = input.maxHeartRateBpm - input.restingHeartRateBpm
        if hrRange.isFinite && hrRange >= minHrRangeBpm {
            let sorted = input.heartRateSamples.sorted { $0.timestamp < $1.timestamp }
            var total = 0.0
            var byZone: [Int: Double] = [:]
            var validCount = 0
            var coveredSeconds: TimeInterval = 0
            var rejectedCount = 0
            // Au moins deux échantillons pour former un intervalle (série vide → nil).
            if sorted.count >= 2 {
            for index in 0..<(sorted.count - 1) {
                let current = sorted[index]
                let next = sorted[index + 1]
                let interval = next.timestamp.timeIntervalSince(current.timestamp)
                // Un intervalle est exploitable s'il est cohérent (0 < durée ≤ 60 s)
                // et si la FC est physiologique et au-dessus du repos.
                let isCoherentInterval = interval > 0 && interval <= maxIntervalSeconds
                let isPhysiological = current.value >= minPhysiologicalBpm
                    && current.value <= maxPhysiologicalBpm
                    && current.value > input.restingHeartRateBpm
                if isCoherentInterval && isPhysiological {
                    let hrr = (current.value - input.restingHeartRateBpm) / hrRange
                    let start = max(current.timestamp, input.startDate ?? current.timestamp)
                    let end = min(next.timestamp, input.endDate ?? next.timestamp)
                    let seconds = RunningMath.active_duration(start: start, end: end, pauses: input.pauses)
                    if seconds <= 0 { continue }
                    coveredSeconds += seconds
                    let minutes = seconds / 60.0
                    let contribution = banister_contribution(minutes: minutes, hrr: hrr, gender: input.gender)
                    total += contribution
                    validCount += 1
                    let zoneIndex = input.zones.zone_index(for_bpm: current.value)
                    byZone[zoneIndex, default: 0] += contribution
                } else {
                    rejectedCount += 1
                }
            }
            }
            if validCount >= minValidIntervals {
                var perKm: Double?
                if input.distanceMeters > 0 {
                    perKm = total / (input.distanceMeters / 1000.0)
                }
                var perMinute: Double?
                if input.activeDuration > 0 {
                    perMinute = total / (input.activeDuration / 60.0)
                }
                let observedFraction = input.activeDuration > 0 ? coveredSeconds / input.activeDuration : 0
                let reliability: MetricReliability = observedFraction < 0.8 ? .low : Self.reliability(validCount: validCount, rejectedCount: rejectedCount)
                let trace = MetricTrace(
                    source: .calculated,
                    reliability: reliability,
                    sampleCount: validCount,
                    coveredSeconds: coveredSeconds,
                    formulaVersion: Self.formulaVersion,
                    limitations: "Estimation de charge (Banister), pas une valeur médicale."
                )
                result = Report(
                    totalTrimp: total,
                    trimpPerKm: perKm,
                    trimpPerMinute: perMinute,
                    trimpByZone: byZone,
                    validIntervalCount: validCount,
                    rejectedSampleCount: rejectedCount,
                    gender: input.gender,
                    trace: trace
                )
            }
        }
        return result
    }

    /// Contribution de Banister pour un intervalle.
    /// HRR ≤ 0 → contribution nulle ; HRR bornée à 1.5 pour éviter les valeurs aberrantes.
    public static func banister_contribution(minutes: Double, hrr: Double, gender: Gender) -> Double {
        var result = 0.0
        if hrr > 0 && minutes > 0 {
            let boundedHrr = min(hrr, 1.5)
            let coefficientA: Double
            let coefficientB: Double
            if gender == .male {
                coefficientA = 0.64
                coefficientB = 1.92
            } else {
                coefficientA = 0.60
                coefficientB = 1.67
            }
            result = minutes * boundedHrr * coefficientA * exp(coefficientB * boundedHrr)
        }
        return result
    }

    private static func reliability(validCount: Int, rejectedCount: Int) -> MetricReliability {
        var result: MetricReliability = .medium
        let total = validCount + rejectedCount
        if total > 0 {
            let fraction = Double(validCount) / Double(total)
            if fraction >= 0.95 && validCount >= 120 {
                result = .high
            } else if fraction < 0.8 {
                result = .low
            }
        }
        return result
    }
}
