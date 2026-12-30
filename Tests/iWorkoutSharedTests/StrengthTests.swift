import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct StrengthTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let log = StrengthTests.sample()
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    private static func sample() -> StrengthLog {
        func at(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + seconds) }
        var log = StrengthLog(muscles: [.chest, .triceps, .abs])
        log.begin(at: at(60)); log.finish(at: at(100), reps: 10, kilos: 40)
        log.begin(at: at(220)); log.finish(at: at(260), reps: 8, kilos: 50)
        log.choose(.triceps)
        log.begin(at: at(400)); log.finish(at: at(430))
        return log
    }

    @Test func setsFollowTheChosenMuscle() {
        #expect(log.sets.map(\.muscle) == [.chest, .chest, .triceps])
        #expect(log.restSince == at(430))
        #expect(!log.isWorking)
    }

    @Test func aSetNeedsAMuscleAndOpensOnce() {
        var empty = StrengthLog()
        empty.begin(at: start)
        #expect(!empty.isWorking)
        empty.choose(.back)
        empty.begin(at: at(1)); empty.begin(at: at(9))
        #expect(empty.openSince == at(1))
        #expect(empty.finish(at: at(20))?.start == at(1))
        #expect(empty.finish(at: at(30)) == nil)
    }

    @Test func closingKeepsTheOpenSetAndDropsUnusedMuscles() {
        var open = log
        open.begin(at: at(500))
        let closed = open.closed(at: at(530))
        #expect(closed.sets.count == 4 && closed.sets.last?.end == at(530))
        #expect(closed.muscles == [.chest, .triceps])
        #expect(StrengthLog(muscles: [.back]).closed(at: start).muscles == [.back])
    }

    @Test func aPlannedSetIsRecordedOnce() throws {
        var log = StrengthLog(muscles: [.chest, .back])
        log.plan(.init(reps: 12, kilos: 42.5))
        log.begin(at: at(0))
        #expect(try JSONDecoder().decode(StrengthLog.self, from: JSONEncoder().encode(log)) == log)
        // Le réglage de l'utilisateur passe avant la proposition, puis ne sert plus.
        let first = log.finish(at: at(30), reps: 8, kilos: 30)
        #expect(first?.reps == 12 && first?.kilos == 42.5 && log.planned == nil)
        log.begin(at: at(90))
        #expect(log.finish(at: at(120), reps: 8, kilos: 30)?.reps == 8)
    }

    @Test func aPlanFollowsTheMuscleOfAnOpenSetOnly() {
        var log = StrengthLog(muscles: [.chest, .back])
        log.plan(.init(reps: 12, kilos: 40))
        log.choose(.chest)
        #expect(log.planned != nil)
        log.choose(.back)
        #expect(log.planned == nil)
        log.plan(.init(reps: 6, kilos: 0))
        #expect(log.planned == StrengthTarget(reps: 6))
        log.begin(at: at(0)); log.choose(.chest)
        // Terminer la séance pendant la série garde aussi le réglage.
        let closed = log.closed(at: at(30))
        #expect(closed.sets.first?.muscle == .chest && closed.sets.first?.reps == 6 && closed.planned == nil)
    }

    @Test func reportLeavesUnknownWeightsOut() {
        let report = StrengthReport(log)
        #expect(report.sets == 3 && report.reps == 18 && report.weighed == 2)
        #expect(report.volume == 800)
        #expect(report.parts.first { $0.muscle == .triceps }?.volume == nil)
        #expect(report.parts.first { $0.muscle == .chest }?.heaviest == 50)
        #expect(report.work == 110)
        #expect(report.meanRest == 130)
        #expect(report.lines.map(\.rank) == [1, 2, 1])
        #expect(report.lines.last?.rest == nil)
    }

    @Test func restIgnoresPausesAndReadsTheHeartDrop() {
        let heart = stride(from: 0.0, through: 500, by: 5).map { second -> MetricSample in
            MetricSample(timestamp: at(second), value: second >= 60 && second <= 110 ? 140 : 110)
        }
        let report = StrengthReport(log, heart: heart, pauses: [PauseInterval(start: at(120), end: at(180))])
        #expect(report.lines[0].rest == 60)
        #expect(report.lines[0].peak == 140 && report.lines[0].drop == 30)
    }

    @Test func manualSetsHaveNoTimes() {
        let report = StrengthReport(StrengthLog(sets: [.init(muscle: .quads, reps: 5, kilos: 100)]))
        #expect(!report.hasTimes && report.meanRest == nil && report.volume == 500)
    }

    @Test func historyComparesTheSameMuscle() {
        let day = 86_400.0, older = UUID(), today = UUID()
        let history = StrengthHistory([.init(id: today, date: at(9 * day), log: log),
                                       .init(id: older, date: at(0), log: StrengthLog(sets: [.init(muscle: .chest, reps: 10, kilos: 45)])),
                                       .init(id: UUID(), date: at(5 * day), log: StrengthLog(muscles: [.chest]))])
        #expect(history.previous(.chest, before: at(9 * day), excluding: today)?.id == older)
        #expect(history.record(.chest, before: at(9 * day), excluding: today) == 45)
        #expect(history.previous(.abs, before: at(9 * day), excluding: today) == nil)
        #expect(history.sets(in: DateInterval(start: at(8 * day), duration: day * 7)) == [.chest: 2, .triceps: 1])
        #expect(history.days_since(.chest, now: at(12 * day)) == 3)
        #expect(history.days_since(.calves, now: at(12 * day)) == nil)
    }

    @Test func sessionKeepsItsLogAndReadsOldFiles() throws {
        var session = RunningSession(id: UUID(), startDate: start, endDate: at(600), sourceDevice: "watch")
        let old = try JSONEncoder().encode(session)
        #expect(try JSONDecoder().decode(RunningSession.self, from: old).strength == nil)
        session.strength = log
        let copy = try JSONDecoder().decode(RunningSession.self, from: JSONEncoder().encode(session))
        #expect(copy.strength == log)
        #expect(copy.summarized().strength == log)
    }

    @Test func aCutKeepsOnlyItsSets() throws {
        var session = RunningSession(id: UUID(), startDate: start, endDate: at(600), sourceDevice: "watch")
        session.activityTypeName = "Renforcement musculaire"
        session.activeDuration = 600
        session.strength = log
        #expect(session.isStrength)
        let slice = log.slice(at(150), at(420), offset: -150, whole: false)
        #expect(slice.sets.map(\.muscle) == [.chest, .triceps])
        #expect(slice.sets.first?.start == at(70))
        let copy = try #require(try ActivityEditor.apply(.copy, to: session).first)
        #expect(copy.session.strength == log)
    }

    @Test func movingCardsLeavesOtherSportsAlone() {
        var layout = SessionLayout(), cards = layout.suited
        #expect(!cards.contains(.muscles) && cards.contains(.splits))
        cards.swapAt(0, 1)
        layout.reorder(cards)
        #expect(layout.suited == cards)
        #expect(layout.order.first == .muscles && Set(layout.order) == Set(SessionCard.allCases))
        layout.reorder([.map])
        #expect(layout.suited == cards)
    }

    @Test func correctionsAreStoredAndRemoved() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StrengthStore(directory: folder), key = UUID()
        try await store.set(log, for: key)
        #expect(try await StrengthStore(directory: folder).load() == [key: log])
        #expect(try await store.set(nil, for: key).isEmpty)
    }
}
