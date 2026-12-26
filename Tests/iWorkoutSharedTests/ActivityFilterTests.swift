import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Recherche de séances et suppressions dans Santé")
struct ActivityFilterTests {
    private var utc: Calendar { var value = Calendar(identifier: .gregorian); value.timeZone = .gmt; return value }

    private func facts(hour: Double = 8, meters: Double? = 10_000, weather: String? = "wmo-61", grass: Double? = nil) -> ActivityFacts {
        let start = Date(timeIntervalSince1970: 1_750_000_000 - 1_750_000_000.truncatingRemainder(dividingBy: 86_400) + hour * 3_600)
        let sky = weather.map { code in
            WeatherSnapshot(observedAt: start, fetchedAt: start, latitude: 48.85, longitude: 2.35, temperatureCelsius: 12, apparentTemperatureCelsius: 11,
                            humidity: nil, windSpeedMs: nil, windGustMs: nil, windFromDegrees: nil, conditionCode: code, symbolName: "", source: .openMeteoArchive)
        }
        let air = grass.map { AirSnapshot(observedAt: start, fetchedAt: start, europeanAQI: nil, pollen: [.grass: .init(hour: $0, dayMean: $0)]) }
        return ActivityFacts(sport: "Course en extérieur", start: start, meters: meters, seconds: 3_000, pace: 300,
                             conditions: SessionConditions(weather: sky, air: air), place: "Paris / Vincennes")
    }

    @Test func an_empty_filter_keeps_everything() {
        #expect(!ActivityFilter().isActive)
        #expect(ActivityFilter().matches(facts(meters: nil, weather: nil)))
    }

    @Test func every_criterion_must_be_met() {
        var filter = ActivityFilter()
        filter.sports = ["Course à pied", "Marche"]
        filter.distance = Bounds(low: 8_000, high: 12_000)
        filter.duration = Bounds(high: 3_600)
        filter.pace = Bounds(low: 270, high: 330)
        filter.skies = [.rain]
        filter.temperature = Bounds(low: 10)
        filter.cities = ["Vincennes"]
        #expect(filter.count == 7)
        #expect(filter.matches(facts()))
        #expect(!filter.matches(facts(meters: 5_000)))
        #expect(!filter.matches(facts(weather: "wmo-0")))
        filter.photos = true
        #expect(!filter.matches(facts()))
    }

    @Test func shoes_worn_or_used_by_default() {
        let pair = Gear(kind: .shoes, model: "A", startDate: Date(timeIntervalSince1970: 1_000_000)), other = Gear(kind: .shoes, model: "B")
        var locker = GearLocker()
        locker.save(pair, sports: ["Course à pied"])
        locker.save(other, sports: [])
        let key = UUID(), date = Date(timeIntervalSince1970: 2_000_000)
        #expect(locker.gear(.shoes, key: nil, activity: "Course en extérieur", on: date)?.id == pair.id)
        #expect(locker.gear(.shoes, key: key, activity: "Marche", on: date) == nil)
        locker.assign(other.id, kind: .shoes, to: [key])
        #expect(locker.gear(.shoes, key: key, activity: "Course en extérieur", on: date)?.id == other.id)

        var filter = ActivityFilter()
        filter.shoes = [pair.id]
        #expect(filter.count == 1)
        var value = facts()
        #expect(!filter.matches(value))
        value.shoes = other.id
        #expect(!filter.matches(value))
        filter.shoes.insert(other.id)
        #expect(filter.matches(value))
    }

    @Test func an_unknown_value_never_matches() {
        var filter = ActivityFilter()
        filter.distance = Bounds(high: 20_000)
        #expect(!filter.matches(facts(meters: nil)))
        filter = ActivityFilter()
        filter.skies = Set(ActivityFilter.Sky.allCases)
        #expect(!filter.matches(facts(weather: nil)))
    }

    @Test func hours_can_cross_midnight() {
        var filter = ActivityFilter()
        filter.hours = Bounds(low: 22, high: 5)
        #expect(filter.matches(facts(hour: 23.5), calendar: utc))
        #expect(filter.matches(facts(hour: 4), calendar: utc))
        #expect(!filter.matches(facts(hour: 12), calendar: utc))
        filter.hours = Bounds(low: 6)
        #expect(filter.matches(facts(hour: 8), calendar: utc))
    }

    @Test func bounds_in_the_wrong_order_still_work() {
        #expect(Bounds(low: 12, high: 8).contains(10))
        #expect(!Bounds(low: 12, high: 8).contains(13))
    }

    @Test func only_high_pollen_is_kept() {
        var filter = ActivityFilter()
        filter.highPollen = true
        #expect(filter.matches(facts(grass: 200)))
        #expect(!filter.matches(facts(grass: 0)))
        #expect(!filter.matches(facts()))
    }

    // MARK: - Suppressions

    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    private func session(_ source: String, health: UUID? = nil, age: Double = 10, data: String? = nil) -> RunningSession {
        let start = now.addingTimeInterval(-age * 86_400)
        var value = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(1_800), sourceDevice: source)
        value.healthKitUUID = health?.uuidString
        if let data { value.dataSource = data }
        return value
    }

    @Test func a_session_removed_from_health_disappears() {
        let kept = session(HealthWorkoutImporter.sourceDevice), gone = session(HealthWorkoutImporter.sourceDevice)
        let original = UUID(), recorded = session("watch", health: original), removed = session("watch", health: UUID())
        let found = HealthDeletions.find(in: [kept, gone, recorded, removed], present: [kept.id, original], isReadable: true, now: now)
        #expect(found == [gone.id, removed.id])
    }

    @Test func nothing_is_concluded_when_health_is_unreadable() {
        #expect(HealthDeletions.find(in: [session(HealthWorkoutImporter.sourceDevice)], present: [], isReadable: false, now: now) == nil)
    }

    @Test func recent_edited_and_local_sessions_stay() {
        let sessions = [session("watch", health: UUID(), age: 0.5), session("watch"),
                        session(HealthWorkoutImporter.sourceDevice, data: "iworkout-edit"),
                        session(HealthWorkoutImporter.sourceDevice, data: MergedActivities.dataSource)]
        #expect(HealthDeletions.find(in: sessions, present: [], isReadable: true, now: now) == [])
    }

    @Test func conditions_are_read_back_from_disk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder), id = UUID(), other = UUID()
        let source = try #require(facts(grass: 60).conditions)
        try store.save_weather([try #require(source.weather)], for: id)
        try store.save_air(try #require(source.air), for: id)
        try store.save_air(try #require(source.air), for: other)
        let read = store.load_conditions()
        #expect(read[id]?.isComplete == true)
        #expect(read[other]?.weather == nil && read[other]?.air != nil)
    }
}
