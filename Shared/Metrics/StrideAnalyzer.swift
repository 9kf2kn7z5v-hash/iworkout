import Foundation

/// Analyse de la foulée : pas, foulées, longueur de pas et relation cadence/allure.
///
/// Conventions documentées :
/// - Un PAS = un appui d'un pied. La cadence Apple/iWorkout est en PAS par minute.
/// - Une FOULÉE complète = cycle entre deux appuis du même pied = 2 pas.
/// - `runningStrideLength` (HealthKit) est utilisé comme longueur d'UN pas (appui) ;
///   la foulée complète vaut donc 2 × longueur de pas.
/// - Le nombre de pas est calculé depuis la distance et la longueur de pas
///   (pas de type natif « nombre de pas » pendant la course dans HealthKit).
public enum StrideAnalyzer {

    /// v2 : repli « pas par intégration de la cadence » quand aucune longueur de pas
    /// n'est enregistrée (séances antérieures au schéma v2).
    public static let formulaVersion = 3

    /// Rapport de foulée.
    public struct Report: Codable, Hashable, Sendable {
        /// Nombre total de pas (calculé : distance / longueur de pas moyenne).
        public let totalSteps: Double?
        /// Nombre total de foulées complètes (totalSteps / 2).
        public let totalStrides: Double?
        /// Longueur moyenne d'un pas, en mètres.
        public let avgStepLengthM: Double?
        /// Longueur moyenne d'une foulée complète, en mètres (2 × pas).
        public let avgStrideLengthM: Double?
        /// Cadence moyenne en pas/min.
        public let avgCadenceSpm: Double?
        /// Cadence maximale exploitable en pas/min (max des échantillons).
        public let maxCadenceSpm: Double?
        /// Cadence minimale exploitable en pas/min (min des échantillons > 0).
        public let minCadenceSpm: Double?
        /// Points (allure s/km, cadence spm) par kilomètre parcouru, pour le graphique.
        public let paceCadencePoints: [PaceCadencePoint]
        public let trace: MetricTrace

        public init(
            totalSteps: Double?,
            totalStrides: Double?,
            avgStepLengthM: Double?,
            avgStrideLengthM: Double?,
            avgCadenceSpm: Double?,
            maxCadenceSpm: Double?,
            minCadenceSpm: Double?,
            paceCadencePoints: [PaceCadencePoint],
            trace: MetricTrace
        ) {
            self.totalSteps = totalSteps
            self.totalStrides = totalStrides
            self.avgStepLengthM = avgStepLengthM
            self.avgStrideLengthM = avgStrideLengthM
            self.avgCadenceSpm = avgCadenceSpm
            self.maxCadenceSpm = maxCadenceSpm
            self.minCadenceSpm = minCadenceSpm
            self.paceCadencePoints = paceCadencePoints
            self.trace = trace
        }
    }

    /// Point de la relation allure/cadence sur un kilomètre.
    public struct PaceCadencePoint: Codable, Hashable, Sendable {
        public let kilometerIndex: Int
        public let paceSecPerKm: Double?
        public let cadenceSpm: Double?

        public init(kilometerIndex: Int, paceSecPerKm: Double?, cadenceSpm: Double?) {
            self.kilometerIndex = kilometerIndex
            self.paceSecPerKm = paceSecPerKm
            self.cadenceSpm = cadenceSpm
        }
    }

    /// Données nécessaires.
    public struct Input: Sendable {
        public let distanceMeters: Double
        public let activeDuration: TimeInterval
        public let cadenceSamples: [MetricSample]
        /// Longueurs de pas observées (m), une par échantillon système.
        public let stepLengthSamples: [MetricSample]
        /// Splits kilométriques déjà calculés (pour la relation allure/cadence par km).
        public let kilometerSplits: [SessionSplit]
        public let measuredSteps: Double?
        public let pauses: [PauseInterval]

        public init(
            distanceMeters: Double,
            activeDuration: TimeInterval,
            cadenceSamples: [MetricSample],
            stepLengthSamples: [MetricSample],
            kilometerSplits: [SessionSplit],
            measuredSteps: Double? = nil,
            pauses: [PauseInterval] = []
        ) {
            self.distanceMeters = distanceMeters
            self.activeDuration = activeDuration
            self.cadenceSamples = cadenceSamples
            self.stepLengthSamples = stepLengthSamples
            self.kilometerSplits = kilometerSplits
            self.measuredSteps = measuredSteps
            self.pauses = pauses
        }
    }

