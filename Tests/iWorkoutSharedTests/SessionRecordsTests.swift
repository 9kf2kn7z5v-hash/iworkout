import Foundation
import Testing
import iWorkoutShared

@Suite("SessionRecords")
struct SessionRecordsTests {

    /// Série de distance : 3 km à vitesse constante 5 m/s (600 s/km… non : 5 m/s = 18 km/h).
    private func constant_series(durationSeconds: TimeInterval, speedMs: Double = 5) -> [MetricSample] {
        SplitTestFactory.distance_series(start: Date(timeIntervalSince1970: 1_000_000), durationSeconds: durationSeconds, speedMs: speedMs)
    }

    @Test("Temps standards : 400/800/1000 m atteints aux instants exacts")
    func standard_times() {
        // 5 m/s : 400 m en 80 s, 800 m en 160 s, 1000 m en 200 s.
        let series = constant_series(durationSeconds: 600) // 3000 m
        let times = SessionRecords.standard_times(distanceSamples: series, totalDistanceMeters: 3000)
        let byDistance = Dictionary(uniqueKeysWithValues: times.map { ($0.distanceMeters, $0) })
        #expect(abs((byDistance[400]?.seconds ?? 0) - 80) < 0.5, "400 m : \(byDistance[400]?.seconds ?? -1)")
        #expect(abs((byDistance[800]?.seconds ?? 0) - 160) < 0.5, "800 m : \(byDistance[800]?.seconds ?? -1)")
        #expect(abs((byDistance[1000]?.seconds ?? 0) - 200) < 0.5, "1000 m : \(byDistance[1000]?.seconds ?? -1)")
        #expect(byDistance[5000] == nil, "5 km non courus : pas de temps inventé")
        if let fourHundred = byDistance[400] {
            #expect(fourHundred.isInterpolated == true)
        }
    }

    @Test("Résumé HealthKit sans série : conserve un temps 15 km complet et proche")
    func whole_activity_standard_record_fallback() {
        let times = SessionRecords.standard_times(distanceSamples: [], totalDistanceMeters: 15_010, wholeActivitySeconds: 4_500)
        #expect(times.count == 1)
        #expect(times.first?.distanceMeters == 15_000)
        #expect(times.first?.seconds == 4_500)
    }

    @Test("Record glissant : une portion rapide après le départ doit gagner")
    func fastest_contiguous_interval() {
        let start = Date(timeIntervalSince1970: 0)
        let samples = [(0.0, 0.0), (200, 400), (300, 900), (400, 1400), (600, 1800)].map {
            MetricSample(timestamp: start.addingTimeInterval($0.0), value: $0.1)
        }
        let time = SessionRecords.fastest_time(distanceSamples: samples, distanceMeters: 1000)
        #expect(time == 200)
        #expect(SessionRecords.standard_times(distanceSamples: samples, totalDistanceMeters: 1800).first(where: { $0.distanceMeters == 1000 })?.seconds == 200)
    }

    @Test("Un arrêt intérieur compte, le premier passage d'une borne termine l'effort")
    func elapsed_records_with_plateaus() {
        let start = Date(timeIntervalSince1970: 0)
        let samples = [(0.0, 0.0), (100, 500), (160, 500), (260, 1000), (300, 1000)].map {
            MetricSample(timestamp: start.addingTimeInterval($0.0), value: $0.1)
        }
        #expect(SessionRecords.fastest_time(distanceSamples: samples, distanceMeters: 1000) == 260)
        #expect(SessionRecords.fastest_time(distanceSamples: samples, distanceMeters: 500) == 100)
        #expect(SessionRecords.seconds_to_reach(samples, targetMeters: 1000) == 260)
        #expect(SessionRecords.fastest_time(distanceSamples: Array(samples.reversed()), distanceMeters: 1000) == 260)
        #expect(SessionRecords.fastest_time(distanceSamples: samples, distanceMeters: 1001) == nil)
    }

