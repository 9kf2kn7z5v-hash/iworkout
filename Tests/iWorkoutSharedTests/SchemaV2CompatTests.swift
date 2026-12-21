import Foundation
import Testing
import iWorkoutShared

/// Vérifie que les séances et paramètres enregistrés avec le schéma v1 se décodent
/// correctement dans le modèle v2 (nouveaux champs à valeurs par défaut), sans perte.
@Suite("Schéma v2 rétrocompatible")
struct SchemaV2CompatTests {

    /// JSON minimaliste d'une séance v1 (seules les clés du schéma original).
    private static let v1SessionJSON = """
    {
      "id": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
      "schemaVersion": 1,
      "revision": 3,
      "startDate": 787000000.0,
      "endDate": 787000600.0,
      "totalDuration": 600.0,
      "activeDuration": 590.0,
      "pauses": [
        {"start": 787000100.0, "end": 787000110.0}
      ],
      "distanceMeters": 8000.0,
      "gpsPoints": [],
      "rejectedPointCount": 2,
      "gpsGaps": [6.0],
      "heartRateSamples": [{"timestamp": 787000010.0, "value": 152.0}],
      "powerSamples": [],
      "cadenceSamples": [],
      "paceSamples": [{"timestamp": 787000010.0, "value": 300.0}],
      "avgHeartRate": 155.0,
      "maxHeartRate": 170.0,
      "avgPower": null,
      "maxPower": null,
      "avgCadence": 171.0,
      "maxCadence": 178.0,
      "maxSpeedKmh": 19.5,
      "activeEnergyKcal": 420.0,
      "totalEnergyKcal": 700.0,
      "zoneSeconds": {"1": 100.0, "2": 300.0, "3": 190.0},
      "heartRateZones": {
        "zones": [
          {"index": 1, "name": "Récupération", "upperBoundBpm": 120},
          {"index": 2, "name": "Endurance", "upperBoundBpm": 140},
          {"index": 3, "name": "Aérobie", "upperBoundBpm": 158},
          {"index": 4, "name": "Seuil", "upperBoundBpm": 172},
          {"index": 5, "name": "Maximal", "upperBoundBpm": 220}
        ]
      },
      "weather": [],
      "gpsQuality": null,
      "sourceDevice": "watch",
      "isInterrupted": false,
      "completedAt": 787000601.0
    }
    """

    @Test("Séance v1 : décodée sans erreur, données d'origine conservées")
    func v1_session_decodes() throws {
        let data = Data(Self.v1SessionJSON.utf8)
        let session = try JSONDecoder().decode(RunningSession.self, from: data)
        #expect(session.schemaVersion == 1, "la version stockée est conservée telle quelle")
        #expect(session.revision == 3)
        #expect(abs(session.distanceMeters - 8000) < 0.001)
        #expect(session.heartRateSamples.count == 1)
        #expect(abs((session.avgHeartRate ?? 0) - 155) < 0.001)
        #expect(session.pauses.count == 1)
        #expect(session.sourceDevice == "watch")
        #expect(session.completedAt != nil)
    }

    @Test("Séance v1 : nouveaux champs v2 à leurs valeurs par défaut")
    func v1_session_new_fields_default() throws {
        let data = Data(Self.v1SessionJSON.utf8)
        let session = try JSONDecoder().decode(RunningSession.self, from: data)
        #expect(session.name == nil)
        #expect(session.intent == nil)
        #expect(session.activityTypeName == "Course à pied")
        #expect(session.locationTypeName == "Extérieur")
        #expect(session.appVersion == nil)
        #expect(session.dataSource == "healthkit-live")
        #expect(session.distanceSamples.isEmpty)
        #expect(session.stepCountSamples.isEmpty)
        #expect(session.strideLengthSamples.isEmpty)
        #expect(session.minHeartRate == nil)
        #expect(session.totalSteps == nil)
        #expect(session.deviceInfo == nil)
        #expect(session.connectivitySamples.isEmpty)
        #expect(session.watchBatteryStart == nil)
        #expect(session.mediaEvents.isEmpty)
        #expect(session.vo2maxAtDate == nil)
    }

