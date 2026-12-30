import Foundation

/// État du ciel, lu depuis le code WMO d'Open-Meteo ou choisi à la main.
public enum WeatherCondition: String, CaseIterable, Codable, Sendable, Identifiable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, storm

    public var id: String { rawValue }

    /// Nil quand la source n'a pas décrit le ciel : aucune icône n'est alors inventée.
    public init?(code: String) {
        if code.hasPrefix("wmo-"), let value = Int(code.dropFirst(4)) {
            switch value {
            case 0: self = .clear
            case 1, 2: self = .partlyCloudy
            case 3: self = .cloudy
            case 45, 48: self = .fog
            case 51...57: self = .drizzle
            case 61...67, 80...82: self = .rain
            case 71...77, 85, 86: self = .snow
            case 95...99: self = .storm
            default: return nil
            }
            return
        }
        let name = code.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if has("storm", "thunder", "orage") { self = .storm }
        else if has("snow", "sleet", "neige", "flurries") { self = .snow }
        else if has("drizzle", "bruine") { self = .drizzle }
        else if has("rain", "shower", "pluie") { self = .rain }
        else if has("fog", "haze", "mist", "brouillard") { self = .fog }
        else if has("partly", "mostlyclear", "mostlysunny") { self = .partlyCloudy }
        else if has("cloud", "overcast", "nuage") { self = .cloudy }
        else if has("clear", "sun", "soleil", "dégagé") { self = .clear }
        else { return nil }
    }

    public var label: String {
        switch self {
        case .clear: tr("Ciel dégagé")
        case .partlyCloudy: tr("Éclaircies")
        case .cloudy: tr("Nuageux")
        case .fog: tr("Brouillard")
        case .drizzle: tr("Bruine")
        case .rain: tr("Pluie")
        case .snow: tr("Neige")
        case .storm: tr("Orage")
        }
    }

    public var isWet: Bool {
        switch self {
        case .drizzle, .rain, .snow, .storm: true
        case .clear, .partlyCloudy, .cloudy, .fog: false
        }
    }

    public func symbol(night: Bool = false) -> String {
        switch self {
        case .clear: night ? "moon.stars.fill" : "sun.max.fill"
        case .partlyCloudy: night ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

/// Lumière du ciel, d'après la hauteur du soleil : le même seuil de nuit que les icônes.
public enum SkyLight: String, Sendable {
    case day, golden, night

    public init(date: Date, latitude: Double, longitude: Double) {
        let height = SolarMath.elevation(date: date, latitude: latitude, longitude: longitude)
        self = height < -0.8 ? .night : height < 6 ? .golden : .day
    }
}

public enum SolarMath {
    /// Hauteur du soleil en degrés, à environ un degré près : suffisant pour distinguer jour et nuit.
    public static func elevation(date: Date, latitude: Double, longitude: Double) -> Double {
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5
        let radians = Double.pi / 180
        let anomaly = (357.529 + 0.98560028 * days) * radians
        let longitudeSun = (280.459 + 0.98564736 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let tilt = 23.439 * radians
        let declination = asin(sin(tilt) * sin(longitudeSun))
        let ascension = atan2(cos(tilt) * sin(longitudeSun), cos(longitudeSun))
        let sidereal = (280.46062 + 360.98564737 * days + longitude) * radians
        let hour = sidereal - ascension
        return asin(sin(latitude * radians) * sin(declination) + cos(latitude * radians) * cos(declination) * cos(hour)) / radians
    }
}

extension WeatherSnapshot {
    public var condition: WeatherCondition? { WeatherCondition(code: conditionCode) }
    /// Lue auprès d'un service météo : elle ne changera plus. Santé ne donne que température et humidité.
    public var isSettled: Bool { source != .healthKitMetadata && (condition != nil || source != .recorded) }
    public var isNight: Bool { SolarMath.elevation(date: observedAt, latitude: latitude, longitude: longitude) < -0.8 }
    /// Icône du ciel, de jour ou de nuit. Thermomètre quand le ciel n'est pas décrit.
    public var displaySymbol: String { condition?.symbol(night: isNight) ?? "thermometer.medium" }
}
