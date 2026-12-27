import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Séance dans l'historique")
struct SessionContextTests {
    private static let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var calendar: Calendar { var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(identifier: "Europe/Paris")!; return value }

    private func run(daysAgo: Double, meters: Double = 10_000, pace: Double = 330, bpm: Int = 150, latitude: Double = 48.85) -> SessionDigest {
        let seconds = meters / 1000 * pace, date = Self.start.addingTimeInterval(-daysAgo * 86_400)
        var item = SessionDigest(id: UUID(), start: date, end: date.addingTimeInterval(seconds), activeSeconds: seconds, meters: meters, activity: "Course à pied", setting: .outdoor)
        item.heartSeconds = [bpm: seconds]
        item.meanHeart = Double(bpm)
        item.equivalentMeters = meters
        item.pulseBands = [.init(bpm: bpm / 5 * 5, seconds: seconds - 480, meters: (seconds - 480) / pace * 1000)]
        item.firstHalfSeconds = seconds / 2
        item.secondHalfSeconds = seconds / 2
        item.efforts = [RunningEffort(target: .meters(5_000), sessionID: item.id, sessionDate: date, start: date, seconds: 5 * pace, meters: 5_000, source: .distance, setting: .outdoor, intent: nil)]
        let step = meters / 111_195 / 40
        item.track = RouteShape(lines: [(0...40).map { TrackCoordinate(latitude: latitude + Double($0) * step, longitude: 2.35) }])
        return item
    }

    @Test("Séance comparée à ses semblables, au parcours et à la même fréquence cardiaque")
    func comparisons() throws {
        let past = (1...20).map { run(daysAgo: Double($0) * 4, pace: 330) }
        let today = run(daysAgo: 0, pace: 320)
        let context = SessionContext(today, history: past + [today], settings: AppSettings(), calendar: calendar)
        let similar = try #require(context.similar)
        #expect(similar.sessions.count == 20)
        #expect(abs(try #require(similar.pace) + 10) < 0.01)
        #expect(similar.rank == 1)
        let passage = try #require(context.passage)
        #expect(passage.rank == 1 && passage.count == 21)
        #expect(abs(passage.toBest + 10) < 0.01)
        #expect(abs(try #require(context.heartPace).gap + 10) < 0.5)
        #expect(context.achievements.first?.rank == 1)
        #expect(try #require(context.newRoad) < 200)
        #expect(try #require(context.condition) > 0)
    }

    @Test("Une ancienne séance n'est jugée qu'avec ce qui la précède")
    func pastOnly() throws {
        let old = run(daysAgo: 60, pace: 340)
        let before = (1...5).map { run(daysAgo: 60 + Double($0) * 5, pace: 350) }
        let after = (1...10).map { run(daysAgo: 60 - Double($0) * 5, pace: 300) }
        let context = SessionContext(old, history: before + after + [old], settings: AppSettings(), calendar: calendar)
        #expect(context.similar?.sessions.count == 5)
        #expect(context.passage?.rank == 1)
        #expect(context.achievements.first?.previous?.seconds == 1_750)
    }

    @Test("Historique vide : aucune comparaison inventée")
    func empty() {
        let only = run(daysAgo: 0)
        let context = SessionContext(only, history: [only], settings: AppSettings(), calendar: calendar)
        #expect(context.similar == nil && context.passage == nil && context.heartPace == nil && context.condition == nil)
        #expect(context.achievements.isEmpty && context.newRoad == nil)
        #expect(context.impact?.fitness == nil)
    }

    @Test("Impact : même séance, plus lourde pour un fond plus faible")
    func impact() throws {
        let past = (1...80).map { run(daysAgo: Double($0), meters: 8_000) }
        let normal = run(daysAgo: 0, meters: 8_000), long = run(daysAgo: 0, meters: 30_000, bpm: 160)
        let settings = AppSettings()
        let first = try #require(SessionContext(normal, history: past, settings: settings, calendar: calendar).impact)
        #expect(first.level == .upkeep)
        #expect(abs(try #require(first.ratio) - 1) < 0.15)
        let second = try #require(SessionContext(long, history: past, settings: settings, calendar: calendar).impact)
        #expect(second.level == .demanding)
        #expect(try #require(second.recoveryHours) > 24)
    }

    @Test("Deuxième moitié plus lente : conseil d'allure chiffré")
    func pacing() {
        var item = run(daysAgo: 0)
        item.firstHalfSeconds = 1_500
        item.secondHalfSeconds = 1_650
        let advice = SessionContext(item, history: [], settings: AppSettings(), calendar: calendar).advice
        #expect(advice.contains { $0.title.contains("10 %") && $0.tone == .caution })
    }
}

