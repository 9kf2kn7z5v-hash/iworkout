import Foundation

/// Statistiques globales agrégées sur l'ensemble des séances persistées.
public struct FleetStats: Sendable {
    public let sessionCount: Int
    public let totalDistanceMeters: Double
    public let totalActiveSeconds: TimeInterval
    /// Allure globale = distance totale / temps actif total (nil si distance nulle).
    public let overallAvgPaceSecPerKm: Double?
    public let longestDistanceMeters: Double
    /// Date de début de la séance la plus longue (nil si aucune séance).
    public let longestDistanceDate: Date?
    /// Moyenne simple des FC moyennes des séances qui en ont une.
    public let avgHeartRateBpm: Double?
    /// Somme des calories actives des séances qui en ont (nil si aucune donnée).
    public let totalCaloriesKcal: Double?

    public init(
        sessionCount: Int,
        totalDistanceMeters: Double,
        totalActiveSeconds: TimeInterval,
        overallAvgPaceSecPerKm: Double?,
        longestDistanceMeters: Double,
        longestDistanceDate: Date?,
        avgHeartRateBpm: Double?,
        totalCaloriesKcal: Double?
    ) {
        self.sessionCount = sessionCount
        self.totalDistanceMeters = totalDistanceMeters
        self.totalActiveSeconds = totalActiveSeconds
        self.overallAvgPaceSecPerKm = overallAvgPaceSecPerKm
        self.longestDistanceMeters = longestDistanceMeters
        self.longestDistanceDate = longestDistanceDate
        self.avgHeartRateBpm = avgHeartRateBpm
        self.totalCaloriesKcal = totalCaloriesKcal
    }
}

/// Calcul des statistiques globales depuis les séances (logique pure, testable).
public enum FleetStatsCalculator {

    /// Agrège toutes les séances ; les valeurs absentes (nil) sont ignorées, jamais inventées.
    public static func compute(sessions: [RunningSession]) -> FleetStats {
        var totalDistance = 0.0
        var totalActive: TimeInterval = 0
        var longest = 0.0
        var longestDate: Date?
        var hrSum = 0.0
        var hrCount = 0
        var kcalSum = 0.0
        var kcalCount = 0
        for session in sessions {
            totalDistance += session.distanceMeters
            totalActive += session.activeDuration
            if session.distanceMeters > longest {
                longest = session.distanceMeters
                longestDate = session.startDate
            }
            if let heartRate = session.avgHeartRate {
                hrSum += heartRate
                hrCount += 1
            }
            if let calories = session.activeEnergyKcal {
                kcalSum += calories
                kcalCount += 1
            }
        }
        let pace = RunningMath.pace_sec_per_km(active_seconds: totalActive, distance_meters: totalDistance)
        var avgHr: Double?
        if hrCount > 0 {
            avgHr = hrSum / Double(hrCount)
        }
        var kcal: Double?
        if kcalCount > 0 {
            kcal = kcalSum
        }
        return FleetStats(
            sessionCount: sessions.count,
            totalDistanceMeters: totalDistance,
            totalActiveSeconds: totalActive,
            overallAvgPaceSecPerKm: pace,
            longestDistanceMeters: longest,
            longestDistanceDate: longestDate,
            avgHeartRateBpm: avgHr,
            totalCaloriesKcal: kcal
        )
    }
}