    @Test("Meilleur / pire kilomètre et écart")
    func best_worst_kilometer() {
        // Km 1 : 200 s/km ; km 2 : 220 s/km ; km 3 : 200 s/km.
        let splits: [SessionSplit] = [
            make_split(index: 1, kind: .kilometer, pace: 200),
            make_split(index: 2, kind: .kilometer, pace: 220),
            make_split(index: 3, kind: .kilometer, pace: 200)
        ]
        let report = SessionRecords.compute(
            kilometerSplits: splits,
            distanceSamples: constant_series(durationSeconds: 660),
            totalDistanceMeters: 3300
        )
        #expect(abs((report.bestKilometerPaceSecPerKm ?? 0) - 200) < 0.01)
        #expect(abs((report.slowestKilometerPaceSecPerKm ?? 0) - 220) < 0.01)
        #expect(abs((report.kilometerGapSecPerKm ?? 0) - 20) < 0.01)
    }

    @Test("Variabilité : CV des allures km ; régularité = 100 − CV")
    func variability_and_consistency() {
        let splits: [SessionSplit] = [
            make_split(index: 1, kind: .kilometer, pace: 200),
            make_split(index: 2, kind: .kilometer, pace: 220),
            make_split(index: 3, kind: .kilometer, pace: 200)
        ]
        let report = SessionRecords.compute(
            kilometerSplits: splits,
            distanceSamples: constant_series(durationSeconds: 660),
            totalDistanceMeters: 3300
        )
        // Allures 200/220/200 : moyenne = 206,67 ; écart-type population = 9,43
        // CV = 9,43 / 206,67 ≈ 4,56 % → régularité ≈ 95,44.
        #expect(report.paceVariabilityPercent != nil)
        if let cv = report.paceVariabilityPercent {
            #expect(abs(cv - 4.56) < 0.05, "CV obtenu : \(cv)")
        }
        if let consistency = report.consistencyScore {
            #expect(abs(consistency - 95.44) < 0.05, "régularité obtenue : \(consistency)")
        }
    }

    @Test("Moins de 2 km complets → variabilité nil")
    func too_few_kilometers() {
        let splits: [SessionSplit] = [make_split(index: 1, kind: .kilometer, pace: 200)]
        let report = SessionRecords.compute(
            kilometerSplits: splits,
            distanceSamples: constant_series(durationSeconds: 200),
            totalDistanceMeters: 1000
        )
        #expect(report.paceVariabilityPercent == nil)
        #expect(report.consistencyScore == nil)
    }

    @Test("Écart-type : liste vide → 0, valeurs égales → 0")
    func standard_deviation_basics() {
        #expect(SessionRecords.standard_deviation([]) == 0)
        #expect(SessionRecords.standard_deviation([5, 5, 5]) == 0)
        #expect(abs(SessionRecords.standard_deviation([10, 20, 30]) - 8.165) < 0.01)
    }

    private func make_split(index: Int, kind: SplitKind, pace: Double) -> SessionSplit {
        let start = Date(timeIntervalSince1970: 1_000_000 + Double(index - 1) * 200)
        return SessionSplit(
            index: index,
            kind: kind,
            distanceStartM: Double(index - 1) * 1000,
            distanceEndM: Double(index) * 1000,
            distanceM: 1000,
            startWall: start,
            endWall: start.addingTimeInterval(pace),
            elapsedSeconds: pace,
            activeSeconds: pace,
            paceSecPerKm: pace,
            speedKmh: 3600 / pace,
            avgHeartRate: 150,
            minHeartRate: 140,
            maxHeartRate: 160,
            avgCadence: 170,
            steps: 1250,
            avgStepLengthM: 0.8,
            avgPowerW: nil,
            elevationGainM: 0,
            elevationLossM: 0,
            trace: MetricTrace(source: .calculated, reliability: .high, sampleCount: 200, coveredSeconds: pace, formulaVersion: 1)
        )
    }
}