    @Test("Séance v2 : round-trip encode/décode complet")
    func v2_session_roundtrip() throws {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(600), sourceDevice: "watch")
        session.schemaVersion = RunningSession.currentSchemaVersion
        session.name = "Sortie test"
        session.intent = .threshold
        session.distanceSamples = SplitTestFactory.distance_series(start: start, durationSeconds: 600, speedMs: 5)
        session.deviceInfo = DeviceInfo(
            watchModel: "Watch Series 7",
            watchOSVersion: "26.0",
            phoneModel: nil,
            phoneOSVersion: nil,
            appVersion: "1.0.0",
            appBuild: "1",
            gpsSource: "watch",
            externalSensorsDetected: false
        )
        session.mediaEvents = [
            MediaEvent(
                observedAt: start, endedAt: start.addingTimeInterval(60),
                title: "Titre", artist: "Artiste", album: nil,
                mediaKind: "music", playState: "playing",
                source: "mpnowplaying-center", reliabilityNote: "test"
            )
        ]
        let data = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(RunningSession.self, from: data)
        #expect(decoded.name == "Sortie test")
        #expect(decoded.intent == .threshold)
        #expect(decoded.distanceSamples.count == session.distanceSamples.count)
        #expect(decoded.deviceInfo?.watchModel == "Watch Series 7")
        #expect(decoded.mediaEvents.count == 1)
        #expect(decoded.schemaVersion == 2)
    }

    @Test("Paramètres v1 : décodés avec TRIMP et unités par défaut")
    func v1_settings_decode() throws {
        let json = """
        {
          "maxGPSErrorMeters": 30.0,
          "maxPlausibleSpeedMs": 12.0,
          "jumpToleranceFactor": 2.0,
          "gpsGapThresholdSeconds": 5.0,
          "paceWindowSeconds": 30.0,
          "paceMinDistanceMeters": 20.0,
          "weatherRefreshMinutes": 12,
          "heartRateZones": {
            "zones": [
              {"index": 1, "name": "Récupération", "upperBoundBpm": 120},
              {"index": 2, "name": "Endurance", "upperBoundBpm": 140},
              {"index": 3, "name": "Aérobie", "upperBoundBpm": 158},
              {"index": 4, "name": "Seuil", "upperBoundBpm": 172},
              {"index": 5, "name": "Maximal", "upperBoundBpm": 220}
            ]
          }
        }
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.maxGPSErrorMeters == 30)
        #expect(settings.restingHeartRateBpm == 60)
        #expect(settings.maxHeartRateBpm == 190)
        #expect(settings.trimpGender == .male)
        #expect(settings.unitSystem == .metric)
    }

    @Test("WeatherSnapshot v1 : nouveaux champs météo nil après décodage")
    func v1_weather_snapshot_decode() throws {
        let json = """
        {
          "observedAt": 787000000.0,
          "fetchedAt": 787000010.0,
          "latitude": 48.85,
          "longitude": 2.35,
          "temperatureCelsius": 12.5,
          "apparentTemperatureCelsius": 10.0,
          "humidity": 0.6,
          "windSpeedMs": 5.0,
          "windGustMs": 8.0,
          "windFromDegrees": 270.0,
          "conditionCode": "clear",
          "symbolName": "sun.max"
        }
        """
        let snapshot = try JSONDecoder().decode(WeatherSnapshot.self, from: Data(json.utf8))
        #expect(abs(snapshot.temperatureCelsius - 12.5) < 0.001)
        #expect(snapshot.uvIndex == nil)
        #expect(snapshot.pressureHpa == nil)
        #expect(snapshot.precipitationIntensityMmH == nil)
        // Direction de déplacement dérivée de la provenance (270° → 90°).
        let travel = snapshot.travelDirectionDegrees
        #expect(travel != nil)
        if let travel {
            #expect(abs(travel - 90) < 0.001)
        }
    }
}
