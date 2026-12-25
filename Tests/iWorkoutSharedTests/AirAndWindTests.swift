import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Air, pollens et temps face au vent")
struct AirAndWindTests {
    private let start = Date(timeIntervalSince1970: 1_781_049_600) // 10 juin 2026, 0 h UTC
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// 11 m par point toutes les 4 s : nord pendant `north` points, est pendant `east`, puis sud.
    private func track(north: Int, east: Int, south: Int, gapAfter: Int? = nil) -> [GPSSample] {
        var latitude = 48.0, longitude = 2.0, time = start, points: [GPSSample] = []
        for index in 0...(north + east + south) {
            points.append(GPSSample(timestamp: time, latitude: latitude, longitude: longitude, altitude: 0, horizontalAccuracy: 5, speedMs: 2.8))
            if index < north { latitude += 0.0001 } else if index < north + east { longitude += 0.00015 } else { latitude -= 0.0001 }
            time += index == gapAfter ? 600 : 4
        }
        return points
    }

    private func wind(from degrees: Double?, speed: Double? = 4) -> [WeatherSnapshot] {
        [WeatherSnapshot(observedAt: start, fetchedAt: start, latitude: 48, longitude: 2, temperatureCelsius: 10, apparentTemperatureCelsius: 9,
                         windSpeedMs: speed, windFromDegrees: degrees, conditionCode: "clear", symbolName: "sun.max")]
    }

    @Test func everythingButTailwindCountsAsFacing() throws {
        // Vent du nord : de face vers le nord, de côté vers l'est, dans le dos vers le sud.
        let exposure = try #require(WindExposure(points: track(north: 90, east: 60, south: 90), weather: wind(from: 0), pauses: []))
        #expect(abs((exposure.seconds[.front] ?? 0) - 360) < 15)
        #expect(abs((exposure.seconds[.left] ?? 0) - 240) < 25)
        #expect(abs(exposure.behind - 360) < 15)
        #expect(abs(exposure.facing - 600) < 25)
        #expect(abs(exposure.total - 960) < 15)
    }

    @Test func pausesAndGapsAreLeftOut() throws {
        let pause = PauseInterval(start: start.addingTimeInterval(100), end: start.addingTimeInterval(200))
        let paused = try #require(WindExposure(points: track(north: 150, east: 0, south: 0), weather: wind(from: 0), pauses: [pause]))
        #expect(paused.total < 505 && paused.total > 460)
        let gap = try #require(WindExposure(points: track(north: 150, east: 0, south: 0, gapAfter: 50), weather: wind(from: 0), pauses: []))
        #expect(gap.total <= 600)
    }

    @Test func noWindNoFigure() {
        let points = track(north: 90, east: 0, south: 0)
        #expect(WindExposure(points: points, weather: wind(from: nil), pauses: []) == nil)
        #expect(WindExposure(points: points, weather: wind(from: 0, speed: 0.2), pauses: []) == nil)
        #expect(WindExposure(points: points, weather: [], pauses: []) == nil)
        #expect(WindExposure(points: [], weather: wind(from: 0), pauses: []) == nil)
    }

    private func answer(_ columns: [String: [Double?]]) throws -> Data {
        var hourly: [String: Any] = ["time": (0..<24).map { Int(start.timeIntervalSince1970) + $0 * 3_600 }]
        for (name, values) in columns { hourly[name] = values.map { $0.map { $0 as Any } ?? NSNull() } }
        return try JSONSerialization.data(withJSONObject: ["hourly": hourly])
    }

    @Test func readsTheHourAndTheDayMean() throws {
        let grass = (0..<24).map { Double($0) * 4 }
        let data = try answer(["european_aqi": Array(repeating: 28, count: 24), "pm2_5": Array(repeating: 3.2, count: 24), "grass_pollen": grass,
                               "birch_pollen": Array(repeating: 0, count: 24), "olive_pollen": Array(repeating: nil, count: 24)])
        let air = try #require(AirQualityService.parse(data, at: start.addingTimeInterval(14 * 3_600 + 600), calendar: utc))
        #expect(air.observedAt == start.addingTimeInterval(14 * 3_600))
        #expect(air.quality == .fair)
        #expect(air[.grass] == .init(hour: 56, dayMean: 46))
        #expect(air[.olive] == nil && air[.birch]?.dayMean == 0)
        #expect(air.worstPollen?.species == .grass && air.worstPollen?.level == .moderate)
        #expect(air.species.map(\.level) == [.moderate, .none])
        #expect(try JSONDecoder().decode(AirSnapshot.self, from: JSONEncoder().encode(air)) == air)
    }

    @Test func emptyAnswerIsKeptButErrorsAreNot() throws {
        let empty = try #require(AirQualityService.parse(try answer(["european_aqi": Array(repeating: nil, count: 24)]), at: start, calendar: utc))
        #expect(!empty.hasData && empty.quality == nil && empty.worstPollen == nil)
        #expect(AirQualityService.parse(Data(#"{"error":true,"reason":"x"}"#.utf8), at: start, calendar: utc) == nil)
    }

    @Test func requestHidesTheExactPosition() throws {
        let url = try #require(AirQualityService.url(latitude: 48.123456, longitude: 2.987654, at: start, calendar: utc)).absoluteString
        #expect(url.contains("latitude=48.12&") && url.contains("longitude=2.99&"))
        #expect(url.contains("start_date=2026-06-10&end_date=2026-06-10"))
    }

    @Test func levelsFollowTheirThresholds() {
        #expect([0.2, 5, 20, 50, 150].map { PollenSpecies.grass.level(dayMean: $0) } == PollenLevel.allCases)
        #expect(PollenSpecies.olive.level(dayMean: 500) == .high)
        #expect([19, 39, 59, 79, 99, 130].map { AirQualityLevel($0) } == AirQualityLevel.allCases)
    }

    @Test func airIsStoredNextToTheSession() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder), id = UUID()
        #expect(store.load_air(for: id) == nil)
        let air = AirSnapshot(observedAt: start, fetchedAt: start, europeanAQI: 42, pollen: [.birch: .init(hour: 80, dayMean: 75)])
        try store.save_air(air, for: id)
        #expect(store.load_air(for: id) == air)
        #expect(store.load_all().isEmpty)
    }
}
