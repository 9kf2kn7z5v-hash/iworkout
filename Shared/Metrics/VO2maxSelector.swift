import Foundation

/// Sélection d'un VO2max effectivement enregistré dans HealthKit (IW-01-C03) :
/// seuls les échantillons dans la fenêtre autour de l'instant de référence sont
/// considérés, le plus proche gagne. Aucune estimation n'est produite ici.
public enum VO2maxSelector {

    /// Fenêtre par défaut autour de la fin de l'effort (secondes),
    /// identique à la lecture iPhone des activités importées.
    public static let defaultWindowSeconds: TimeInterval = 120

    /// Échantillon de VO2max enregistré (valeur + date de mesure réelle).
    public struct Sample: Hashable, Sendable {
        public let date: Date
        public let valueMlPerKgMin: Double

        public init(date: Date, valueMlPerKgMin: Double) {
            self.date = date
            self.valueMlPerKgMin = valueMlPerKgMin
        }
    }

    /// L'échantillon le plus proche de `reference` dans ±`windowSeconds` (nil si aucun).
    public static func select(
        samples: [Sample],
        reference: Date,
        windowSeconds: TimeInterval = defaultWindowSeconds
    ) -> Sample? {
        var best: Sample?
        var bestDelta: TimeInterval?
        for sample in samples {
            let delta = abs(sample.date.timeIntervalSince(reference))
            if sample.valueMlPerKgMin.isFinite, sample.valueMlPerKgMin > 0, delta <= windowSeconds {
                var shouldReplace = true
                if let currentBest = bestDelta {
                    shouldReplace = delta < currentBest
                }
                if shouldReplace {
                    best = sample
                    bestDelta = delta
                }
            }
        }
        return best
    }
}
