import Foundation

/// Traitement des échantillons HealthKit condensés et agrégés (IW-UI-01-C02).
///
/// HealthKit stocke certaines séries sous forme d'échantillons à durée
/// (endDate > startDate) : la valeur couvre alors un intervalle entier
/// (condensation par Apple quand le volume est trop important). Règles
/// documentées, pures et testables sur hôte :
/// - Un échantillon ponctuel (endDate == startDate) est conservé à sa date.
/// - Un échantillon intervalle est conservé à son début (valeur instantanée
///   couvrant l'intervalle) ; tout échantillon démarrant AVANT la fin de
///   l'intervalle déjà retenu est écarté (chevauchement, double comptage).
/// - Pour les compteurs d'intervalle (ex. stepCount : nombre de pas PAR
///   intervalle, jamais cumulés), la série cumulée est construite en somme
///   progressive placée à la FIN de chaque intervalle.
public enum SampleSeriesMath {

    /// Échantillon brut tel que lu dans HealthKit (début, fin, valeur).
    public struct RawIntervalSample: Sendable {
        public let start: Date
        public let end: Date
        public let value: Double

        public init(start: Date, end: Date, value: Double) {
            self.start = start
            self.end = end
            self.value = value
        }
    }

    /// Aplati une liste d'échantillons (ponctuels ou condensés) en série
    /// chronologique sans chevauchement. Les valeurs restent brutes.
    public static func flatten_intervals(_ samples: [RawIntervalSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        let sorted = samples.sorted { $0.start < $1.start }
        var coveredUntil: Date?
        for sample in sorted {
            // Un échantillon démarre avant la fin de l'intervalle déjà retenu :
            // il est couvert (double comptage) et est écarté.
            if let coveredUntil, sample.start < coveredUntil {
                continue
            }
            let end = max(sample.start, sample.end)
            result.append(MetricSample(timestamp: sample.start, value: sample.value))
            coveredUntil = end
        }
        return result
    }

    /// Construit la série CUMULÉE d'un compteur d'intervalle (stepCount) :
    /// chaque échantillon apporte `value` unités sur [start, end] ; le cumul
    /// est placé à la fin de l'intervalle (les pas sont comptés pendant qu'il dure).
    /// Les chevauchements sont écartés comme dans `flatten_intervals`.
    public static func cumulative_count_series(_ samples: [RawIntervalSample], includeInitialZero: Bool = false) -> [MetricSample] {
        var result: [MetricSample] = []
        let sorted = samples.sorted { $0.start < $1.start }
        var cumulative = 0.0
        var coveredUntil: Date?
        for sample in sorted {
            if let coveredUntil, sample.start < coveredUntil {
                continue
            }
            guard sample.value.isFinite, sample.value >= 0, sample.end >= sample.start else { continue }
            if includeInitialZero && result.isEmpty && sample.end > sample.start {
                // L’intervalle réellement fourni délimite le début du premier incrément.
                result.append(MetricSample(timestamp: sample.start, value: 0))
            }
            let end = sample.end
            cumulative += sample.value
            result.append(MetricSample(timestamp: end, value: cumulative))
            coveredUntil = end
        }
        return result
    }

    /// Construit la série CUMULÉE d'un compteur d'intervalle, réconciliée avec
    /// le total déclaré par la source (statistique du HKWorkout) :
    /// - si la dernière valeur BRUTE est déjà proche du total déclaré
    ///   (±25 % ou 50 m, le plus grand des deux), la source stocke des valeurs
    ///   cumulées : la série brute est conservée telle quelle (placée en fin
    ///   d'intervalle, chevauchements écartés) ;
    /// - sinon les échantillons sont des INCRÉMENTS d'intervalle : somme
    ///   progressive placée à la fin de chaque intervalle ;
    /// - sans total déclaré : somme progressive (comportement par défaut).
    public static func cumulative_series_reconciled(_ samples: [RawIntervalSample], declaredTotal: Double?) -> [MetricSample] {
        let increments = cumulative_count_series(samples)
        let valid = samples.filter { $0.value.isFinite && $0.value >= 0 && $0.end >= $0.start }
            .sorted { $0.start < $1.start }
        var cumulative: [MetricSample] = []
        var coveredUntil: Date?
        for sample in valid {
            if let coveredUntil, sample.start < coveredUntil { continue }
            cumulative.append(MetricSample(timestamp: sample.end, value: sample.value))
            coveredUntil = sample.end
        }
        if let declaredTotal, declaredTotal.isFinite, declaredTotal > 0,
           let last = cumulative.last, let sum = increments.last,
           zip(cumulative, cumulative.dropFirst()).allSatisfy({ $0.0.value <= $0.1.value }) {
            let tolerance = max(50, declaredTotal * 0.25)
            let cumulativeError = abs(last.value - declaredTotal)
            let incrementError = abs(sum.value - declaredTotal)
            if cumulativeError <= tolerance && cumulativeError < incrementError {
                return cumulative
            }
        }
        return increments
    }

    /// Cadence (pas/min) dérivée d'une série de pas CUMULÉS : sur chaque intervalle,
    /// Δpas / Δt × 60, horodatée en fin d'intervalle. Calcul documenté, jamais une
    /// mesure directe ; les intervalles sans progression de pas (pauses) sont écartés.
    /// Conservée pour rétrocompatibilité ; la dérivation au graphique utilise
    /// `cadence_series_windowed` (fenêtres fixes, sans pic artificiel).
    public static func cadence_series_from_cumulative_steps(_ steps: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        let sorted = steps.sorted { $0.timestamp < $1.timestamp }
        if sorted.count >= 2 {
            for index in 1..<sorted.count {
                let previous = sorted[index - 1]
                let current = sorted[index]
                let deltaSteps = current.value - previous.value
                let deltaSeconds = current.timestamp.timeIntervalSince(previous.timestamp)
                if deltaSteps > 0, deltaSeconds > 0 {
                    let spm = deltaSteps / deltaSeconds * 60.0
                    result.append(MetricSample(timestamp: current.timestamp, value: spm))
                }
            }
        }
        return result
    }

    /// Cadence (pas/min) par FENÊTRES TEMPORELLES FIXES depuis une série de pas
    /// CUMULÉS (IW-UI-01-C04 §8) : sur chaque fenêtre complète de `windowSeconds`
    /// (alignée sur le début de séance), le nombre de pas comptés dans la fenêtre
    /// est la cadence de celle-ci. Règles anti-artefacts :
    /// - jamais de division par un intervalle court ou irrégulier (seules des
    ///   fenêtres complètes et égales produisent un échantillon) ;
    /// - les pas sont interpolés linéairement entre deux valeurs cumulées
    ///   consécutives (approximation documentée : pas répartis uniformément sur
    ///   l'intervalle) — aucun pic artificiel quand la source condense la série
    ///   en quelques échantillons espacés ;
    /// - fenêtre sans pas (pause, trou de mesure) : aucun échantillon → la courbe
    ///   s'interrompt, jamais un zéro ni un pic inventé ;
    /// - doublons d'horodatage et recules du compteur normalisés avant calcul.
    public static func cadence_series_windowed(_ steps: [MetricSample], sessionStart: Date, windowSeconds: Double = 60, pauses: [PauseInterval] = []) -> [MetricSample] {
        var result: [MetricSample] = []
        if windowSeconds.isFinite && windowSeconds >= 1 {
            let anchors = cumulative_anchors(steps: steps, sessionStart: sessionStart)
            if anchors.count >= 2 {
                let lastAnchor = anchors[anchors.count - 1].timestamp
                // Les trous sont relevés une fois, pas à chaque fenêtre.
                let gaps = zip(anchors, anchors.dropFirst()).filter { $0.1.timestamp.timeIntervalSince($0.0.timestamp) > 90 }
                var windowEnd = sessionStart.addingTimeInterval(windowSeconds)
                while windowEnd <= lastAnchor {
                    let windowStart = windowEnd.addingTimeInterval(-windowSeconds)
                    if RunningMath.paused_duration(start: windowStart, end: windowEnd, pauses: pauses) > 0 {
                        windowEnd = windowEnd.addingTimeInterval(windowSeconds)
                        continue
                    }
                    // Une fenêtre traversant un trou ne représente pas une cadence mesurée.
                    let hasGap = gaps.contains { $0.1.timestamp > windowStart && $0.0.timestamp < windowEnd }
                    if hasGap {
                        windowEnd = windowEnd.addingTimeInterval(windowSeconds)
                        continue
                    }
                    let stepsInWindow = interpolated_cumulative(at: windowEnd, anchors: anchors) - interpolated_cumulative(at: windowStart, anchors: anchors)
                    if stepsInWindow > 0 {
                        let spm = stepsInWindow * 60.0 / windowSeconds
                        if spm.isFinite, spm <= 300 {
                            result.append(MetricSample(timestamp: windowEnd, value: spm))
                        }
                    }
                    windowEnd = windowEnd.addingTimeInterval(windowSeconds)
                }
            }
        }
        return result
    }

    /// Ancre implicite (début de séance, compteur à 0) + échantillons
    /// normalisés situés après le début de séance.
    private static func cumulative_anchors(steps: [MetricSample], sessionStart: Date) -> [(timestamp: Date, value: Double)] {
        let normalized = normalize_cumulative_steps(steps)
        guard let first = normalized.first else {
            return []
        }
        // Compteur déjà non nul à l'instant T0 : il tourne depuis avant la
        // séance (compteur absolu) — seul le débit de la séance est mesurable ;
        // on rebase sur la première valeur pour éviter un pic artificiel dans
        // la première fenêtre (ex. compteur de pas du jour hérité).
        var baseline = 0.0
        if first.timestamp.timeIntervalSince(sessionStart) <= 5 && first.value > 0 {
            baseline = first.value
        }
        var result: [(timestamp: Date, value: Double)] = []
        if baseline == 0 && first.timestamp <= sessionStart {
            result.append((sessionStart, 0))
        }
        for sample in normalized {
            let coveredByInitialAnchor = baseline == 0 && sample.timestamp <= sessionStart
            if coveredByInitialAnchor {
                // Instant déjà couvert par l'ancrage initial (sessionStart, 0).
            } else {
                result.append((sample.timestamp, max(0, sample.value - baseline)))
            }
        }
        return result
    }

    /// Valeur du compteur cumulé à l'instant `date` : interpolation linéaire
    /// par morceaux entre ancrages (valeur initiale avant, valeur finale après).
    private static func interpolated_cumulative(at date: Date, anchors: [(timestamp: Date, value: Double)]) -> Double {
        var result = anchors.first!.value
        if date <= anchors.first!.timestamp {
            return result
        }
        if date >= anchors.last!.timestamp {
            result = anchors.last!.value
        } else {
            // Première ancre à partir de `date`, par dichotomie : les ancres sont triées.
            var low = 1, high = anchors.count - 1
            while low < high {
                let middle = (low + high) / 2
                if anchors[middle].timestamp >= date { high = middle } else { low = middle + 1 }
            }
            let lower = anchors[low - 1], upper = anchors[low]
            let span = upper.timestamp.timeIntervalSince(lower.timestamp)
            result = span > 0 ? lower.value + (upper.value - lower.value) * date.timeIntervalSince(lower.timestamp) / span : upper.value
        }
        return result
    }

    /// Normalise une série de pas cumulés : tri chronologique, doublons
    /// d'horodatage conservés sur leur dernière valeur, compteur rendu
    /// non décroissant (recule = source concurrente ou re-déclaration).
    public static func normalize_cumulative_steps(_ steps: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        let sorted = steps.filter { $0.value.isFinite && $0.value >= 0 }.sorted { $0.timestamp < $1.timestamp }
        var highestValue = 0.0
        for sample in sorted {
            let clamped = max(sample.value, highestValue)
            if let last = result.last {
                if last.timestamp == sample.timestamp {
                    result[result.count - 1] = MetricSample(timestamp: sample.timestamp, value: clamped)
                } else {
                    result.append(MetricSample(timestamp: sample.timestamp, value: clamped))
                }
            } else {
                result.append(MetricSample(timestamp: sample.timestamp, value: clamped))
            }
            highestValue = clamped
        }
        return result
    }

    /// Décime une série à au plus `targetCount` points (pas constant) ;
    /// le dernier point est toujours conservé. La donnée brute n'est pas altérée.
    public static func downsample(_ samples: [MetricSample], targetCount: Int) -> [MetricSample] {
        guard targetCount > 0 else { return [] }
        guard samples.count > targetCount else { return samples }
        guard targetCount > 1 else { return samples.last.map { [$0] } ?? [] }
        let lastIndex = samples.count - 1
        return (0..<targetCount).map { offset in
            let index = Int((Double(offset) * Double(lastIndex) / Double(targetCount - 1)).rounded())
            return samples[index]
        }
    }
}
