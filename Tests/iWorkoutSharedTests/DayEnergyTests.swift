import Foundation
import Testing
@testable import iWorkoutShared

private let noon = Date(timeIntervalSince1970: 1_797_940_800)
private func gps(_ seconds: Double, _ latitude: Double) -> GPSSample {
    GPSSample(timestamp: noon + seconds, latitude: latitude, longitude: 2, altitude: 0, horizontalAccuracy: 5, speedMs: 3)
}

@Suite("Énergie du jour et condition physique")
struct DayEnergyTests {
    @Test("La barre se vide avec l'éveil et les séances, sans passer sous le plancher")
    func drains() {
        let wake = noon.addingTimeInterval(-6 * 3_600)
        let energy = DayEnergy(morning: 80, wokeAt: wake, efforts: [.init(end: noon.addingTimeInterval(-3_600), points: 15)])
        #expect(energy.level(at: wake) == 80)
        #expect(energy.level(at: noon.addingTimeInterval(-3 * 3_600)) == 71)
        #expect(energy.level(at: noon) == 47)
        #expect(energy.level(at: noon.addingTimeInterval(40 * 3_600)) == DayEnergy.floor)
        let curve = energy.curve(until: noon)
        #expect(curve.first?.value == 80 && curve.last?.value == 47)
        #expect(zip(curve, curve.dropFirst()).allSatisfy { $0.value >= $1.value })
    }

    @Test("Sans heure de réveil, seules les séances la font baisser")
    func unknownWake() {
        let energy = DayEnergy(morning: 70, wokeAt: nil, efforts: [.init(end: noon, points: 10)])
        #expect(energy.level(at: noon.addingTimeInterval(-60)) == 70)
        #expect(energy.level(at: noon.addingTimeInterval(5 * 3_600)) == 60)
    }

    @Test("Coût d'une séance : proportionnel, borné, nul sans charge")
    func cost() {
        #expect(DayEnergy.points(load: 50, usual: 50) == 12)
        #expect(DayEnergy.points(load: 10_000, usual: 50) == 40)
        #expect(DayEnergy.points(load: .nan, usual: 50) == 0)
        #expect(DayEnergy.points(load: 20, usual: 0) == 12)
    }

    @Test("L'heure du réveil et de la dernière mesure viennent des relevés")
    func measuredTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = calendar.startOfDay(for: noon), start = day.addingTimeInterval(-3_600), end = day.addingTimeInterval(6 * 3_600)
        let days = WellnessBuilder.days(segments: [.init(start: start, end: end, stageName: "essentiel", sourceName: "Montre")],
                                        hrv: [MetricSample(timestamp: day.addingTimeInterval(11 * 3_600), value: 50), MetricSample(timestamp: day.addingTimeInterval(9 * 3_600), value: 48)],
                                        resting: [], respiratory: [], wrist: [], calendar: calendar)
        #expect(days.last?.wokeAt == end)
        #expect(days.last?.measuredAt == day.addingTimeInterval(11 * 3_600))
    }

    @Test("Tendance de condition : progrès, stabilité, historique trop court")
    func fitness() {
        func points(_ values: [Double]) -> [AerobicTrend.Point] {
            values.enumerated().map { AerobicTrend.Point(date: noon.addingTimeInterval(-Double($0.offset) * 7 * 86_400), value: $0.element, runs: 2) }
        }
        #expect(FitnessTrend(points([50, 50, 50, 48, 48, 46, 46, 46, 46]), now: noon)?.direction == .rising)
        #expect(FitnessTrend(points([50, 50, 50, 50, 50, 50.2, 50, 50]), now: noon)?.direction == .steady)
        #expect(FitnessTrend(points([44, 44, 44, 45, 46, 48, 48, 48]), now: noon)?.direction == .falling)
        #expect(FitnessTrend(points([50, 50, 50]), now: noon) == nil)
    }

    @Test("Chaque fiche a une explication en clair")
    func plainGuides() {
        for guide in MetricGuide.all { #expect(guide.plain != guide.definition, "\(guide.id)") }
        #expect(MetricGuide.plainTexts.count + MetricGuide.basicPlainTexts.count == MetricGuide.all.count)
        #expect(Set(MetricGuide.all.map(\.id)).count == MetricGuide.all.count)
    }

    @Test("Chaque libellé avec point info ouvre une fiche de la bibliothèque")
    func guideTitles() {
        for guide in MetricGuide.titles.values { #expect(MetricGuide.find(guide.id) == guide) }
        #expect(MetricGuide.named("Distance") == .distance)
        #expect(MetricGuide.named("Titre inconnu") == nil)
    }
}

@Suite("Côté du vent")
struct WindSideTests {
    @Test("Le côté annoncé suit la direction de course")
    func sides() {
        #expect(WindRelativeMath.side(wind_from: 0, runner_heading: 0) == .front)
        #expect(WindRelativeMath.side(wind_from: 350, runner_heading: 20) == .front)
        #expect(WindRelativeMath.side(wind_from: 90, runner_heading: 0) == .right)
        #expect(WindRelativeMath.side(wind_from: 0, runner_heading: 180) == .back)
        #expect(WindRelativeMath.side(wind_from: 0, runner_heading: 90) == .left)
        #expect(WindRelativeMath.side(wind_from: .nan, runner_heading: 0) == nil)
    }
}

@Suite("Volumes par sport")
struct SportVolumeTests {
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Paris")!
        return value
    }()
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10))! }

    @Test("La marche de l'an dernier compte entière, et les sports sont classés par temps de la période en cours")
    func years() {
        let now = date(2026, 12, 25)
        var all = (1...12).map { SportVolume.Activity(sport: "Marche", date: date(2025, $0, 10), seconds: 90_000, meters: 130_000) }
        all += [.init(sport: "Marche", date: date(2026, 2, 3), seconds: 3_600, meters: 5_000), .init(sport: "Course en extérieur", date: date(2026, 8, 3), seconds: 7_200, meters: 20_000),
                .init(sport: "Yoga", date: date(2026, 8, 4), seconds: 1_800, meters: nil), .init(sport: "Marche", date: date(2024, 8, 4), seconds: 9_999, meters: 9_999)]
        let volumes = SportVolume.compute(all, period: .year, now: now, calendar: calendar)
        #expect(volumes.map(\.sport) == ["Course à pied", "Marche", "Yoga"])
        #expect(volumes[1].previous == 1_560_000 && volumes[1].current == 5_000)
        #expect(volumes[1].buckets[0].previous == 130_000 && volumes[1].buckets[1].current == 5_000)
        #expect(volumes[1].previousToDate == 1_560_000)
        #expect(!volumes[2].usesDistance && volumes[2].current == 1_800)
        let half = SportVolume.compute(all, period: .year, now: date(2026, 3, 1), calendar: calendar)
        #expect(half[0].previousToDate == 260_000)
    }

    @Test("Un mois court ne compte pas deux fois ses derniers jours")
    func months() {
        let now = date(2026, 3, 31)
        let volumes = SportVolume.compute([.init(sport: "Course", date: date(2026, 2, 28), seconds: 60, meters: 100), .init(sport: "Course", date: date(2026, 3, 1), seconds: 60, meters: 200),
                                           .init(sport: "Course", date: date(2026, 3, 31), seconds: 60, meters: 400)], period: .month, now: now, calendar: calendar)
        #expect(volumes[0].previous == 100 && volumes[0].current == 600)
        #expect(volumes[0].buckets[30].current == 400)
        let rolling = SportVolume.compute([.init(sport: "Course", date: date(2025, 4, 1), seconds: 60, meters: 7), .init(sport: "Course", date: date(2025, 3, 31), seconds: 60, meters: 3)],
                                          period: .rolling, now: now, calendar: calendar)
        #expect(rolling[0].current == 7 && rolling[0].previous == 3)
    }
}

