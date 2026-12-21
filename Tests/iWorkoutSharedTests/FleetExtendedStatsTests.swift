import Foundation
import Testing
import iWorkoutShared

@Suite("Statistiques étendues (records, fenêtres 7/28 j, charge)")
struct FleetExtendedStatsTests {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private var defaultSettings: AppSettings {
        AppSettings(restingHeartRateBpm: 60, maxHeartRateBpm: 190, trimpGender: .male)
    }

    private func make_session(
        start: Date,
        distanceMeters: Double,
        activeSeconds: TimeInterval
    ) -> RunningSession {
        var session = RunningSession(
            id: UUID(),
            startDate: start,
            endDate: start.addingTimeInterval(activeSeconds),
            sourceDevice: "watch"
        )
        session.activeDuration = activeSeconds
        session.distanceMeters = distanceMeters
        return session
    }

    /// Série de distance cumulée linéaire atteignant `totalMeters` en `seconds`.
    private func linear_distance_series(start: Date, totalMeters: Double, seconds: TimeInterval) -> [MetricSample] {
        var result: [MetricSample] = []
        let step: TimeInterval = 10
        var t = start
        while t < start.addingTimeInterval(seconds) {
            let fraction = t.timeIntervalSince(start) / seconds
            result.append(MetricSample(timestamp: t, value: totalMeters * fraction))
            t = t.addingTimeInterval(step)
        }
        result.append(MetricSample(timestamp: start.addingTimeInterval(seconds), value: totalMeters))
        return result
    }

    @Test("Aucune séance : zéros et valeurs absentes")
    func empty() {
        let stats = FleetExtendedStatsCalculator.compute(sessions: [], settings: defaultSettings, now: base)
        #expect(stats.bestStandardTimes.isEmpty)
        #expect(stats.bestKilometerPaceSecPerKm == nil)
        #expect(stats.distance7DaysMeters == 0)
        #expect(stats.sessionCount28Days == 0)
        #expect(stats.trimp28Days == nil)
        #expect(stats.acuteChronicRatio == nil)
        #expect(stats.longestDistanceDate == nil)
    }

