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
            .sorted { $0.distanceMeters == $1.distanceMeters ? $0.seconds > $1.seconds : $0.distanceMeters < $1.distanceMeters }
        let targets: [Double] = [5000, 10000, 21097.5, 42195]
        var result: [Estimate] = []
        for target in targets {
            // Une performance déjà observée sur la distance cible est plus
            // pertinente qu’une extrapolation depuis une distance plus courte.
            let hasActualResult = records.contains { $0.distanceMeters == target && $0.seconds.isFinite && $0.seconds > 0 }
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

extension RacePrediction {
    /// Indicateur descriptif. La fourchette est la dispersion observée, jamais
    /// un intervalle statistique ni une probabilité de réussite.
    public struct Outlook: Identifiable, Sendable {
        public let target: Double
        public let record: RunningEffort?
        public let current: TimeInterval
        public let projected: TimeInterval
        public let potential: TimeInterval
        public let potentialSource: RunningEffort
        public let references: [RunningEffort]
        public let range: ClosedRange<TimeInterval>?
        public let exponent: Double
        public let personalized: Bool
        public let confidence: String
        public var id: Double { target }
        public var direct: Bool { references.first?.meters == target }
    }

    public static let horizonDays = 90

    /// Ajuster une loi de puissance aux meilleures compétitions sur au moins
    /// trois distances distinctes. Les segments imbriqués d'une seule sortie
    /// ne permettent pas d'identifier un profil d'endurance personnel.
    private static func fittedExponent(_ results: [RunningEffort]) -> Double? {
        var longest: [UUID: RunningEffort] = [:]
        for effort in results where effort.intent == .race {
            if let other = longest[effort.sessionID], other.meters >= effort.meters { continue }
            longest[effort.sessionID] = effort
        }
        let best = Dictionary(grouping: longest.values, by: \.meters)
            .compactMap { $0.value.min { $0.seconds < $1.seconds } }
            .sorted { $0.meters < $1.meters }
        guard best.count >= 3, let first = best.first, let last = best.last,
              last.meters >= first.meters * 2 else { return nil }
        let x = best.map { log($0.meters / first.meters) }
        let y = best.map { log($0.seconds / first.seconds) }
        let meanX = x.reduce(0,+) / Double(x.count)
        let meanY = y.reduce(0,+) / Double(y.count)
        var variance = 0.0, covariance = 0.0
        for index in x.indices {
            variance += pow(x[index] - meanX, 2)
            covariance += (x[index] - meanX) * (y[index] - meanY)
        }
        let fit = covariance / variance
        return (1.0...1.2).contains(fit) ? fit : nil
    }

    public static func outlooks(from efforts: [RunningEffort], now: Date) -> [Outlook] {
        let eligible = efforts.filter { $0.target.isDistance && $0.end <= now &&
            (3_000...42_195).contains($0.meters) && $0.seconds.isFinite && $0.seconds > 0 }
        let recent = eligible.filter { now.timeIntervalSince($0.sessionDate) <= Double(horizonDays) * 86_400 }
        let fitted = fittedExponent(recent)
        let exponent = fitted ?? 1.06
        let targets: [Double] = [5_000, 10_000, 15_000, 21_097.5, 42_195]
        return targets.compactMap { target in
            let record = eligible.filter { $0.meters == target }.min { $0.seconds < $1.seconds }
            // Priorité absolue aux efforts courus à la distance cible dans la
            // fenêtre. Une performance plus ancienne reste visible séparément.
            let applicable = recent.filter { $0.meters <= target && target <= 4 * $0.meters }
            guard let source = applicable.map(\.meters).max() else { return nil }
            let candidates = applicable.filter { $0.meters == source }
            let races = candidates.filter { $0.intent == .race }
            var seen = Set<UUID>()
            let chosen = (races.isEmpty ? candidates : races).sorted {
                $0.seconds == $1.seconds ? $0.sessionDate > $1.sessionDate : $0.seconds < $1.seconds
            }.filter { seen.insert($0.sessionID).inserted }
            let references = Array(chosen.prefix(3))
            func equivalent(_ run: RunningEffort) -> Double {
                run.seconds * pow(target / run.meters, exponent)
            }
            guard let best = references.first, let last = references.last,
                  let potential = applicable.min(by: { equivalent($0) < equivalent($1) }) else { return nil }
            let current = equivalent(best)
            let slowest = equivalent(last)
            // Moyenne pondérée, poids divisé par deux après 45 jours.
            var sum = 0.0, weights = 0.0
            for reference in references {
                let weight = pow(0.5, now.timeIntervalSince(reference.sessionDate) / (45 * 86_400))
                sum += weight * equivalent(reference)
                weights += weight
            }
            let projected = references.count == 1 ? current : sum / weights
            guard projected.isFinite && projected > 0 else { return nil }
            let reliable = references.count >= 2 && slowest <= current * 1.05 &&
                references.allSatisfy { $0.source != .summary } && target / source <= 2
            let confidence = reliable && target == source && races.count >= 3 ? tr("Élevée") : reliable ? tr("Modérée") : tr("Faible")
            return Outlook(target: target, record: record, current: current, projected: projected,
                           potential: equivalent(potential), potentialSource: potential,
                           references: references, range: references.count > 1 ? current...slowest : nil,
                           exponent: exponent, personalized: fitted != nil, confidence: confidence)
        }
    }
}
