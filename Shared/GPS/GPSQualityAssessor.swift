import Foundation

/// Évaluation de la qualité du suivi GPS d'une séance, à partir des points validés.
/// Seuil documenté : le niveau reflète la précision médiane et la plus longue coupure,
/// pas la précision réelle du parcours.
public enum GPSQualityAssessor {

    public static func assess(
        points: [GPSSample],
        rejectedCount: Int,
        gaps: [TimeInterval]
    ) -> GPSQualityReport {
        let accuracies = points.map { $0.horizontalAccuracy }.filter { $0.isFinite && $0 > 0 }
        let mean = RunningMath.mean(accuracies)
        let median = RunningMath.median(accuracies)
        let worst = accuracies.max()
        let longestGap = gaps.max()

        let report = GPSQualityReport(
            validPointCount: points.count,
            rejectedPointCount: rejectedCount,
            meanAccuracy: mean,
            medianAccuracy: median,
            worstAccuracy: worst,
            interruptionCount: gaps.count,
            longestGapSeconds: longestGap,
            level: level(medianAccuracy: median, longestGap: longestGap)
        )
        return report
    }

    /// Niveau : médiane ≤ 10 m et coupure < 10 s → excellente ;
    /// médiane ≤ 20 m et coupure < 30 s → bonne ; médiane ≤ 30 m → moyenne ; sinon faible.
    private static func level(medianAccuracy: Double?, longestGap: TimeInterval?) -> GPSQualityLevel {
        var result: GPSQualityLevel = .poor
        if let medianAccuracy {
            let gap = longestGap ?? 0
            if medianAccuracy <= 10 && gap < 10 {
                result = .excellent
            } else if medianAccuracy <= 20 && gap < 30 {
                result = .good
            } else if medianAccuracy <= 30 {
                result = .fair
            }
        }
        return result
    }
}