    @Test("Fenêtres 7/28 jours : inclusion par date de début, allure cohérente")
    func windows() {
        let recent = make_session(start: base, distanceMeters: 5000, activeSeconds: 2400)
        let older = make_session(start: base.addingTimeInterval(-10 * 86400), distanceMeters: 3000, activeSeconds: 1800)
        let now = base.addingTimeInterval(3600)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [recent, older], settings: defaultSettings, now: now)
        #expect(abs(stats.distance7DaysMeters - 5000) < 0.001)
        #expect(stats.sessionCount7Days == 1)
        #expect(abs(stats.distance28DaysMeters - 8000) < 0.001)
        #expect(stats.sessionCount28Days == 2)
        // Allure 7 j = 2400 s / 5 km = 480 s/km.
        if let pace = stats.avgPace7DaysSecPerKm {
            #expect(abs(pace - 480) < 1)
        } else {
            Issue.record("allure 7 jours attendue")
        }
    }

    @Test("Meilleur temps standard : minimum inter-séances à distance égale")
    func best_standard_time() {
        var fast = make_session(start: base, distanceMeters: 1000, activeSeconds: 300)
        fast.distanceSamples = linear_distance_series(start: base, totalMeters: 1000, seconds: 300)
        var slower = make_session(start: base.addingTimeInterval(86400), distanceMeters: 1000, activeSeconds: 320)
        slower.distanceSamples = linear_distance_series(start: base.addingTimeInterval(86400), totalMeters: 1000, seconds: 320)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [fast, slower], settings: defaultSettings, now: base.addingTimeInterval(2 * 86400))
        let times1000 = stats.bestStandardTimes.filter { $0.distanceMeters == 1000 }
        #expect(times1000.count == 1)
        if let best = times1000.first {
            #expect(abs(best.seconds - 300) < 1)
            #expect(best.isInterpolated)
        } else {
            Issue.record("temps sur 1 km attendu")
        }
    }

    @Test("TRIMP Banister : valeur attendue et ratio aigu/chronique = 4 si tout est dans les 7 jours")
    func trimp_and_ratio() {
        // 10 min à 150 bpm (1 Hz) : HRR = (150-60)/(190-60) ; TRIMP ≈ 16,7.
        var session = make_session(start: base, distanceMeters: 5000, activeSeconds: 600)
        var samples: [MetricSample] = []
        for i in 0..<600 {
            samples.append(MetricSample(timestamp: base.addingTimeInterval(TimeInterval(i)), value: 150))
        }
        session.heartRateSamples = samples
        let stats = FleetExtendedStatsCalculator.compute(sessions: [session], settings: defaultSettings, now: base.addingTimeInterval(3600))
        if let trimp28 = stats.trimp28Days {
            #expect(abs(trimp28 - 16.7) < 0.5)
        } else {
            Issue.record("TRIMP 28 j attendu")
        }
        if let ratio = stats.acuteChronicRatio {
            // Même somme sur 7 j et 28 j → (T/7)/(T/28) = 4 exactement.
            #expect(abs(ratio - 4.0) < 0.001)
        } else {
            Issue.record("ratio aigu/chronique attendu")
        }
    }

    @Test("FC insuffisante : TRIMP nil, jamais inventé")
    func trimp_absent() {
        let session = make_session(start: base, distanceMeters: 5000, activeSeconds: 600)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [session], settings: defaultSettings, now: base.addingTimeInterval(3600))
        #expect(stats.trimp7Days == nil)
        #expect(stats.trimp28Days == nil)
        #expect(stats.acuteChronicRatio == nil)
    }

    @Test("Charge glissante : future et doublon exclus, donnée manquante non assimilée à zéro")
    func incomplete_and_future_load() {
        var known = make_session(start: base, distanceMeters: 3000, activeSeconds: 600)
        known.heartRateSamples = (0..<600).map { MetricSample(timestamp: base.addingTimeInterval(Double($0)), value: 150) }
        let missing = make_session(start: base.addingTimeInterval(-3600), distanceMeters: 3000, activeSeconds: 600)
        let future = make_session(start: base.addingTimeInterval(86400), distanceMeters: 100000, activeSeconds: 600)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [known, missing, known, future], settings: defaultSettings, now: base.addingTimeInterval(3600))
        #expect(stats.sessionCount7Days == 2)
        #expect(stats.distance7DaysMeters == 6000)
        #expect(stats.longestDistanceMeters == 3000)
        #expect(stats.trimp7Days == nil)
        #expect(stats.acuteChronicRatio == nil)
    }

    @Test("Régularité : semaines distinctes sur 8 semaines glissantes")
    func regularity() {
        let recent = make_session(start: base, distanceMeters: 3000, activeSeconds: 1500)
        let midWeeks = make_session(start: base.addingTimeInterval(-20 * 86400), distanceMeters: 3000, activeSeconds: 1500)
        let tooOld = make_session(start: base.addingTimeInterval(-60 * 86400), distanceMeters: 3000, activeSeconds: 1500)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [recent, midWeeks, tooOld], settings: defaultSettings, now: base.addingTimeInterval(3600))
        #expect(stats.activeWeeksLast8Weeks == 2)
        // La vieille séance compte dans les records globaux mais pas dans la fenêtre 28 j.
        #expect(stats.sessionCount28Days == 2)
    }

    @Test("Records globaux : plus longue durée et vitesse moyenne maximale")
    func global_records() {
        let long = make_session(start: base, distanceMeters: 10000, activeSeconds: 3600)
        let fast = make_session(start: base.addingTimeInterval(86400), distanceMeters: 5000, activeSeconds: 1500)
        let stats = FleetExtendedStatsCalculator.compute(sessions: [long, fast], settings: defaultSettings, now: base.addingTimeInterval(2 * 86400))
        #expect(abs(stats.longestDurationSeconds - 3600) < 0.001)
        #expect(stats.longestDurationDate == long.startDate)
        // Vitesse moyenne max = 5000 m / 1500 s = 12 km/h.
        if let speed = stats.maxAvgSpeedKmh {
            #expect(abs(speed - 12) < 0.01)
        } else {
            Issue.record("vitesse moyenne max attendue")
        }
    }
}
