import Foundation
import Testing
import iWorkoutShared

@Suite("SleepFigures")
struct SleepFiguresTests {
    private let midnight = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
    private func at(_ minutes: Double) -> Date { midnight.addingTimeInterval(minutes * 60) }
    private func part(_ stage: String, _ from: Double, _ to: Double) -> SleepRecoveryMath.SleepSegment {
        .init(start: at(from), end: at(to), stageName: stage, sourceName: "Montre")
    }

    /// Éveillé 10 min, puis deux cycles séparés par un réveil de 6 min.
    private var night: [SleepRecoveryMath.SleepSegment] {
        [part("éveillé", -30, -20), part("essentiel", -20, 10), part("profond", 10, 70), part("paradoxal", 70, 90), part("éveillé", 90, 96),
         part("essentiel", 96, 186), part("paradoxal", 186, 216), part("éveillé", 216, 220)]
    }

    private func figures(_ segments: [SleepRecoveryMath.SleepSegment], heart: [MetricSample] = []) throws -> SleepFigures {
        let episode = try #require(SleepRecoveryMath.episodes_from_segments(segments).first)
        return try #require(SleepFigures(night: episode, segments: segments, heart: heart))
    }

    @Test("Horaires, réveils et phases d'une nuit sans temps au lit")
    func plain() throws {
        let value = try figures(night)
        #expect(!value.hasBedRecord && value.bedtime == at(-30) && value.rise == at(220))
        #expect(value.fellAsleep == at(-20) && value.wokeUp == at(216) && value.latency == 600)
        #expect(value.asleep == 230 * 60 && abs(value.efficiency - 230.0 / 250) < 0.0001)
        // Les éveils d'avant l'endormissement et d'après le réveil définitif ne sont pas des réveils.
        #expect(value.wakes == [DateInterval(start: at(90), end: at(96))] && value.awakeAfterSleep == 360)
        #expect(value.longestStretch == 120 * 60 && value.firstDeep == 1_800 && value.firstREM == 5_400 && value.cycles == 2)
        let core = try #require(value.stages.first { $0.stage == .core })
        #expect(core.seconds == 7_200 && core.count == 2 && core.longest == 5_400 && abs((core.share ?? 0) - 120.0 / 230) < 0.0001)
        #expect(value.stages.first { $0.stage == .awake }?.share == nil)
    }

    @Test("Le temps au lit donne le coucher et le lever ; un temps sans rapport est ignoré")
    func bed() throws {
        let value = try figures(night + [part("au lit", -45, 230), part("au lit", -900, -600)])
        #expect(value.hasBedRecord && value.bedtime == at(-45) && value.rise == at(230) && value.latency == 1_500)
        #expect(value.inBed == 275 * 60 && value.asleep == 230 * 60)
        #expect(try figures(night + [part("au lit", -600, 230)]).hasBedRecord == false)
    }

    @Test("La FC est rangée dans la phase où elle a été mesurée")
    func heart() throws {
        let beats = [(20.0, 48.0), (40, 50), (80, 60), (92, 75)].map { MetricSample(timestamp: at($0.0), value: $0.1) }
        let value = try figures(night, heart: beats)
        func mean(_ stage: SleepNight.Stage) -> Double? { value.stages.first { $0.stage == stage }?.heart }
        #expect(mean(.deep) == 49 && mean(.rem) == 60 && mean(.awake) == 75 && mean(.core) == nil)
        let range = try #require(SleepRange(beats + [MetricSample(timestamp: at(1), value: .nan)]))
        #expect(range.low.value == 48 && range.high.timestamp == at(92) && range.mean == 58.25 && range.count == 4)
        #expect(SleepRange([]) == nil)
    }

    @Test("Une nuit par jour de réveil, la plus longue ; les siestes à part")
    func nights() {
        let long = SleepRecoveryMath.Episode(start: at(-60), end: at(420), stageSeconds: [:], sourceName: "M")
        let second = SleepRecoveryMath.Episode(start: at(500), end: at(700), stageSeconds: [:], sourceName: "M")
        let nap = SleepRecoveryMath.Episode(start: at(840), end: at(870), stageSeconds: [:], sourceName: "M")
        let nights = SleepFigures.nights([nap, second, long])
        #expect(nights == [long])
        #expect(SleepFigures.naps(around: long, in: [long, second, nap], excluding: nights) == [second, nap])
        #expect(SleepFigures.clock(long.start, wakingDay: long.end) == -3_600)
    }

    @Test("Le détail du score retrouve le score, et une ancienne nuit sans détail se relit")
    func criteria() throws {
        let segments = night + [part("essentiel", 220, 480)], value = try #require(SleepNight(segments, now: at(700)))
        let parts = try #require(value.criteria), weight = parts.reduce(0) { $0 + $1.weight }
        let whole = parts.reduce(0) { $0 + $1.weight * $1.value } / weight
        #expect(parts.first?.kind == .duration && Int((100 * min(whole, 0.5 + 0.5 * parts[0].value)).rounded()) == value.score)
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        old["criteria"] = nil
        #expect(try JSONDecoder().decode(SleepNight.self, from: JSONSerialization.data(withJSONObject: old)).criteria == nil)
    }

    @Test("La saturation des nuits déjà enregistrées de 0 à 1 s'affiche en pourcentage")
    func oxygen() throws {
        let episode = SleepRecoveryMath.Episode(start: at(0), end: at(400), stageSeconds: [:], sourceName: "M")
        let report = SleepRecoveryMath.night_report(episode: episode, heartRateSamples: [], hrvSdnnSamples: [], respiratoryRateSamples: [], spo2Samples: [])
        let detail = NightDetail(report: report, segments: [], wakeCount: 0, wakeTotalSeconds: 0, heartRateSamples: [], hrvSdnnSamples: [], respiratoryRateSamples: [],
                                 spo2Samples: [MetricSample(timestamp: at(1), value: 0.96), MetricSample(timestamp: at(2), value: 97)], wristTemperatureCelsiusSamples: [])
        #expect(detail.oxygenSamples.map(\.value) == [96, 97])
    }

    @Test("Un sommeil sans phase dans Santé reste visible, pour toute sa durée")
    func unstagedSleep() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func part(_ from: Double, _ to: Double, _ stage: String) -> SleepRecoveryMath.SleepSegment {
            .init(start: start + from * 3_600, end: start + to * 3_600, stageName: stage, sourceName: "Montre")
        }
        let segments = [part(0, 4, "essentiel"), part(4, 5, "profond"), part(5, 6, "paradoxal"),
                        part(7, 8, "non spécifié"), part(8, 8.1, "éveillé"), part(8.1, 9.5, "non spécifié")]
        let night = try #require(SleepRecoveryMath.episodes_from_segments(segments).first)
        let figures = try #require(SleepFigures(night: night, segments: segments))
        let unstaged = try #require(figures.stages.first { $0.stage == .asleep })
        #expect(abs(unstaged.seconds - 2.4 * 3_600) < 1 && unstaged.count == 2)
        // Les parts couvrent tout le temps de sommeil affiché.
        #expect(abs(figures.stages.compactMap(\.share).reduce(0, +) - 1) < 0.001)
        let score = try #require(SleepNight(segments, now: night.end))
        #expect(score.phases.filter { $0.stage == .asleep }.count == 2)
    }
}
