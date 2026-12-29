import Foundation
import Testing
@testable import iWorkoutShared

private let noon = Date(timeIntervalSince1970: 1_797_940_800)
private func hours(_ value: Double) -> Date { noon.addingTimeInterval(value * 3_600) }
/// Trente jours de relevés autour de 50 ms, toutes les quatre heures.
private let habit = (4..<180).map { MetricSample(timestamp: hours(-Double($0) * 4), value: $0 % 2 == 0 ? 45 : 55) }

@Suite("Widget du jour")
struct DayShareTests {
    @Test("Le widget relit souvent au réveil, rarement la nuit, et toujours à minuit")
    func refreshRhythm() throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let day = paris.startOfDay(for: noon)
        func wait(_ hour: Double, complete: Bool) -> Double {
            let now = day.addingTimeInterval(hour * 3_600)
            return DayRefresh.next(after: now, isComplete: complete, calendar: paris).timeIntervalSince(now) / 60
        }
        #expect(wait(2, complete: false) == 60)
        #expect(wait(4.5, complete: false) == 30)
        #expect(wait(7, complete: false) == 10)
        #expect(wait(7, complete: true) == 20)
        #expect(wait(15, complete: false) == 20)
        #expect(wait(23.75, complete: true) == 15.5)
    }

    @Test("Une variabilité basse augmente le stress estimé, une haute le baisse")
    func stress() throws {
        let calm = try #require(StressEstimate(hrv: habit + [MetricSample(timestamp: hours(-1), value: 80)], now: noon))
        let usual = try #require(StressEstimate(hrv: habit + [MetricSample(timestamp: hours(-1), value: 50)], now: noon))
        let tense = try #require(StressEstimate(hrv: habit + [MetricSample(timestamp: hours(-1), value: 28)], now: noon))
        #expect(calm.level < 5 && calm.word == "Bas")
        #expect(abs(usual.level - StressEstimate.usual) < 3 && usual.word == "Habituel")
        #expect(tense.level > 95 && tense.word == "Très élevé")
    }

    @Test("Un relevé de jour se compare aux relevés de jour, pas à ceux de la nuit")
    func stressFollowsTheClock() throws {
        // 90 ms la nuit et 40 ms le jour, sur trente jours : 40 ms à midi est tout à fait habituel.
        let rhythm = (1...29).flatMap { day in
            [(-24.0, 38.0), (-23, 42), (-12, 88), (-11, 92)].map { MetricSample(timestamp: hours(Double(1 - day) * 24 + $0.0), value: $0.1) }
        }
        let value = try #require(StressEstimate(hrv: rhythm + [MetricSample(timestamp: hours(-0.5), value: 40)], now: noon))
        #expect(abs(value.level - StressEstimate.usual) < 5, "\(value.level)")
    }

    @Test("Sans relevé récent, sans historique ou juste après une séance : pas d'estimation")
    func stressMissing() {
        let low = MetricSample(timestamp: hours(-1), value: 28)
        #expect(StressEstimate(hrv: habit.filter { $0.timestamp < hours(-13) }, now: noon) == nil)
        #expect(StressEstimate(hrv: [low], now: noon) == nil)
        #expect(StressEstimate(hrv: habit + [low], efforts: [DateInterval(start: hours(-2.5), end: hours(-1.5))], now: noon) == nil)
    }

    private func share(_ energy: DayEnergy?) -> DayShare {
        let calendar = Calendar.current
        let nights = (1...40).map { back -> WellnessDay in
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -back, to: noon)!)
            var value = WellnessDay(day: day, sleepSeconds: 7.5 * 3_600, hrv: back % 2 == 0 ? 48 : 52, restingHeart: 50)
            value.wokeAt = day.addingTimeInterval(7 * 3_600)
            return value
        }
        return DayShare(computed: hours(-1), energy: energy, fatigue: 40, ratio: 1.2, form: -4, wellness: nights, imperial: false)
    }

    @Test("Le jour même, l'énergie est celle de l'app ; une nouvelle nuit donne un nouveau départ")
    func energy() throws {
        let calendar = Calendar.current, known = DayEnergy(morning: 72, wokeAt: hours(-5), efforts: [.init(end: hours(-2), points: 10)])
        let value = share(known)
        #expect(value.energy(fresh: [], now: noon) == known)
        let next = calendar.date(byAdding: .day, value: 1, to: noon)!
        #expect(value.energy(fresh: [], now: next) == nil)
        var night = WellnessDay(day: calendar.startOfDay(for: next), sleepSeconds: 8 * 3_600, hrv: 51, restingHeart: 50)
        night.wokeAt = next.addingTimeInterval(-4 * 3_600)
        let fresh = try #require(value.energy(fresh: [night], now: next))
        #expect(fresh.wokeAt == night.wokeAt && fresh.efforts.isEmpty)
        #expect((60...100).contains(fresh.morning))
    }

    @Test("Sans séance, la fatigue s'estompe, puis disparaît après une semaine")
    func fatigue() throws {
        let value = share(nil), calendar = Calendar.current
        #expect(value.fatigue(now: noon)?.value == 40)
        let later = try #require(value.fatigue(now: calendar.date(byAdding: .day, value: 7, to: noon)!))
        #expect(abs(later.value - 40 * exp(-1)) < 0.001 && (later.ratio ?? 9) < 1.2)
        #expect(value.fatigue(now: calendar.date(byAdding: .day, value: 8, to: noon)!) == nil)
    }

    @Test("Le même contenu n'est pas réécrit le même jour, et se relit à l'identique")
    func unchanged() throws {
        let value = share(DayEnergy(morning: 72, wokeAt: hours(-5), efforts: []))
        var later = value
        later.computed = noon
        #expect(later.matches(value))
        later.computed = Calendar.current.date(byAdding: .day, value: 1, to: noon)!
        #expect(!later.matches(value))
        #expect(try JSONDecoder().decode(DayShare.self, from: JSONEncoder().encode(value)) == value)
    }

    /// Nuits de la durée donnée, couchées à 23 h, la plus récente finissant le jour même.
    private func nights(_ count: Int, asleep: Double = 8, awake: Double = 5, lastBed: Double = 23) -> [SleepRecoveryMath.SleepSegment] {
        (0..<count).flatMap { back -> [SleepRecoveryMath.SleepSegment] in
            let bed = Calendar.current.startOfDay(for: noon).addingTimeInterval((-Double(back) * 24 - 24 + (back == 0 ? lastBed : 23)) * 3_600)
            let turn = bed.addingTimeInterval(asleep * 1_800), again = turn.addingTimeInterval((back == 0 ? awake : 5) * 60)
            return [.init(start: bed, end: turn, stageName: "profond", sourceName: "Montre"),
                    .init(start: turn, end: again, stageName: "éveillé", sourceName: "Montre"),
                    .init(start: again, end: again.addingTimeInterval(asleep * 1_800), stageName: "paradoxal", sourceName: "Montre")]
        }
    }

    @Test("Une nuit complète, régulière et continue vaut 100 ; chaque défaut retire sa part")
    func sleep() throws {
        func score(_ segments: [SleepRecoveryMath.SleepSegment], hrv: [MetricSample] = []) throws -> Int { try #require(SleepNight(segments, hrv: hrv, now: noon)).score }
        let full = try #require(SleepNight(nights(14), now: noon))
        #expect(full.score == 100 && full.asleep == 8 * 3_600 && full.word == "excellent")
        #expect(full.phases.map(\.stage) == [.deep, .awake, .rem])
        #expect(try score(nights(1)) == 100)
        let broken = try score(nights(14, awake: 90)), shifted = try score(nights(14, lastBed: 25.5))
        #expect((85..<100).contains(broken) && (75..<85).contains(shifted))
        #expect(SleepNight(nights(3).filter { $0.end < hours(-20) }, now: noon) == nil)
    }

    @Test("Une nuit courte ne peut pas avoir un bon score, même régulière")
    func shortSleep() throws {
        let usual = nights(14).filter { $0.end < hours(-24) }
        let short = nights(1, asleep: 4.5, lastBed: 25)
        let night = try #require(SleepNight(usual + short, now: noon))
        #expect(night.asleep == 4.5 * 3_600 && night.score <= 55)
    }

    @Test("Une variabilité nocturne basse retire au plus dix points")
    func nightRecovery() throws {
        let segments = nights(14), beds = segments.filter { $0.stageName == "profond" }.map(\.start)
        func samples(_ last: Double) -> [MetricSample] { beds.enumerated().map { MetricSample(timestamp: $1.addingTimeInterval(3_600), value: $0 == 0 ? last : $0 % 2 == 0 ? 48 : 52) } }
        #expect(try #require(SleepNight(segments, hrv: samples(50), now: noon)).score == 100)
        #expect(try #require(SleepNight(segments, hrv: samples(25), now: noon)).score == 90)
    }
}
