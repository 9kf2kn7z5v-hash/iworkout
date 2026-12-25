import Foundation

/// Météo historique via l'API Open-Meteo (gratuite, sans clé) : observation horaire
/// la plus proche d'un instant donné, pour la position de l'activité.
/// IW-UI-01-C02 :
/// - priorité à l'API officielle Historical Weather (`archive-api.open-meteo.com/v1/archive`,
///   couverture jusqu'à ~5 jours en arrière) ;
/// - repli documenté sur l'endpoint forecast (données modèle, ~92 jours en arrière)
///   pour les séances récentes sans archive ; jamais la météo actuelle à la place ;
/// - pression et précipitations ajoutées ; aucun champ absent n'est rempli par un zéro.
public enum ArchiveWeatherService {

    /// Prévision courante sur une grille de 0,1° afin de limiter la précision
    /// de la position envoyée au fournisseur météo.
    public static func fetch_current_forecast(latitude: Double, longitude: Double) async -> WeatherSnapshot? {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude),
              (-180...180).contains(longitude) else { return nil }
        let lat = (latitude * 10).rounded() / 10
        let lon = (longitude * 10).rounded() / 10
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        url?.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "timezone", value: "UTC"),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,weather_code,surface_pressure,precipitation")
        ]
        guard let endpoint = url?.url else { return nil }
        do {
            let (data, response) = try await OpenMeteo.network.data(from: endpoint)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return parse_current_forecast(data: data, latitude: lat, longitude: lon)
        } catch { return nil }
    }

    private struct CurrentResponse: Decodable {
        struct Current: Decodable {
            let time: String
            let temperature_2m: Double?
            let apparent_temperature: Double?
            let relative_humidity_2m: Double?
            let wind_speed_10m: Double?
            let wind_gusts_10m: Double?
            let wind_direction_10m: Double?
            let weather_code: Int?
            let surface_pressure: Double?
            let precipitation: Double?
        }
        let current: Current
    }

    public static func parse_current_forecast(data: Data, latitude: Double, longitude: Double) -> WeatherSnapshot? {
        guard let current = try? JSONDecoder().decode(CurrentResponse.self, from: data).current,
              let observed = hourFormatter.date(from: current.time),
              let temperature = current.temperature_2m, temperature.isFinite,
              let apparent = current.apparent_temperature, apparent.isFinite else { return nil }
        return WeatherSnapshot(
            observedAt: observed, fetchedAt: Date(), latitude: latitude, longitude: longitude,
            temperatureCelsius: temperature,
            apparentTemperatureCelsius: apparent,
            humidity: current.relative_humidity_2m.map { $0 / 100 },
            windSpeedMs: current.wind_speed_10m.map { $0 / 3.6 },
            windGustMs: current.wind_gusts_10m.map { $0 / 3.6 },
            windFromDegrees: current.wind_direction_10m.map { WindMath.normalized_degrees($0) },
            conditionCode: current.weather_code.map { "wmo-\($0)" } ?? "unknown",
            symbolName: current.weather_code.map(wmo_symbol) ?? "cloud",
            pressureHpa: current.surface_pressure, precipitationIntensityMmH: current.precipitation,
            source: .openMeteoForecast)
    }

    /// Variables horaires demandées aux deux endpoints (mêmes noms).
    /// IW-UI-01-C04 §12 : indice UV ajouté pour compléter les observations partielles.
    private static let hourlyVariables = "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,weather_code,surface_pressure,precipitation,uv_index"

    private static let hourFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter
    }()

    /// URL de l'API Historical Weather pour une plage de jours (dates interprétées en UTC).
    public static func archive_url(latitude: Double, longitude: Double, startDay: Date, endDay: Date) -> URL? {
        make_url(base: "https://archive-api.open-meteo.com/v1/archive", latitude: latitude, longitude: longitude, startDay: startDay, endDay: endDay)
    }

    /// URL de repli (endpoint forecast, données modèle des ~92 derniers jours).
    public static func forecast_fallback_url(latitude: Double, longitude: Double, startDay: Date, endDay: Date) -> URL? {
        make_url(base: "https://api.open-meteo.com/v1/forecast", latitude: latitude, longitude: longitude, startDay: startDay, endDay: endDay)
    }

    private static func make_url(base: String, latitude: Double, longitude: Double, startDay: Date, endDay: Date) -> URL? {
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(identifier: "UTC")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        var components = URLComponents(string: base)
        components?.queryItems = [
            // Au kilomètre près : la météo n'en demande pas plus, et le lieu exact reste ici.
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "start_date", value: dayFormatter.string(from: startDay)),
            URLQueryItem(name: "end_date", value: dayFormatter.string(from: endDay)),
            URLQueryItem(name: "hourly", value: hourlyVariables),
            URLQueryItem(name: "timezone", value: "UTC")
        ]
        return components?.url
    }

    /// Observation horaire la plus proche de `referenceDate` (nil si aucune donnée).
    /// Séances récentes sans archive : repli sur l'endpoint forecast, puis nil.
    public static func fetch_closest(latitude: Double, longitude: Double, referenceDate: Date) async -> WeatherSnapshot? {
        let observation = await fetch_hourly(latitude: latitude, longitude: longitude, referenceDate: referenceDate)
        var result: WeatherSnapshot?
        if let observation {
            result = make_snapshot_from_observation(observation, latitude: latitude, longitude: longitude)
        }
        return result
    }

    /// Champs horaires complets de l'heure la plus proche de `referenceDate`
    /// (IW-UI-01-C04 §12) : sert aussi à compléter CHAMP PAR CHAMP une
    /// observation existante partielle (jamais de valeur écrasée).
    public struct HourlyObservation: Sendable {
        public let observedAt: Date
        public let temperatureCelsius: Double?
        public let apparentTemperatureCelsius: Double?
        public let humidity: Double?
        public let windSpeedMs: Double?
        public let windGustMs: Double?
        public let windFromDegrees: Double?
        public let conditionCode: String?
        public let symbolName: String?
        public let pressureHpa: Double?
        public let precipitationIntensityMmH: Double?
        public let uvIndex: Double?

        public init(
            observedAt: Date,
            temperatureCelsius: Double?,
            apparentTemperatureCelsius: Double?,
            humidity: Double?,
            windSpeedMs: Double?,
            windGustMs: Double?,
            windFromDegrees: Double?,
            conditionCode: String?,
            symbolName: String?,
            pressureHpa: Double?,
            precipitationIntensityMmH: Double?,
            uvIndex: Double?
        ) {
            self.observedAt = observedAt
            self.temperatureCelsius = temperatureCelsius
            self.apparentTemperatureCelsius = apparentTemperatureCelsius
            self.humidity = humidity
            self.windSpeedMs = windSpeedMs
            self.windGustMs = windGustMs
            self.windFromDegrees = windFromDegrees
            self.conditionCode = conditionCode
            self.symbolName = symbolName
            self.pressureHpa = pressureHpa
            self.precipitationIntensityMmH = precipitationIntensityMmH
            self.uvIndex = uvIndex
        }
    }

    /// Récupère l'observation horaire complète (archive, puis repli forecast).
    public static func fetch_hourly(latitude: Double, longitude: Double, referenceDate: Date) async -> HourlyObservation? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let utcDay = calendar.dateInterval(of: .day, for: referenceDate)?.start ?? referenceDate
        // Jours voisins inclus : évite les débordements sur les bornes du jour.
        let startDay = calendar.date(byAdding: .day, value: -1, to: utcDay) ?? utcDay
        let endDay = calendar.date(byAdding: .day, value: 1, to: utcDay) ?? utcDay
        var result: HourlyObservation?
        // 1) API Historical Weather (officielle) : couverture jusqu'à ~5 jours en arrière.
        if let url = archive_url(latitude: latitude, longitude: longitude, startDay: startDay, endDay: endDay) {
            result = await fetch_hourly_from(url: url, referenceDate: referenceDate)
            // L'archive répond parfois avec des heures encore vides pour les jours récents.
            if result?.temperatureCelsius == nil { result = nil }
        }
        // 2) Repli : séances trop récentes pour l'archive → données modèle (~92 jours).
        if result == nil {
            if let url = forecast_fallback_url(latitude: latitude, longitude: longitude, startDay: startDay, endDay: endDay) {
                result = await fetch_hourly_from(url: url, referenceDate: referenceDate)
            }
        }
        return result
    }

    private static func fetch_hourly_from(url: URL, referenceDate: Date) async -> HourlyObservation? {
        var result: HourlyObservation?
        do {
            let (data, response) = try await OpenMeteo.network.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                result = parse_hourly(data: data, referenceDate: referenceDate)
            }
        } catch {
            // Réseau indisponible ou réponse invalide : météo non disponible.
        }
        return result
    }

    /// Décode la réponse et retient tous les champs de l'heure la plus proche.
    public static func parse_hourly(data: Data, referenceDate: Date) -> HourlyObservation? {
        var result: HourlyObservation?
        do {
            let decoded = try JSONDecoder().decode(ArchiveResponse.self, from: data)
            let hourly = decoded.hourly
            if !hourly.time.isEmpty {
                if let index = closest_hour_index(times: hourly.time, referenceDate: referenceDate) {
                    result = make_observation(hourly: hourly, index: index)
                }
            }
        } catch {
            // Réponse inattendue (ex. erreur « pas d'archive ») : rien à retourner.
        }
        return result
    }

    /// Compatibilité (tests et appels existants) : snapshot complet depuis la réponse.
    public static func parse_snapshot(data: Data, referenceDate: Date, latitude: Double, longitude: Double) -> WeatherSnapshot? {
        var result: WeatherSnapshot?
        if let observation = parse_hourly(data: data, referenceDate: referenceDate) {
            result = make_snapshot_from_observation(observation, latitude: latitude, longitude: longitude)
        }
        return result
    }

    /// Complète CHAMP PAR CHAMP une observation existante avec l'horodatage le plus
    /// proche (IW-UI-01-C04 §12) : seuls les champs manquants (nil) sont remplis,
    /// jamais une valeur existante n'est écrasée ; la provenance d'origine est
    /// conservée et la complétion est datée (pas de re-requête ultérieure).
    public static func merge_missing_fields(existing: WeatherSnapshot, incoming: HourlyObservation) -> WeatherSnapshot {
        var humidity = existing.humidity
        if humidity == nil {
            humidity = incoming.humidity
        }
        var windSpeedMs = existing.windSpeedMs
        if windSpeedMs == nil {
            windSpeedMs = incoming.windSpeedMs
        }
        var windGustMs = existing.windGustMs
        if windGustMs == nil {
            windGustMs = incoming.windGustMs
        }
        var windFromDegrees = existing.windFromDegrees
        if windFromDegrees == nil {
            windFromDegrees = incoming.windFromDegrees
        }
        var pressureHpa = existing.pressureHpa
        if pressureHpa == nil {
            pressureHpa = incoming.pressureHpa
        }
        var precipitation = existing.precipitationIntensityMmH
        if precipitation == nil {
            precipitation = incoming.precipitationIntensityMmH
        }
        var uvIndex = existing.uvIndex
        if uvIndex == nil {
            uvIndex = incoming.uvIndex
        }
        var conditionCode = existing.conditionCode
        var symbolName = existing.symbolName
        if conditionCode == "unknown" {
            if let code = incoming.conditionCode {
                conditionCode = code
            }
            if let symbol = incoming.symbolName {
                symbolName = symbol
            }
        }
        return WeatherSnapshot(
            observedAt: existing.observedAt,
            fetchedAt: Date(),
            latitude: existing.latitude,
            longitude: existing.longitude,
            temperatureCelsius: existing.temperatureCelsius,
            apparentTemperatureCelsius: existing.apparentTemperatureCelsius,
            humidity: humidity,
            windSpeedMs: windSpeedMs,
            windGustMs: windGustMs,
            windFromDegrees: windFromDegrees,
            conditionCode: conditionCode,
            symbolName: symbolName,
            uvIndex: uvIndex,
            pressureHpa: pressureHpa,
            precipitationIntensityMmH: precipitation,
            source: existing.source,
            archiveBackfilledAt: Date()
        )
    }

    /// Vrai si l'observation porte encore au moins un champ climatique manquant
    /// et n'a jamais été complétée (justifie une requête de complétion).
    public static func has_missing_fields(_ snapshot: WeatherSnapshot) -> Bool {
        var missing = false
        if snapshot.archiveBackfilledAt == nil {
            if snapshot.humidity == nil || snapshot.windSpeedMs == nil || snapshot.windGustMs == nil
                || snapshot.windFromDegrees == nil || snapshot.pressureHpa == nil || snapshot.uvIndex == nil {
                missing = true
            }
        }
        return missing
    }

    /// Index de l'horodatage le plus proche de `referenceDate` (nil si aucun parseable).
    public static func closest_hour_index(times: [String], referenceDate: Date) -> Int? {
        var bestIndex: Int?
        var bestDelta: TimeInterval?
        for (index, time) in times.enumerated() {
            if let date = hourFormatter.date(from: time) {
                let delta = abs(date.timeIntervalSince(referenceDate))
                var shouldReplace = true
                if let bestDelta {
                    shouldReplace = delta < bestDelta
                }
                if shouldReplace {
                    bestIndex = index
                    bestDelta = delta
                }
            }
        }
        return bestIndex
    }

    /// Code WMO → symbole SF (convention Open-Meteo `weather_code`).
    public static func wmo_symbol(_ code: Int) -> String {
        var symbol = "cloud"
        switch code {
        case 0:
            symbol = "sun.max.fill"
        case 1, 2:
            symbol = "cloud.sun.fill"
        case 3:
            symbol = "cloud.fill"
        case 45, 48:
            symbol = "cloud.fog.fill"
        case 51, 53, 55, 56, 57:
            symbol = "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82:
            symbol = "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86:
            symbol = "cloud.snow.fill"
        case 95, 96, 99:
            symbol = "cloud.bolt.rain.fill"
        default:
            symbol = "cloud"
        }
        return symbol
    }

    // MARK: - Internes

    /// Observation horaire depuis l'heure retenue : chaque champ absent reste nil
    /// (jamais un zéro fictif).
    private static func make_observation(hourly: ArchiveResponse.Hourly, index: Int) -> HourlyObservation? {
        var observation: HourlyObservation?
        if let observedAt = hourFormatter.date(from: hourly.time[index]) {
            var temperature: Double?
            if let raw = hourly.temperature_2m[safe: index] {
                temperature = raw
            }
            var apparent: Double?
            if let raw = hourly.apparent_temperature[safe: index] {
                apparent = raw
            }
            var humidity: Double?
            if let rawHumidity = hourly.relative_humidity_2m[safe: index] {
                humidity = rawHumidity / 100.0
            }
            var windSpeedMs: Double?
            if let rawWind = hourly.wind_speed_10m[safe: index] {
                windSpeedMs = rawWind / 3.6
            }
            var windGustMs: Double?
            if let rawGust = hourly.wind_gusts_10m[safe: index] {
                windGustMs = rawGust / 3.6
            }
            var windFromDegrees: Double?
            if let rawDirection = hourly.wind_direction_10m[safe: index] {
                windFromDegrees = WindMath.normalized_degrees(rawDirection)
            }
            var pressureHpa: Double?
            if let rawPressure = hourly.surface_pressure[safe: index] {
                pressureHpa = rawPressure
            }
            var precipitationMmH: Double?
            if let rawPrecipitation = hourly.precipitation[safe: index], rawPrecipitation >= 0 {
                precipitationMmH = rawPrecipitation
            }
            var uvIndex: Double?
            if let rawUv = hourly.uv_index[safe: index] {
                uvIndex = rawUv
            }
            var conditionCode: String?
            var symbol: String?
            if let code = hourly.weather_code[safe: index] {
                conditionCode = "wmo-\(code)"
                symbol = wmo_symbol(code)
            }
            observation = HourlyObservation(
                observedAt: observedAt,
                temperatureCelsius: temperature,
                apparentTemperatureCelsius: apparent,
                humidity: humidity,
                windSpeedMs: windSpeedMs,
                windGustMs: windGustMs,
                windFromDegrees: windFromDegrees,
                conditionCode: conditionCode,
                symbolName: symbol,
                pressureHpa: pressureHpa,
                precipitationIntensityMmH: precipitationMmH,
                uvIndex: uvIndex
            )
        }
        return observation
    }

    /// Snapshot complet depuis l'observation horaire (jamais de valeur inventée ;
    /// une observation sans température n'est pas exploitable en snapshot seul).
    public static func make_snapshot_from_observation(_ observation: HourlyObservation, latitude: Double, longitude: Double) -> WeatherSnapshot? {
        var snapshot: WeatherSnapshot?
        if let temperature = observation.temperatureCelsius {
            let apparent = observation.apparentTemperatureCelsius ?? temperature
            snapshot = WeatherSnapshot(
                observedAt: observation.observedAt,
                fetchedAt: Date(),
                latitude: latitude,
                longitude: longitude,
                temperatureCelsius: temperature,
                apparentTemperatureCelsius: apparent,
                humidity: observation.humidity,
                windSpeedMs: observation.windSpeedMs,
                windGustMs: observation.windGustMs,
                windFromDegrees: observation.windFromDegrees,
                conditionCode: observation.conditionCode ?? "unknown",
                symbolName: observation.symbolName ?? "cloud",
                uvIndex: observation.uvIndex,
                pressureHpa: observation.pressureHpa,
                precipitationIntensityMmH: observation.precipitationIntensityMmH,
                source: .openMeteoArchive
            )
        }
        return snapshot
    }

    private struct ArchiveResponse: Decodable {
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double?]
            let apparent_temperature: [Double?]
            let relative_humidity_2m: [Double?]
            let wind_speed_10m: [Double?]
            let wind_gusts_10m: [Double?]
            let wind_direction_10m: [Double?]
            let weather_code: [Int?]
            let surface_pressure: [Double?]
            let precipitation: [Double?]
            let uv_index: [Double?]

            enum CodingKeys: String, CodingKey {
                case time
                case temperature_2m
                case apparent_temperature
                case relative_humidity_2m
                case wind_speed_10m
                case wind_gusts_10m
                case wind_direction_10m
                case weather_code
                case surface_pressure
                case precipitation
                case uv_index
            }

            /// Décodage tolérant : une variable absente de la réponse (anciens
            /// fixtures de test, erreurs partielles) donne un tableau vide.
            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                self.time = try container.decode([String].self, forKey: .time)
                self.temperature_2m = try container.decodeIfPresent([Double?].self, forKey: .temperature_2m) ?? []
                self.apparent_temperature = try container.decodeIfPresent([Double?].self, forKey: .apparent_temperature) ?? []
                self.relative_humidity_2m = try container.decodeIfPresent([Double?].self, forKey: .relative_humidity_2m) ?? []
                self.wind_speed_10m = try container.decodeIfPresent([Double?].self, forKey: .wind_speed_10m) ?? []
                self.wind_gusts_10m = try container.decodeIfPresent([Double?].self, forKey: .wind_gusts_10m) ?? []
                self.wind_direction_10m = try container.decodeIfPresent([Double?].self, forKey: .wind_direction_10m) ?? []
                self.weather_code = try container.decodeIfPresent([Int?].self, forKey: .weather_code) ?? []
                self.surface_pressure = try container.decodeIfPresent([Double?].self, forKey: .surface_pressure) ?? []
                self.precipitation = try container.decodeIfPresent([Double?].self, forKey: .precipitation) ?? []
                self.uv_index = try container.decodeIfPresent([Double?].self, forKey: .uv_index) ?? []
            }
        }
        let hourly: Hourly
    }
}

private extension Array where Element == Double? {
    /// Accès borné sûr (nil hors limites) pour les tableaux horaires du fournisseur.
    subscript(safe index: Int) -> Double? {
        indices.contains(index) ? self[index] : nil
    }
}

private extension Array where Element == Int? {
    /// Accès borné sûr (nil hors limites) pour les tableaux horaires du fournisseur.
    subscript(safe index: Int) -> Int? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Réseau des services Open-Meteo. Chaque réponse utile est déjà rangée avec sa séance : le cache du
/// système en écrirait une seconde copie, jamais relue.
enum OpenMeteo {
    static let network: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()
}
