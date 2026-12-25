import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Favoris et état du ciel")
struct FavoritesWeatherTests {
    private func session(_ id: UUID = UUID(), days: Double = 0, health: String? = nil) -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_750_000_000 + days * 86_400)
        var value = RunningSession(id: id, startDate: start, endDate: start.addingTimeInterval(1_800), sourceDevice: "watch")
        value.healthKitUUID = health
        return value
    }

    @Test func favorite_survives_import_and_storage() throws {
        let health = UUID(), other = session(days: 3)
        var list = FavoriteList()
        let added = list.toggle(.session(session(health: health.uuidString.lowercased())))
        #expect(added)
        // La même séance, revenue de Santé sous son autre identifiant.
        let imported = HistoryEntry.session(session(health))
        #expect(list.contains(imported))
        list.toggle(.session(other))
        #expect(list.entries(in: [imported]).map(\.startDate) == [other.startDate, imported.startDate])
        #expect(list.entries(in: [imported]).last == imported)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FavoriteStore(directory: folder)
        try store.save(list)
        #expect(FavoriteStore(directory: folder).load().items.count == 2)
        let kept = list.toggle(imported)
        #expect(!kept)
        #expect(!list.contains(imported) && list.items.count == 1)
    }

    @Test func unreadable_favorites_are_set_aside() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FavoriteStore(directory: folder)
        try Data("abîmé".utf8).write(to: folder.appendingPathComponent("favorites.json"))
        #expect(store.load().items.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("illisible") })
    }

    @Test func sky_conditions() {
        #expect(WeatherCondition(code: "wmo-0") == .clear)
        #expect(WeatherCondition(code: "wmo-2") == .partlyCloudy)
        #expect(WeatherCondition(code: "wmo-81") == .rain)
        #expect(WeatherCondition(code: "partlycloudy") == .partlyCloudy)
        #expect(WeatherCondition(code: "unknown") == nil)
        #expect(WeatherCondition(code: "wmo-42") == nil)
    }

    @Test func day_and_night() throws {
        let format = ISO8601DateFormatter()
        let noon = try #require(format.date(from: "2026-06-21T11:50:00Z")), midnight = try #require(format.date(from: "2026-06-21T23:50:00Z"))
        // Paris au solstice : 90 − 48,86 + 23,44 = 64,6° au plus haut.
        #expect(abs(SolarMath.elevation(date: noon, latitude: 48.86, longitude: 2.35) - 64.6) < 1)
        #expect(SolarMath.elevation(date: midnight, latitude: 48.86, longitude: 2.35) < -15)
    }
}
