import Foundation
import Testing
import iWorkoutShared

@Suite("Sérialisation")
struct SerializationTests {

    /// Séance de référence avec l'ensemble des champs peuplés.
    private func make_session() -> RunningSession {
        var session = RunningSession(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_003_600),
            sourceDevice: "watch"
        )
        session.activeDuration = 3300
        session.distanceMeters = 8250
        session.pauses = [
            PauseInterval(start: Date(timeIntervalSince1970: 1_700_001_000), end: Date(timeIntervalSince1970: 1_700_001_300))
        ]
        session.gpsPoints = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 1_700_000_010), latitude: 48.85, longitude: 2.35, altitude: 35, horizontalAccuracy: 8, speedMs: 3.2),
            GPSSample(timestamp: Date(timeIntervalSince1970: 1_700_000_020), latitude: 48.8501, longitude: 2.3501, altitude: 35, horizontalAccuracy: 9, speedMs: 3.4)
        ]
        session.rejectedPointCount = 7
        session.gpsGaps = [6.5]
        session.heartRateSamples = [MetricSample(timestamp: Date(timeIntervalSince1970: 1_700_000_060), value: 152)]
        session.powerSamples = [MetricSample(timestamp: Date(timeIntervalSince1970: 1_700_000_060), value: 285)]
        session.cadenceSamples = [MetricSample(timestamp: Date(timeIntervalSince1970: 1_700_000_060), value: 172)]
        session.paceSamples = [MetricSample(timestamp: Date(timeIntervalSince1970: 1_700_000_060), value: 310)]
        session.avgHeartRate = 158
        session.maxHeartRate = 176
        session.avgPower = 271
        session.maxPower = 320
        session.avgCadence = 170
        session.maxCadence = 181
        session.maxSpeedKmh = 18.4
        session.activeEnergyKcal = 610
        session.totalEnergyKcal = 745
        session.zoneSeconds = [2: 1200, 3: 1500, 4: 600]
        session.weather = [
            WeatherSnapshot(
                observedAt: Date(timeIntervalSince1970: 1_700_000_000),
                fetchedAt: Date(timeIntervalSince1970: 1_700_000_005),
                latitude: 48.85, longitude: 2.35,
                temperatureCelsius: 12.5, apparentTemperatureCelsius: 11.0,
                humidity: 0.62, windSpeedMs: 5.5, windGustMs: 9.0,
                windFromDegrees: 250, conditionCode: "partlyCloudy", symbolName: "cloud.sun.fill"
            )
        ]
        session.gpsQuality = GPSQualityReport(
            validPointCount: 3200, rejectedPointCount: 7,
            meanAccuracy: 9.5, medianAccuracy: 8.0, worstAccuracy: 28,
            interruptionCount: 1, longestGapSeconds: 6.5, level: .good
        )
        session.completedAt = Date(timeIntervalSince1970: 1_700_003_610)
        return session
    }

    @Test("RunningSession : aller-retour JSON identique")
    func session_roundtrip() throws {
        let original = make_session()
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(RunningSession.self, from: data)
        #expect(decoded == original)
    }

    @Test("AppSettings : aller-retour JSON et valeurs par défaut")
    func settings_roundtrip() throws {
        let original = AppSettings(maxGPSErrorMeters: 25, weatherRefreshMinutes: 15)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded == original)
        #expect(decoded.maxGPSErrorMeters == 25)

        let defaults = AppSettings()
        #expect(defaults.maxGPSErrorMeters == 30)
        #expect(defaults.heartRateZones.zones.count == 5)
    }

    @Test("WeatherSnapshot : direction de déplacement conservée après décodage")
    func weather_travel_direction_survives() throws {
        let session = make_session()
        let snapshot = try #require(session.weather.first)
        #expect(snapshot.travelDirectionDegrees == 70) // provenance 250° → déplacement 70°

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WeatherSnapshot.self, from: data)
        #expect(decoded.travelDirectionDegrees == 70)
    }
    @Test("La provenance du compteur de pas est sauvegardée et décodée")
    func step_count_provenance_roundtrip() throws {
        var session = make_session()
        session.stepCountSource = .healthKit
        session.totalSteps = 1200
        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(RunningSession.self, from: encoded)
        #expect(decoded.stepCountSource == .healthKit)
        #expect(decoded.totalSteps == 1200)
    }
}
