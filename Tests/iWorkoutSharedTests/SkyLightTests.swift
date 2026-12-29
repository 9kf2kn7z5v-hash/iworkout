import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Lumière du ciel")
struct SkyLightTests {
    private func light(_ iso: String) -> SkyLight {
        SkyLight(date: ISO8601DateFormatter().date(from: iso)!, latitude: 48.8, longitude: 2.4)
    }

    /// Paris, 29 décembre : lever vers 8 h 45, coucher vers 17 h 01 (heure locale, UTC+1).
    @Test func winterDay() {
        #expect(light("2026-12-29T02:00:00Z") == .night)
        #expect(light("2026-12-29T08:00:00Z") == .golden)
        #expect(light("2026-12-29T12:00:00Z") == .day)
        #expect(light("2026-12-29T15:45:00Z") == .golden)
        #expect(light("2026-12-29T17:00:00Z") == .night)
    }

    /// Même seuil que l'icône : jamais une lune sur un ciel de jour.
    @Test func agreesWithIcon() {
        for hour in 0..<96 {
            let date = Date(timeIntervalSince1970: 1_782_000_000 + Double(hour) * 900)
            let night = SolarMath.elevation(date: date, latitude: 48.8, longitude: 2.4) < -0.8
            #expect((SkyLight(date: date, latitude: 48.8, longitude: 2.4) == .night) == night)
        }
    }
}
