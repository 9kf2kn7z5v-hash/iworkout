import Foundation
import Testing
import iWorkoutShared

@Suite("Statistiques globales (fleet)")
struct FleetStatsTests {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func make_session(
        distanceMeters: Double,
        activeSeconds: TimeInterval,
        avgHeartRate: Double? = nil,
        calories: Double? = nil
    ) -> RunningSession {
        var session = RunningSession(
            id: UUID(),
            startDate: base,
            endDate: base.addingTimeInterval(activeSeconds),
            sourceDevice: "watch"
        )
        session.activeDuration = activeSeconds
        session.distanceMeters = distanceMeters
        session.avgHeartRate = avgHeartRate
        session.activeEnergyKcal = calories
        return session
    }

    @Test("Aucune séance : zéros et valeurs absentes")
    func empty() {
        let stats = FleetStatsCalculator.compute(sessions: [])
        #expect(stats.sessionCount == 0)
        #expect(stats.totalDistanceMeters == 0)
        #expect(stats.overallAvgPaceSecPerKm == nil)
        #expect(stats.longestDistanceDate == nil)
        #expect(stats.avgHeartRateBpm == nil)
        #expect(stats.totalCaloriesKcal == nil)
    }

    @Test("Sommation distance, temps et calories ; allure globale cohérente")
    func aggregation() {
        let first = make_session(distanceMeters: 5000, activeSeconds: 2400, calories: 300)
        let second = make_session(distanceMeters: 3000, activeSeconds: 1800, calories: 200)
        let stats = FleetStatsCalculator.compute(sessions: [first, second])
        #expect(stats.sessionCount == 2)
        #expect(abs(stats.totalDistanceMeters - 8000) < 0.001)
        #expect(abs(stats.totalActiveSeconds - 4200) < 0.001)
        // Allure globale = 8000 m / 4200 s ≈ 525 s/km.
        if let pace = stats.overallAvgPaceSecPerKm {
            #expect(abs(pace - 525) < 1)
        } else {
            Issue.record("allure globale attendue")
        }
        #expect(abs((stats.totalCaloriesKcal ?? 0) - 500) < 0.001)
    }

    @Test("Plus longue séance identifiée par sa date")
    func longest_session() {
        var short = make_session(distanceMeters: 3000, activeSeconds: 1500)
        var long = make_session(distanceMeters: 10000, activeSeconds: 3600)
        short.startDate = base
        long.startDate = base.addingTimeInterval(86400)
        let stats = FleetStatsCalculator.compute(sessions: [short, long])
        #expect(abs(stats.longestDistanceMeters - 10000) < 0.001)
        #expect(stats.longestDistanceDate == long.startDate)
    }

    @Test("FC moyenne pondérée par la durée des séances qui en ont une")
    func avg_heart_rate() {
        let withHr = make_session(distanceMeters: 5000, activeSeconds: 2400, avgHeartRate: 150)
        let withoutHr = make_session(distanceMeters: 3000, activeSeconds: 1800)
        let other = make_session(distanceMeters: 4000, activeSeconds: 2000, avgHeartRate: 170)
        let stats = FleetStatsCalculator.compute(sessions: [withHr, withoutHr, other])
        if let avg = stats.avgHeartRateBpm {
            #expect(abs(avg - (150 * 2400 + 170 * 2000) / 4400) < 0.001)
        } else {
            Issue.record("FC moyenne attendue")
        }
    }

    @Test("Course sans distance connue : ne fausse pas l'allure globale")
    func missing_distance() {
        let valid = make_session(distanceMeters: 5000, activeSeconds: 1500)
        let missing = make_session(distanceMeters: 0, activeSeconds: 600)
        let stats = FleetStatsCalculator.compute(sessions: [valid, missing, valid])
        #expect(stats.sessionCount == 2)
        #expect(stats.totalActiveSeconds == 2100)
        #expect(stats.totalDistanceMeters == 5000)
        #expect(stats.overallAvgPaceSecPerKm == 300)
    }

    @Test("Calories absentes partout : nil, jamais inventées")
    func no_calories() {
        let session = make_session(distanceMeters: 5000, activeSeconds: 2400)
        let stats = FleetStatsCalculator.compute(sessions: [session])
        #expect(stats.totalCaloriesKcal == nil)
    }
}
