import Foundation
import Testing
import iWorkoutShared

@Suite("Météo historique (archive Open-Meteo)")
struct ArchiveWeatherServiceTests {

    private let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int, minute: Int) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test("URL : API Historical Weather officielle + paramètres de requête")
    func archive_url_contains_parameters() {
        let day = utcDate(2026, 12, 15, hour: 0, minute: 0)
        let url = ArchiveWeatherService.archive_url(latitude: 46.16, longitude: -1.15, startDay: day, endDay: day)
        #expect(url != nil)
        if let url {
            let string = url.absoluteString
            #expect(string.contains("archive-api.open-meteo.com/v1/archive"))
            #expect(string.contains("latitude=46.16000"))
            #expect(string.contains("longitude=-1.15000"))
            #expect(string.contains("start_date=2026-12-15"))
            #expect(string.contains("end_date=2026-12-15"))
            #expect(string.contains("surface_pressure"))
            #expect(string.contains("precipitation"))
            #expect(string.contains("timezone=UTC"))
        }
    }

    @Test("URL de repli : endpoint forecast pour les séances récentes sans archive")
    func forecast_fallback_url_uses_forecast_endpoint() {
        let day = utcDate(2026, 12, 15, hour: 0, minute: 0)
        let url = ArchiveWeatherService.forecast_fallback_url(latitude: 46.16, longitude: -1.15, startDay: day, endDay: day)
        #expect(url != nil)
        if let url {
            #expect(url.absoluteString.contains("api.open-meteo.com/v1/forecast"))
        }
    }

    @Test("Symbole WMO : cas principaux et valeur inconnue")
    func wmo_symbols() {
        #expect(ArchiveWeatherService.wmo_symbol(0) == "sun.max.fill")
        #expect(ArchiveWeatherService.wmo_symbol(2) == "cloud.sun.fill")
        #expect(ArchiveWeatherService.wmo_symbol(3) == "cloud.fill")
        #expect(ArchiveWeatherService.wmo_symbol(45) == "cloud.fog.fill")
        #expect(ArchiveWeatherService.wmo_symbol(61) == "cloud.rain.fill")
        #expect(ArchiveWeatherService.wmo_symbol(71) == "cloud.snow.fill")
        #expect(ArchiveWeatherService.wmo_symbol(95) == "cloud.bolt.rain.fill")
        #expect(ArchiveWeatherService.wmo_symbol(999) == "cloud")
    }

    @Test("Index de l'heure la plus proche")
    func closest_hour_index() {
        let times = ["2026-12-15T11:00", "2026-12-15T12:00"]
        let nearSecond = utcDate(2026, 12, 15, hour: 11, minute: 40)
        let nearFirst = utcDate(2026, 12, 15, hour: 11, minute: 10)
        #expect(ArchiveWeatherService.closest_hour_index(times: times, referenceDate: nearSecond) == 1)
        #expect(ArchiveWeatherService.closest_hour_index(times: times, referenceDate: nearFirst) == 0)
        #expect(ArchiveWeatherService.closest_hour_index(times: [], referenceDate: nearFirst) == nil)
    }

    @Test("Parsing : heure la plus proche retenue, unités converties")
    func parse_snapshot_selects_closest_hour() {
        let json = """
        {
          "hourly": {
            "time": ["2026-12-15T10:00", "2026-12-15T11:00", "2026-12-15T12:00"],
            "temperature_2m": [9.0, 10.2, 10.8],
            "apparent_temperature": [8.5, 9.7, 10.3],
            "relative_humidity_2m": [98, 96, 95],
            "wind_speed_10m": [10.4, 10.5, 10.9],
            "wind_gusts_10m": [17.6, 20.2, 21.2],
            "wind_direction_10m": [160, 164, 174],
            "weather_code": [3, 3, 3],
            "surface_pressure": [1012.1, 1012.4, 1012.9],
            "precipitation": [0.0, 0.4, 0.0]
          }
        }
        """
        let data = json.data(using: .utf8)!
        let reference = utcDate(2026, 12, 15, hour: 11, minute: 30)

        let snapshot = ArchiveWeatherService.parse_snapshot(
            data: data,
            referenceDate: reference,
            latitude: 46.16,
            longitude: -1.15
        )

        #expect(snapshot != nil)
        if let snapshot {
            #expect(abs(snapshot.temperatureCelsius - 10.2) < 0.001)
            #expect(abs(snapshot.apparentTemperatureCelsius - 9.7) < 0.001)
            #expect(snapshot.symbolName == "cloud.fill")
            #expect(snapshot.conditionCode == "wmo-3")
            #expect(snapshot.observedAt == utcDate(2026, 12, 15, hour: 11, minute: 0))
            #expect(snapshot.source == .openMeteoArchive)
            #expect(snapshot.humidity != nil)
            #expect(snapshot.windSpeedMs != nil)
            #expect(snapshot.windGustMs != nil)
            if let humidity = snapshot.humidity {
                #expect(abs(humidity - 0.96) < 0.001)
            }
            if let windSpeedMs = snapshot.windSpeedMs {
                #expect(abs(windSpeedMs - 10.5 / 3.6) < 0.001)
            }
            if let windGustMs = snapshot.windGustMs {
                #expect(abs(windGustMs - 20.2 / 3.6) < 0.001)
            }
            let pressureHpa = snapshot.pressureHpa
            #expect(pressureHpa != nil, "pression attendue dans la réponse")
            if let pressureHpa {
                #expect(abs(pressureHpa - 1012.4) < 0.001)
            }
            let precipitation = snapshot.precipitationIntensityMmH
            #expect(precipitation != nil, "précipitations attendues dans la réponse")
            if let precipitation {
                #expect(abs(precipitation - 0.4) < 0.001)
            }
        }
    }

    @Test("Parsing : variables absentes → champs nil (jamais un zéro fictif)")
    func parse_snapshot_missing_variables_are_nil() {
        let json = """
        {
          "hourly": {
            "time": ["2026-12-15T11:00"],
            "temperature_2m": [10.2]
          }
        }
        """
        let data = json.data(using: .utf8)!
        let reference = utcDate(2026, 12, 15, hour: 11, minute: 30)
        let snapshot = ArchiveWeatherService.parse_snapshot(
            data: data,
            referenceDate: reference,
            latitude: 46.16,
            longitude: -1.15
        )
        #expect(snapshot != nil)
        if let snapshot {
            #expect(abs(snapshot.temperatureCelsius - 10.2) < 0.001)
            // Ressenti non fourni : température mesurée (documenté), jamais un zéro.
            #expect(abs(snapshot.apparentTemperatureCelsius - 10.2) < 0.001)
            #expect(snapshot.humidity == nil)
            #expect(snapshot.windSpeedMs == nil)
            #expect(snapshot.windGustMs == nil)
            #expect(snapshot.windFromDegrees == nil)
            #expect(snapshot.travelDirectionDegrees == nil)
            #expect(snapshot.pressureHpa == nil)
            #expect(snapshot.precipitationIntensityMmH == nil)
        }
    }

    @Test("Parsing : réponse invalide → nil")
    func parse_snapshot_invalid_data() {
        let data = Data("pas du json".utf8)
        let reference = utcDate(2026, 12, 15, hour: 11, minute: 30)
        let snapshot = ArchiveWeatherService.parse_snapshot(
            data: data,
            referenceDate: reference,
            latitude: 46.16,
            longitude: -1.15
        )
        #expect(snapshot == nil)
    }

    // MARK: - Complétion champ par champ (IW-UI-01-C04 §12)

    /// Observation existante partielle (température + vent connus, le reste manquant).
    private func partial_snapshot() -> WeatherSnapshot {
        WeatherSnapshot(
            observedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            fetchedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            latitude: 46.16,
            longitude: -1.15,
            temperatureCelsius: 10.2,
            apparentTemperatureCelsius: 9.0,
            windSpeedMs: 3.0,
            conditionCode: "wmo-3",
            symbolName: "cloud.fill",
            source: .recorded
        )
    }

    /// Observation horaire complète issue de l'archive Open-Meteo.
    private func full_observation() -> ArchiveWeatherService.HourlyObservation {
        ArchiveWeatherService.HourlyObservation(
            observedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            temperatureCelsius: 11.0,
            apparentTemperatureCelsius: 9.5,
            humidity: 0.88,
            windSpeedMs: 4.0,
            windGustMs: 8.0,
            windFromDegrees: 270,
            conditionCode: "wmo-61",
            symbolName: "cloud.rain",
            pressureHpa: 1015.0,
            precipitationIntensityMmH: 0.3,
            uvIndex: 0.2
        )
    }

    @Test("Complétion : seuls les champs manquants sont remplis, jamais d'écrasement")
    func merge_fills_only_missing_fields() {
        let existing = partial_snapshot()
        let merged = ArchiveWeatherService.merge_missing_fields(existing: existing, incoming: full_observation())
        #expect(abs(merged.temperatureCelsius - 10.2) < 0.001, "la température existante n'est pas écrasée")
        if let windSpeed = merged.windSpeedMs {
            #expect(abs(windSpeed - 3.0) < 0.001, "le vent existant n'est pas écrasé")
        } else {
            Issue.record("le vent existant doit être conservé")
        }
        if let humidity = merged.humidity {
            #expect(abs(humidity - 0.88) < 0.001, "l'humidité manquante est complétée")
        } else {
            Issue.record("l'humidité manquante doit être complétée")
        }
        if let pressure = merged.pressureHpa {
            #expect(abs(pressure - 1015.0) < 0.001, "la pression manquante est complétée")
        } else {
            Issue.record("la pression manquante doit être complétée")
        }
        if let uv = merged.uvIndex {
            #expect(abs(uv - 0.2) < 0.001, "l'indice UV manquant est complété")
        } else {
            Issue.record("l'indice UV manquant doit être complété")
        }
        #expect(merged.source == .recorded, "la provenance d'origine est conservée")
        #expect(merged.archiveBackfilledAt != nil, "la complétion est datée (anti re-requête)")
    }

    @Test("Complétion : code météo « unknown » remplacé par le code de l'archive")
    func merge_replaces_unknown_condition() {
        let existing = WeatherSnapshot(
            observedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            fetchedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            latitude: 46.16,
            longitude: -1.15,
            temperatureCelsius: 10.2,
            apparentTemperatureCelsius: 9.0,
            windSpeedMs: 3.0,
            conditionCode: "unknown",
            symbolName: "questionmark",
            source: .recorded
        )
        let merged = ArchiveWeatherService.merge_missing_fields(existing: existing, incoming: full_observation())
        #expect(merged.conditionCode == "wmo-61")
        #expect(merged.symbolName == "cloud.rain")
    }

    @Test("has_missing_fields : vraie si champ manquant et jamais complétée")
    func has_missing_fields_detects_partial() {
        #expect(ArchiveWeatherService.has_missing_fields(partial_snapshot()), "humidité absente → complétion justifiée")
        let complete = WeatherSnapshot(
            observedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            fetchedAt: utcDate(2026, 12, 15, hour: 11, minute: 0),
            latitude: 46.16,
            longitude: -1.15,
            temperatureCelsius: 10.2,
            apparentTemperatureCelsius: 9.0,
            humidity: 0.7,
            windSpeedMs: 3.0,
            windGustMs: 5.0,
            windFromDegrees: 270,
            conditionCode: "wmo-3",
            symbolName: "cloud.fill",
            uvIndex: 0.1,
            pressureHpa: 1012.0,
            source: .recorded
        )
        #expect(!ArchiveWeatherService.has_missing_fields(complete), "tous les champs présents → aucune requête")
        let backfilled = ArchiveWeatherService.merge_missing_fields(existing: partial_snapshot(), incoming: full_observation())
        #expect(!ArchiveWeatherService.has_missing_fields(backfilled), "déjà complétée → plus jamais de requête")
    }
}

@Suite("Prévision courante")
struct CurrentForecastTests {
    @Test("Unités et provenance Open-Meteo")
    func current_forecast() throws {
        let json = """
        {"current":{"time":"2026-12-22T13:15","temperature_2m":10,"apparent_temperature":8,"relative_humidity_2m":80,"wind_speed_10m":18,"wind_gusts_10m":36,"wind_direction_10m":270,"weather_code":61,"surface_pressure":1012,"precipitation":0.5}}
        """
        let snapshot = try #require(ArchiveWeatherService.parse_current_forecast(data: Data(json.utf8), latitude: 46.2, longitude: -1.2))
        #expect(snapshot.windSpeedMs == 5)
        #expect(snapshot.windGustMs == 10)
        #expect(snapshot.windFromDegrees == 270)
        #expect(snapshot.humidity == 0.8)
        #expect(snapshot.source == .openMeteoForecast)
    }

    @Test("Prévision incomplète refusée")
    func missing_values() {
        #expect(ArchiveWeatherService.parse_current_forecast(data: Data("{}".utf8), latitude: 0, longitude: 0) == nil)
    }
}
