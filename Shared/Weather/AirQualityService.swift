import Foundation

/// Qualité de l'air et pollens d'une heure passée, par Open-Meteo (gratuit, sans clé).
/// Les pollens n'existent que pour l'Europe et les années récentes.
public enum AirQualityService {
    private static let pollutants = ["european_aqi", "pm2_5", "pm10", "nitrogen_dioxide", "ozone"]

    /// 2 janvier 2013 : premier jour entièrement couvert, quel que soit le fuseau.
    private static let firstDay = Date(timeIntervalSince1970: 1_357_084_800)

    /// Nil quand le service est injoignable ou refuse la demande. Une réponse sans mesure donne
    /// un relevé vide : la question est réglée.
    public static func fetch(latitude: Double, longitude: Double, at date: Date, calendar: Calendar = .current) async -> AirSnapshot? {
        // Le service ne connaît rien avant 2013 : la question est réglée sans la poser.
        if date < firstDay { return AirSnapshot(observedAt: date, fetchedAt: Date(), europeanAQI: nil, pollen: [:]) }
        guard let url = url(latitude: latitude, longitude: longitude, at: date, calendar: calendar),
              let (data, response) = try? await OpenMeteo.network.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, at: date, calendar: calendar)
    }

    /// La position est arrondie au centième de degré, soit environ un kilomètre.
    static func url(latitude: Double, longitude: Double, at date: Date, calendar: Calendar) -> URL? {
        guard latitude.isFinite, longitude.isFinite, let day = calendar.dateInterval(of: .day, for: date) else { return nil }
        var parts = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "hourly", value: (pollutants + PollenSpecies.allCases.map { $0.rawValue + "_pollen" }).joined(separator: ",")),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            // Jours en temps universel : le jour local en couvre deux.
            URLQueryItem(name: "start_date", value: utc_day(day.start)),
            URLQueryItem(name: "end_date", value: utc_day(day.end.addingTimeInterval(-1)))
        ]
        return parts?.url
    }

    private static func utc_day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }

    private struct Response: Decodable {
        /// Une colonne par variable ; `null` quand l'heure n'est pas connue.
        let hourly: [String: [Double?]]
    }

    static func parse(_ data: Data, at date: Date, calendar: Calendar) -> AirSnapshot? {
        guard let hourly = try? JSONDecoder().decode(Response.self, from: data).hourly,
              let times = hourly["time"]?.map({ Date(timeIntervalSince1970: $0 ?? 0) }),
              let closest = times.indices.min(by: { abs(times[$0].timeIntervalSince(date)) < abs(times[$1].timeIntervalSince(date)) }) else { return nil }
        func value(_ name: String, _ index: Int) -> Double? {
            guard let column = hourly[name], column.indices.contains(index), let value = column[index], value.isFinite, value >= 0 else { return nil }
            return value
        }
        let today = times.indices.filter { calendar.isDate(times[$0], inSameDayAs: date) }
        var pollen: [PollenSpecies: AirSnapshot.Pollen] = [:]
        for species in PollenSpecies.allCases {
            let name = species.rawValue + "_pollen"
            guard let hour = value(name, closest), let mean = RunningMath.mean(today.compactMap { value(name, $0) }) else { continue }
            pollen[species] = .init(hour: hour, dayMean: mean)
        }
        return AirSnapshot(observedAt: times[closest], fetchedAt: Date(), europeanAQI: value("european_aqi", closest),
                           fineParticles: value("pm2_5", closest), coarseParticles: value("pm10", closest),
                           nitrogenDioxide: value("nitrogen_dioxide", closest), ozone: value("ozone", closest), pollen: pollen)
    }
}
