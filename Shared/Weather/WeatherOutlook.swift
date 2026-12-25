import Foundation

/// Conditions du moment, heures à venir et semaine, par Open-Meteo. Une valeur absente reste absente.
public struct WeatherOutlook: Sendable {
    public struct Hour: Identifiable, Equatable, Sendable {
        public let date: Date
        public let temperature: Double
        public var feels: Double?
        public var humidity: Double?
        public var dewPoint: Double?
        /// Probabilité de pluie en %, puis hauteur en mm.
        public var rainChance: Double?
        public var rain: Double?
        public var code: Int?
        public var windMs: Double?
        public var gustMs: Double?
        public var windFrom: Double?
        public var uv: Double?
        public var clouds: Double?
        public var visibilityMeters: Double?
        public var pressure: Double?
        public var isDay: Bool
        public var id: Date { date }
        public var condition: WeatherCondition? { code.flatMap { WeatherCondition(code: "wmo-\($0)") } }
        public var symbol: String { condition?.symbol(night: !isDay) ?? "cloud.fill" }
        /// Ciel de pluie ou de neige, ou probabilité d'au moins 50 %. Les deux sources du service se contredisent parfois : l'une suffit.
        public var isWet: Bool { condition?.isWet == true || (rainChance ?? 0) >= 50 }

        public init(date: Date, temperature: Double, isDay: Bool) {
            self.date = date
            self.temperature = temperature
            self.isDay = isDay
        }
    }

    public struct Day: Identifiable, Equatable, Sendable {
        public let date: Date
        public let low: Double
        public let high: Double
        public var code: Int?
        public var sunrise: Date?
        public var sunset: Date?
        public var uv: Double?
        public var rain: Double?
        public var rainChance: Double?
        public var gustMs: Double?
        public var windFrom: Double?
        public var id: Date { date }
        public var condition: WeatherCondition? { code.flatMap { WeatherCondition(code: "wmo-\($0)") } }

        public init(date: Date, low: Double, high: Double) {
            self.date = date
            self.low = low
            self.high = high
        }
    }

    public let now: WeatherSnapshot
    /// Depuis minuit : les heures passées servent à la tendance de la pression.
    public let hours: [Hour]
    public let days: [Day]

    public init(now: WeatherSnapshot, hours: [Hour], days: [Day]) {
        self.now = now
        self.hours = hours
        self.days = days
    }

    // MARK: - Lectures

    /// L'heure en cours, puis les suivantes.
    public func upcoming(_ count: Int, from date: Date) -> [Hour] {
        Array(hours.drop { $0.date.addingTimeInterval(3_600) <= date }.prefix(count))
    }

    /// Première heure pluvieuse des prochaines 24 h, celle en cours exclue.
    public func nextRain(from date: Date) -> Hour? {
        upcoming(24, from: date).dropFirst().first(where: \.isWet)
    }

    /// Première heure sèche des prochaines 24 h, celle en cours exclue.
    public func nextDry(from date: Date) -> Hour? { upcoming(24, from: date).dropFirst().first { !$0.isWet } }

    /// Variation de la pression en trois heures, en hPa.
    public func pressureTrend(at date: Date) -> Double? {
        guard let current = upcoming(1, from: date).first, let pressure = current.pressure,
              let before = hours.last(where: { $0.date <= current.date.addingTimeInterval(-3 * 3_600) })?.pressure else { return nil }
        return pressure - before
    }

    /// Heure la plus agréable pour courir dans les 24 h : de jour, sans orage.
    /// Choix propre à iWorkout. Chaque gêne retire des points : ressenti hors de 5 à 16 °C (2 par degré),
    /// probabilité de pluie (0,4 par %), ciel de pluie (20) et pluie (8 par mm), rafales au-delà de 30 km/h (1 par km/h), UV au-delà de 5 (5 par point).
    public func bestHour(from date: Date) -> Hour? {
        func discomfort(_ hour: Hour) -> Double {
            let feels = hour.feels ?? hour.temperature
            return 2 * max(5 - feels, feels - 16, 0) + 0.4 * (hour.rainChance ?? 0) + (hour.isWet ? 20 : 0) + 8 * (hour.rain ?? 0)
                + max(0, (hour.gustMs ?? hour.windMs ?? 0) * 3.6 - 30) + 5 * max(0, (hour.uv ?? 0) - 5)
        }
        return upcoming(25, from: date).dropFirst().filter { $0.isDay && $0.condition != .storm }.min { discomfort($0) < discomfort($1) }
    }

    // MARK: - Open-Meteo

    private static let current = "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,weather_code,pressure_msl,precipitation"
    private static let hourly = "temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m,wind_gusts_10m,wind_direction_10m,uv_index,cloud_cover,visibility,pressure_msl,is_day"
    private static let daily = "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_sum,precipitation_probability_max,wind_gusts_10m_max,wind_direction_10m_dominant"

