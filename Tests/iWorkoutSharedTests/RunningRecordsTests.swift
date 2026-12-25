import Foundation
import Testing
import iWorkoutShared

@Suite("Records chronométrés et projections récentes")
struct RunningRecordsTests {
    private let today = Date(timeIntervalSince1970: 1_755_000_000)

    private func session(_ meters: Double, _ seconds: Double, daysAgo: Int) -> RunningSession {
        let start = today.addingTimeInterval(-Double(daysAgo) * 86_400)
        var s = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(seconds), sourceDevice: "test")
        s.activeDuration = seconds
        s.distanceMeters = meters
        return s
    }

    @Test("Un vrai semi couru en 1 h 39 après échauffement prévaut sur une projection plus lente")
    func rollingHalf() throws {
        var run = session(25_000, 7_900, daysAgo: 3)
        run.distanceSamples = [(0.0, 0.0), (1_000, 2_000), (6_940, 23_097.5), (7_900, 25_000)].map {
            MetricSample(timestamp: run.startDate.addingTimeInterval($0.0), value: $0.1)
        }
        let efforts = RunningEffort.analyze(run)
        let half = try #require(efforts.first { $0.target == .meters(21_097.5) })
        #expect(half.seconds == 5_940)
        #expect(half.start == run.startDate.addingTimeInterval(1_000))
        #expect(efforts.contains { $0.target == .meters(15_000) })
        let projections = RacePrediction.outlooks(from: efforts, now: today)
        let forecast = try #require(projections.first { $0.target == 21_097.5 })
        #expect(forecast.current == 5_940)
        #expect(forecast.projected == 5_940)
        #expect(forecast.direct)
        #expect(forecast.range == nil)
    }

    @Test("Record ancien conservé, projection récente issue du 10 km avec écart explicable")
    func oldRecord() throws {
        let old = session(21_097.5, 5_940, daysAgo: 365)
        let recent = session(10_000, 2_800, daysAgo: 1)
        let efforts = [old, recent].flatMap { RunningEffort.analyze($0) }
        let result = try #require(RacePrediction.outlooks(from: efforts, now: today).first { $0.target == 21_097.5 })
        #expect(result.record?.seconds == 5_940)
        #expect(!result.direct)
        #expect(result.projected > 5_940)
        #expect(abs(result.projected - 2_800 * pow(2.10975, 1.06)) < 0.001)
        #expect(RacePrediction.outlooks(from: RunningEffort.analyze(old), now: today).isEmpty)
    }

    @Test("Fenêtres de durée glissantes, arrêts compris et interpolation des deux extrémités")
    func timeWindows() throws {
        var run = session(2_000, 750, daysAgo: 1)
        run.distanceSamples = [(0.0, 0.0), (100, 100), (200, 500), (250, 500), (300, 1_000), (450, 1_900), (750, 2_000)].map {
            MetricSample(timestamp: run.startDate.addingTimeInterval($0.0), value: $0.1)
        }
        let results = RunningEffort.analyze(run)
        let five = try #require(results.first { $0.target == .seconds(300) })
        #expect(five.meters == 1_600)
        #expect(five.start == run.startDate.addingTimeInterval(150))
        let ten = try #require(results.first { $0.target == .seconds(600) })
        #expect(abs(ten.meters - 1_950) < 0.001)
        #expect(results.filter { !$0.target.isDistance }.count == 2)
    }

    @Test("Un résumé ne produit ni record non atteint ni sous-segment inventé")
    func fallback() throws {
        var run = session(21_097, 6_000, daysAgo: 1)
        #expect(RunningEffort.analyze(run).isEmpty)
        run.distanceMeters = 21_100
        run.activeDuration = 5_900
        run.distanceSamples = [.init(timestamp: run.startDate, value: 0), .init(timestamp: run.endDate, value: 21_100)]
        let result = RunningEffort.analyze(run)
        #expect(result.count == 1)
        #expect(result.first?.source == .summary)
        #expect(result.first?.seconds == 6_000)
        #expect(SessionRecords.standard_times(distanceSamples: [], totalDistanceMeters: 99, wholeActivitySeconds: 30).isEmpty)
    }

    @Test("Historique, ex aequo, doublons et records annuels")
    func ranking() {
        let runs = [session(5_000, 1_550, daysAgo: 800), session(5_000, 1_700, daysAgo: 700),
                    session(5_000, 1_500, daysAgo: 400), session(5_000, 1_480, daysAgo: 30), session(5_000, 1_480, daysAgo: 2)]
        let records = runs.flatMap { RunningEffort.analyze($0) }
        let board = RunningLeaderboard(target: .meters(5_000), efforts: records + records)
        #expect(board.ranked.count == 5)
        #expect(board.history.map(\.seconds) == [1_480, 1_500, 1_550])
        #expect(board.history.first?.sessionID == runs[3].id)
        #expect(board.annual.map(\.seconds) == [1_480, 1_500, 1_550])
    }

    @Test("Exposant individuel seulement après trois compétitions indépendantes")
    func fitting() throws {
        var all: [RunningEffort] = []
        for meters in [5_000.0, 10_000, 15_000] {
            var run = session(meters, 1_200 * pow(meters / 5_000, 1.08), daysAgo: Int(meters / 1_000))
            run.intent = .race
            all += RunningEffort.analyze(run)
        }
        let estimate = try #require(RacePrediction.outlooks(from: all, now: today).last)
        #expect(estimate.personalized)
        #expect(abs(estimate.exponent - 1.08) < 0.0001)
    }

    @Test("Une séance longue comporte toutes les distances et durées prévues")
    func ultra() {
        var run = session(100_000, 30_000, daysAgo: 1)
        run.distanceSamples = (0...30_000).map {
            MetricSample(timestamp: run.startDate.addingTimeInterval(Double($0)), value: Double($0) * 10 / 3)
        }
        let results = RunningEffort.analyze(run)
        #expect(results.filter(\.target.isDistance).count == 20)
        #expect(results.filter { !$0.target.isDistance }.count == 8)
        #expect(results.allSatisfy { abs($0.pace - 300) < 0.001 })
    }
}