    /// Calcule le rapport ; les champs sans source restent nil (jamais inventés).
    public static func compute(_ input: Input) -> Report {
        var totalSteps: Double?
        var avgStepLength: Double?
        var stepsFromCadence = false
        var coveredSeconds: TimeInterval?
        if input.distanceMeters.isFinite, input.distanceMeters > 0 {
            // Longueur de pas moyenne = moyenne des longueurs observées (source capteur).
            let lengths = input.stepLengthSamples.map { $0.value }.filter { $0.isFinite && $0 > 0 }
            if let meanLength = RunningMath.mean(lengths), meanLength > 0 {
                avgStepLength = meanLength
                totalSteps = input.distanceMeters / meanLength
            } else if input.cadenceSamples.count >= 2 {
                // Aucune longueur de pas enregistrée (séance antérieure au schéma v2) :
                // estimation par intégration temporelle de la cadence (pas/min × Δt / 60).
                let estimate = steps_from_cadence(input.cadenceSamples, pauses: input.pauses)
                coveredSeconds = estimate.covered
                if input.activeDuration.isFinite, input.activeDuration > 0,
                   estimate.covered >= input.activeDuration * 0.8, let estimated = estimate.steps {
                    totalSteps = estimated
                    stepsFromCadence = true
                }
            }
        }
        let measured = input.measuredSteps.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        if let measured {
            totalSteps = measured
            stepsFromCadence = false
            coveredSeconds = nil
            if measured > 0, input.distanceMeters.isFinite, input.distanceMeters > 0, avgStepLength == nil {
                avgStepLength = input.distanceMeters / measured
            }
        }
        var totalStrides: Double?
        if let totalSteps {
            totalStrides = totalSteps / 2.0
        }
        var avgStrideLength: Double?
        if let avgStepLength {
            avgStrideLength = avgStepLength * 2.0
        }
        let cadences = input.cadenceSamples.map { $0.value }.filter { $0.isFinite && $0 > 0 }
        let avgCadence = RunningMath.mean(cadences)
        let maxCadence = cadences.max()
        let positiveCadences = cadences.filter { $0 >= 60 }
        let minCadence = positiveCadences.min()
        let points = pace_cadence_points(input: input)
        let hasData = totalSteps != nil || cadences.count > 0
        let reliability: MetricReliability
        if hasData {
            if measured != nil, let avgStepLength, avgStepLength >= 0.4 && avgStepLength <= 1.5 {
                reliability = .high
            } else {
                reliability = .medium
            }
        } else {
            reliability = .none
        }
        var limitations = "Pas calculés depuis runningStrideLength + distance ; cadence en PAS/min."
        if measured == nil, !stepsFromCadence, let coveredSeconds {
            limitations = "Pas non estimés : couverture cadence insuffisante (\(Formatters.number_string(coveredSeconds, decimals: 0)) s observées)."
        } else if measured != nil {
            limitations = "Nombre de pas fourni par HealthKit ; cadence et foulée dérivées des données disponibles."
        } else if stepsFromCadence {
            limitations = "Pas estimés par intégration temporelle de la cadence (aucune longueur de pas enregistrée) ; cadence en PAS/min."
        }
        let trace = MetricTrace(
            source: .calculated,
            reliability: reliability,
            sampleCount: input.cadenceSamples.count,
            coveredSeconds: coveredSeconds,
            formulaVersion: Self.formulaVersion,
            limitations: limitations
        )
        return Report(
            totalSteps: totalSteps,
            totalStrides: totalStrides,
            avgStepLengthM: avgStepLength,
            avgStrideLengthM: avgStrideLength,
            avgCadenceSpm: avgCadence,
            maxCadenceSpm: maxCadence,
            minCadenceSpm: minCadence,
            paceCadencePoints: points,
            trace: trace
        )
    }

    /// Nombre de pas estimé par intégration temporelle de la cadence :
    /// entre deux échantillons consécutifs, pas ≈ cadence moyenne × Δt / 60.
    private static func steps_from_cadence(_ cadences: [MetricSample], pauses: [PauseInterval]) -> (steps: Double?, covered: TimeInterval) {
        let ordered = cadences.filter { $0.timestamp.timeIntervalSinceReferenceDate.isFinite }.sorted { $0.timestamp < $1.timestamp }
        var total = 0.0
        var covered = 0.0
        for (previous, current) in zip(ordered, ordered.dropFirst()) {
            let interval = current.timestamp.timeIntervalSince(previous.timestamp)
            // Fenêtre de 60 s pour les cadences importées ; aucun pont au-delà.
            guard interval > 0, interval <= 60, previous.value.isFinite, current.value.isFinite,
                  previous.value >= 0, current.value >= 0 else { continue }
            let active = RunningMath.active_duration(start: previous.timestamp, end: current.timestamp, pauses: pauses)
            if active > 0 {
                total += (previous.value + current.value) / 2 * active / 60
                covered += active
            }
        }
        return (covered > 0 && total.isFinite ? total : nil, covered)
    }

    /// Relation allure/cadence par kilomètre (allure du km, cadence moyenne du km).
    private static func pace_cadence_points(input: Input) -> [PaceCadencePoint] {
        var result: [PaceCadencePoint] = []
        for split in input.kilometerSplits {
            let point = PaceCadencePoint(
                kilometerIndex: split.index,
                paceSecPerKm: split.paceSecPerKm,
                cadenceSpm: split.avgCadence
            )
            result.append(point)
        }
        return result
    }
}