    /// La position est arrondie au dixième de degré, soit environ dix kilomètres.
    static func url(latitude: Double, longitude: Double) -> URL? {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String((latitude * 10).rounded() / 10)),
            URLQueryItem(name: "longitude", value: String((longitude * 10).rounded() / 10)),
            URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "current", value: current), URLQueryItem(name: "hourly", value: hourly), URLQueryItem(name: "daily", value: daily)
        ]
        return parts?.url
    }

    public static func fetch(latitude: Double, longitude: Double) async -> WeatherOutlook? {
        guard let url = url(latitude: latitude, longitude: longitude), let (data, response) = try? await OpenMeteo.network.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, latitude: latitude, longitude: longitude, fetchedAt: Date())
    }

    private struct Response: Decodable {
        let current: [String: Double?]
        /// Une colonne par variable ; `null` quand la valeur n'est pas connue.
        let hourly: [String: [Double?]]?
        let daily: [String: [Double?]]?
    }

    static func parse(_ data: Data, latitude: Double, longitude: Double, fetchedAt: Date) -> WeatherOutlook? {
        guard let answer = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        func present(_ name: String) -> Double? { (answer.current[name] ?? nil).flatMap { $0.isFinite ? $0 : nil } }
        guard let time = present("time"), let temperature = present("temperature_2m") else { return nil }
        let observed = Date(timeIntervalSince1970: time)

        func rows(_ table: [String: [Double?]]?) -> [(date: Date, value: (String) -> Double?)] {
            guard let table, let times = table["time"] else { return [] }
            return times.enumerated().compactMap { index, time in
                guard let time else { return nil }
                return (Date(timeIntervalSince1970: time), { name in
                    guard let column = table[name], column.indices.contains(index), let value = column[index], value.isFinite else { return nil }
                    return value
                })
            }
        }
        let hours = rows(answer.hourly).compactMap { date, value -> Hour? in
            guard let temperature = value("temperature_2m") else { return nil }
            var hour = Hour(date: date, temperature: temperature, isDay: value("is_day").map { $0 > 0 } ?? (SolarMath.elevation(date: date, latitude: latitude, longitude: longitude) > -0.8))
            hour.feels = value("apparent_temperature")
            hour.humidity = value("relative_humidity_2m").map { $0 / 100 }
            hour.dewPoint = value("dew_point_2m")
            hour.rainChance = value("precipitation_probability")
            hour.rain = value("precipitation")
            hour.code = value("weather_code").map { Int($0) }
            hour.windMs = value("wind_speed_10m").map { $0 / 3.6 }
            hour.gustMs = value("wind_gusts_10m").map { $0 / 3.6 }
            hour.windFrom = value("wind_direction_10m").map { WindMath.normalized_degrees($0) }
            hour.uv = value("uv_index")
            hour.clouds = value("cloud_cover").map { $0 / 100 }
            hour.visibilityMeters = value("visibility")
            hour.pressure = value("pressure_msl")
            return hour
        }
        let days = rows(answer.daily).compactMap { date, value -> Day? in
            guard let low = value("temperature_2m_min"), let high = value("temperature_2m_max") else { return nil }
            var day = Day(date: date, low: low, high: high)
            day.code = value("weather_code").map { Int($0) }
            // Zéro : le soleil ne se lève ou ne se couche pas ce jour-là.
            day.sunrise = value("sunrise").flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            day.sunset = value("sunset").flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            day.uv = value("uv_index_max")
            day.rain = value("precipitation_sum")
            day.rainChance = value("precipitation_probability_max")
            day.gustMs = value("wind_gusts_10m_max").map { $0 / 3.6 }
            day.windFrom = value("wind_direction_10m_dominant").map { WindMath.normalized_degrees($0) }
            return day
        }
        let code = present("weather_code").map { "wmo-\(Int($0))" } ?? "unknown"
        let now = WeatherSnapshot(
            observedAt: observed, fetchedAt: fetchedAt, latitude: latitude, longitude: longitude,
            temperatureCelsius: temperature, apparentTemperatureCelsius: present("apparent_temperature") ?? temperature,
            humidity: present("relative_humidity_2m").map { $0 / 100 },
            windSpeedMs: present("wind_speed_10m").map { $0 / 3.6 }, windGustMs: present("wind_gusts_10m").map { $0 / 3.6 },
            windFromDegrees: present("wind_direction_10m").map { WindMath.normalized_degrees($0) },
            conditionCode: code, symbolName: WeatherCondition(code: code)?.symbol() ?? "cloud",
            pressureHpa: present("pressure_msl"), precipitationIntensityMmH: present("precipitation"), source: .openMeteoForecast)
        return WeatherOutlook(now: now, hours: hours, days: days)
    }
}