@Suite("Fusion, empreintes et vidéo")
struct MergeAndReplayTests {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Les originales d'une fusion sont masquées puis reviennent")
    func merges() throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        var a = RunningSession(id: UUID(), startDate: noon, endDate: noon + 60, sourceDevice: "watch")
        a.healthKitUUID = UUID().uuidString.lowercased()
        let b = RunningSession(id: UUID(), startDate: noon + 100, endDate: noon + 160, sourceDevice: "watch"), c = RunningSession(id: UUID(), startDate: noon, endDate: noon + 9, sourceDevice: "watch")
        let store = MergedActivityStore(directory: directory)
        var list = store.load()
        let id = UUID()
        list.add(MergedActivity(id: id, entries: [.session(a), .session(b)]))
        try store.save(list)
        var loaded = store.load()
        #expect(loaded == list && loaded.item(id)?.count == 2)
        #expect(loaded.visible([a, b, c]).map(\.id) == [c.id])
        #expect(loaded.hidden.contains(a.healthKitUUID!.uppercased()))
        loaded.remove(id)
        #expect(loaded.visible([a, b, c]).count == 3)
    }

    @Test("Une séance illisible attend avant d'être redemandée, de plus en plus longtemps")
    func failures() async {
        let directory = folder(), id = UUID()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("digests.plist"), store = DigestStore(url: url)
        await store.fail(id, stamp: "a", now: noon)
        await store.flush()
        let reopened = DigestStore(url: url)
        #expect(await reopened.waiting(now: noon + 60)[id] == "a")
        #expect(await reopened.waiting(now: noon + 3_700).isEmpty)
        await reopened.fail(id, stamp: "a", now: noon + 3_700)
        #expect(await reopened.waiting(now: noon + 3_700 + 3 * 3_600)[id] == "a")
    }

    @Test("La vidéo saute les pauses et finit sur les totaux de la séance")
    func replay() throws {
        var session = RunningSession(id: UUID(), startDate: noon, endDate: noon + 1_000, sourceDevice: "watch")
        session.activityTypeName = "Course"
        // 400 s de course, 200 s de pause sur place, 400 s de course.
        session.gpsPoints = (0...40).map { gps(Double($0) * 10, 48 + Double($0) * 0.00027) } + (60...100).map { gps(Double($0) * 10, 48 + Double($0 - 20) * 0.00027) }
        session.pauses = [PauseInterval(start: noon + 400, end: noon + 600)]
        session.activeDuration = 800
        session.distanceMeters = 2_400
        let replay = try #require(RouteReplay(session, frames: 81))
        #expect(replay.frames.count == 81)
        #expect(replay.frames.last?.activeSeconds == 800)
        #expect(abs((replay.frames.last?.meters ?? 0) - 2_400) < 1)
        #expect(zip(replay.frames, replay.frames.dropFirst()).allSatisfy { ($0.meters ?? 0) <= ($1.meters ?? 0) + 0.01 && $0.position.latitude <= $1.position.latitude + 1e-9 })
        #expect(abs(replay.frames[40].position.latitude - 48.0108) < 0.0004)
        #expect(RouteReplay(RunningSession(id: UUID(), startDate: noon, endDate: noon + 9, sourceDevice: "watch"), frames: 10) == nil)
    }
}
