import Foundation

/// Statistiques globales agrégées sur l'ensemble des séances persistées.
public struct FleetStats: Sendable {
    public let sessionCount: Int
    public let totalDistanceMeters: Double
    public let totalActiveSeconds: TimeInterval
    /// Allure globale = temps actif / distance, sur les séances où les deux sont connus.
    public let overallAvgPaceSecPerKm: Double?
    public let longestDistanceMeters: Double
    /// Date de début de la séance la plus longue (nil si aucune séance).
    public let longestDistanceDate: Date?
    /// FC moyenne des séances qui en ont une, pondérée par leur durée active.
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
        var hrSeconds = 0.0
        var kcalSum = 0.0
        var kcalCount = 0
        var seen: Set<UUID> = []
        var paceDistance = 0.0
        var paceActive = 0.0
        for session in sessions where seen.insert(session.id).inserted {
            let distance = session.distanceMeters.isFinite ? max(0, session.distanceMeters) : 0
            let active = session.activeDuration.isFinite ? max(0, session.activeDuration) : 0
            totalDistance += distance
            totalActive += active
            if distance > 0 && active > 0 {
                paceDistance += distance
                paceActive += active
            }
            if distance > longest {
                longest = distance
                longestDate = session.startDate
            }
            if let heartRate = session.avgHeartRate, heartRate.isFinite, heartRate > 0, active > 0 {
                hrSum += heartRate * active
                hrSeconds += active
            }
            if let calories = session.activeEnergyKcal, calories.isFinite, calories >= 0 {
                kcalSum += calories
                kcalCount += 1
            }
        }
        let pace = RunningMath.pace_sec_per_km(active_seconds: paceActive, distance_meters: paceDistance)
        var avgHr: Double?
        if hrSeconds > 0 {
            avgHr = hrSum / hrSeconds
        }
        var kcal: Double?
        if kcalCount > 0 {
            kcal = kcalSum
        }
        return FleetStats(
            sessionCount: seen.count,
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
