import Foundation

/// Projection théorique de temps de course avec le modèle distance–durée de Riegel.
/// Ce résultat est une estimation mathématique, jamais une prédiction physiologique.
public enum RacePrediction {
    public struct Estimate: Identifiable, Sendable {
        public let targetMeters: Double
        public let seconds: TimeInterval
        public let sourceMeters: Double
        public let sourceSeconds: TimeInterval
        public var id: Double { targetMeters }
    }

    /// T₂ = T₁ × (D₂ / D₁)^exponent. L’exposant 1,06 suit la forme
    /// publiée du modèle de Riegel; l’extrapolation est limitée à ×4.
    public static func estimate(from records: [SessionRecords.StandardTime]) -> [Estimate] {
        let valid = records.filter { $0.distanceMeters.isFinite && $0.seconds.isFinite && $0.distanceMeters >= 3000 && $0.distanceMeters <= 21097.5 && $0.seconds > 0 }
            .sorted { $0.distanceMeters < $1.distanceMeters }
        let targets: [Double] = [5000, 10000, 21097.5, 42195]
        var result: [Estimate] = []
        for target in targets {
            // Une performance déjà observée sur la distance cible est plus
            // pertinente qu’une extrapolation depuis une distance plus courte.
            let hasActualResult = records.contains { $0.distanceMeters == target && !$0.isInterpolated && $0.seconds.isFinite && $0.seconds > 0 }
            if hasActualResult { continue }
            let sources = valid.filter { $0.distanceMeters < target && target / $0.distanceMeters <= 4 }
            if let source = sources.last {
                let seconds = source.seconds * pow(target / source.distanceMeters, 1.06)
                if seconds.isFinite && seconds > 0 {
                    result.append(Estimate(targetMeters: target, seconds: seconds,
                                           sourceMeters: source.distanceMeters, sourceSeconds: source.seconds))
                }
            }
        }
        return result
    }
}