@Suite("FleetRecords")
struct FleetRecordsTests {

    @Test("Record sur distance : la séance la plus rapide gagne")
    func distance_record() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var fast = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(600), sourceDevice: "watch")
        fast.distanceMeters = 5000
        fast.activeDuration = 600
        fast.distanceSamples = SplitTestFactory.distance_series(start: start, durationSeconds: 600, speedMs: 5000.0 / 600)
        var slow = RunningSession(id: UUID(), startDate: start.addingTimeInterval(86400), endDate: start.addingTimeInterval(86400 + 700), sourceDevice: "watch")
        slow.distanceMeters = 5000
        slow.activeDuration = 700
        slow.distanceSamples = SplitTestFactory.distance_series(start: start.addingTimeInterval(86400), durationSeconds: 700, speedMs: 5000.0 / 700)
        let report = FleetRecords.compute(
            sessions: [fast, slow],
            trimpBySessionID: [:],
            performanceBySessionID: [:],
            endDate: Date(timeIntervalSince1970: 2_000_000)
        )
        let fiveK = report.distanceRecords.first { $0.distanceMeters == 5000 }
        #expect(fiveK != nil, "record 5 km attendu")
        if let fiveK {
            #expect(fiveK.sessionID == fast.id)
            #expect(abs(fiveK.bestSeconds - 600) < 1.0, "temps obtenu : \(fiveK.bestSeconds)")
            #expect(fiveK.isApproximate == true, "record signalé comme approximatif")
        }
    }

    @Test("Charge glissante 7 jours : seules les séances de la fenêtre comptent")
    func rolling_load_window() {
        let end = Date(timeIntervalSince1970: 2_000_000)
        var inWindow = RunningSession(id: UUID(), startDate: end.addingTimeInterval(-3 * 86400), endDate: end.addingTimeInterval(-3 * 86400 + 600), sourceDevice: "watch")
        inWindow.distanceMeters = 8000
        inWindow.activeDuration = 600
        var outOfWindow = RunningSession(id: UUID(), startDate: end.addingTimeInterval(-30 * 86400), endDate: end.addingTimeInterval(-30 * 86400 + 600), sourceDevice: "watch")
        outOfWindow.distanceMeters = 10000
        outOfWindow.activeDuration = 600
        let trimp: [UUID: Double] = [inWindow.id: 100, outOfWindow.id: 500]
        let load7 = FleetRecords.rolling_load(sessions: [inWindow, outOfWindow], trimpBySessionID: trimp, windowDays: 7, endDate: end)
        #expect(load7.sessionCount == 1)
        #expect(abs(load7.totalTrimp - 100) < 0.001)
        #expect(abs(load7.totalDistanceMeters - 8000) < 0.001)
        let load28 = FleetRecords.rolling_load(sessions: [inWindow, outOfWindow], trimpBySessionID: trimp, windowDays: 28, endDate: end)
        #expect(load28.sessionCount == 1, "la séance de J-30 est hors fenêtre 28 j")
        #expect(abs(load28.totalTrimp - 100) < 0.001)
    }

    @Test("Allure moyenne de la fenêtre cohérente avec distance/durée")
    func rolling_load_pace() {
        let end = Date(timeIntervalSince1970: 2_000_000)
        var session = RunningSession(id: UUID(), startDate: end.addingTimeInterval(-86400), endDate: end.addingTimeInterval(-86400 + 1800), sourceDevice: "watch")
        session.distanceMeters = 10000
        session.activeDuration = 1800
        let load = FleetRecords.rolling_load(sessions: [session], trimpBySessionID: [:], windowDays: 7, endDate: end)
        #expect(load.avgPaceSecPerKm != nil)
        if let pace = load.avgPaceSecPerKm {
            #expect(abs(pace - 180) < 0.01, "allure obtenue : \(pace)")
        }
    }
}