@Suite("Réserve au-dessus de la vitesse critique")
struct EffortReserveTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let critical = PhysiologyProfile.Critical(value: 4, reserve: 200, durations: [180, 420, 720], error: 0.01)

    /// Blocs (secondes, m/s) enchaînés.
    private func session(_ blocks: [(Double, Double)], pauses: [PauseInterval] = []) -> RunningSession {
        var samples = [MetricSample(timestamp: start, value: 0)], time = 0.0, meters = 0.0
        for (seconds, speed) in blocks {
            var left = seconds
            while left > 0 { let step = min(5, left); time += step; meters += step * speed; left -= step; samples.append(MetricSample(timestamp: start.addingTimeInterval(time), value: meters)) }
        }
        var result = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(time), sourceDevice: "test")
        result.activeDuration = time - pauses.reduce(0) { $0 + $1.duration }
        result.distanceMeters = meters
        result.activityTypeName = "Course à pied"
        result.distanceSamples = samples
        result.pauses = pauses
        return result
    }

    @Test("Au-dessus du seuil la réserve baisse exactement de la distance excédentaire")
    func depletion() throws {
        let reserve = try #require(EffortReserve(session([(300, 4.5)]), critical: critical))
        #expect(abs(try #require(reserve.points.last).remaining - 0.25) < 0.001)
        #expect(reserve.secondsAbove == 300)
        #expect(!reserve.isExceeded)
    }

    @Test("Sous le seuil elle remonte, plus vite à allure lente, sans dépasser 100 %")
    func recovery() throws {
        let slow = try #require(EffortReserve(session([(300, 4.5), (120, 2)]), critical: critical))
        let steady = try #require(EffortReserve(session([(300, 4.5), (120, 3.8)]), critical: critical))
        #expect(try #require(slow.points.last).remaining > steady.points.last!.remaining + 0.2)
        let long = try #require(EffortReserve(session([(300, 4.5), (6_000, 2)]), critical: critical))
        #expect(try #require(long.points.last).remaining <= 1)
        #expect(try #require(long.points.last).remaining > 0.999)
    }

    @Test("Réserve épuisée signalée, jamais négative ; séance facile sans courbe")
    func limits() throws {
        let reserve = try #require(EffortReserve(session([(900, 4.5)]), critical: critical))
        #expect(reserve.isExceeded)
        #expect(reserve.points.allSatisfy { (0...1).contains($0.remaining) })
        #expect(EffortReserve(session([(3_000, 3)]), critical: critical) == nil)
    }
}

@Suite("Routes nouvelles et mesures de récupération")
struct CoverageAndWellnessTests {
    private func line(_ latitude: Double, _ from: Double, _ to: Double) -> RouteShape {
        RouteShape(lines: [(0...50).map { TrackCoordinate(latitude: latitude, longitude: from + (to - from) * Double($0) / 50) }])
    }

    @Test("Un tracé déjà couru, même décalé du bruit GPS, n'est pas nouveau")
    func coverage() {
        var coverage = RoadCoverage()
        let first = coverage.add(line(48.85, 2.35, 2.37))
        #expect(first.new > 0.95 * first.total && first.total > 1_400)
        #expect(coverage.add(line(48.85015, 2.35, 2.37)).new < 50)
        let half = coverage.add(line(48.85, 2.36, 2.38))
        #expect(half.new > 0.4 * half.total && half.new < 0.6 * half.total)
        #expect(coverage.add(line(48.86, 2.35, 2.37)).new > 1_400)
    }

    @Test("Aller-retour sur une route neuve : elle ne compte qu'une fois")
    func outAndBack() {
        var coverage = RoadCoverage()
        let there = (0...50).map { TrackCoordinate(latitude: 48.85, longitude: 2.35 + 0.02 * Double($0) / 50) }
        let result = coverage.add(RouteShape(lines: [there + there.reversed()]))
        #expect(abs(result.new / result.total - 0.5) < 0.05)
    }

    @Test("Une nuit appartient au jour du réveil, une sieste n'est pas une nuit")
    func wellness() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
        func at(_ hours: Double) -> Date { day.addingTimeInterval(hours * 3_600) }
        let segments = [
            SleepRecoveryMath.SleepSegment(start: at(-1), end: at(2), stageName: "profond", sourceName: "Montre"),
            SleepRecoveryMath.SleepSegment(start: at(2), end: at(6.5), stageName: "essentiel", sourceName: "Montre"),
            SleepRecoveryMath.SleepSegment(start: at(14), end: at(15), stageName: "essentiel", sourceName: "Montre")
        ]
        let hrv = [MetricSample(timestamp: at(3), value: 60), MetricSample(timestamp: at(4), value: 64), MetricSample(timestamp: at(12), value: 20),
                   MetricSample(timestamp: at(24 + 11), value: 45)]
        let days = WellnessBuilder.days(segments: segments, hrv: hrv, resting: [MetricSample(timestamp: at(9), value: 51), MetricSample(timestamp: at(9.5), value: .nan)],
                                        respiratory: [MetricSample(timestamp: at(13), value: 15)], wrist: [], calendar: calendar)
        let first = try #require(days.first { $0.day == day })
        #expect(first.sleepSeconds == 7.5 * 3_600)
        #expect(first.deepSeconds == 10_800)
        // La mesure de midi ne se mélange pas à celles de la nuit.
        #expect(first.hrv == 62)
        #expect(first.restingHeart == 51)
        // Respiration : seulement pendant le sommeil.
        #expect(first.respiratoryRate == nil)
        // Avec trop peu de nuits mesurées, la mesure du jour reste utilisable.
        #expect(days.first { $0.day == calendar.date(byAdding: .day, value: 1, to: day) }?.hrv == 45)

        // Dès quatorze nuits mesurées, une mesure de jour ne remplace plus la nuit manquante.
        let long = (0..<14).map { SleepRecoveryMath.SleepSegment(start: at(Double($0) * 24 - 1), end: at(Double($0) * 24 + 6), stageName: "essentiel", sourceName: "Montre") }
        let readings = (0..<14).map { MetricSample(timestamp: at(Double($0) * 24 + 3), value: 60) } + [MetricSample(timestamp: at(14 * 24 + 11), value: 25)]
        let month = WellnessBuilder.days(segments: long, hrv: readings, resting: [], respiratory: [], wrist: [], calendar: calendar)
        #expect(month.filter { $0.hrv != nil }.count == 14 && !month.contains { $0.hrv == 25 })
    }
}
