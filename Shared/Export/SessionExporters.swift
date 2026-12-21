import Foundation

/// Export de séances au formats GPX, CSV et JSON.
/// Chaque export est une fonction pure sur les données de la séance ; aucune donnée
/// n'est inventée : les valeurs absentes produisent des cellules vides ou des champs omis.
public enum SessionExporters {

    /// Formatteur ISO 8601 UTC pour les exports (ex. 2026-12-16T10:00:00Z).
    static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter
    }()

    // MARK: - GPX

    /// Export GPX 1.1 : tracé (lat/lon/alt/horodatage) + extensions Garmin
    /// (FC, cadence, puissance) pour chaque point, fusionnées par proximité temporelle (± 2 s).
    public static func gpx_string(session: RunningSession, name: String) -> String {
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<gpx version=\"1.1\" creator=\"iWorkout\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:gpxtpx=\"http://www.garmin.com/xmlschemas/TrackPointExtension/v1\">")
        lines.append("  <trk>")
        lines.append("    <name>\(escape_xml(name))</name>")
        lines.append("    <trkseg>")
        for point in session.gpsPoints {
            let latitude = Formatters.decimal_export(point.latitude, decimals: 6)
            let longitude = Formatters.decimal_export(point.longitude, decimals: 6)
            lines.append("      <trkpt lat=\"\(latitude)\" lon=\"\(longitude)\">")
            if point.hasValidAltitude { lines.append("        <ele>\(Formatters.decimal_export(point.altitude, decimals: 1))</ele>") }
            lines.append("        <time>\(isoFormatter.string(from: point.timestamp))</time>")
            let heartRate = nearest_value(session.heartRateSamples, at: point.timestamp)
            let cadence = nearest_value(session.cadenceSamples, at: point.timestamp)
            let power = nearest_value(session.powerSamples, at: point.timestamp)
            if heartRate != nil || cadence != nil || power != nil {
                lines.append("        <extensions>")
                lines.append("          <gpxtpx:TrackPointExtension>")
                if let heartRate {
                    lines.append("            <gpxtpx:hr>\(Int(heartRate.rounded()))</gpxtpx:hr>")
                }
                if let cadence {
                    lines.append("            <gpxtpx:cad>\(Int(cadence.rounded()))</gpxtpx:cad>")
                }
                if let power {
                    lines.append("            <gpxtpx:power>\(Int(power.rounded()))</gpxtpx:power>")
                }
                lines.append("          </gpxtpx:TrackPointExtension>")
                lines.append("        </extensions>")
            }
            lines.append("      </trkpt>")
        }
        lines.append("    </trkseg>")
        lines.append("  </trk>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    // MARK: - CSV

    /// Colonnes du CSV (ordre fixe, documenté dans l'en-tête).
    public static let csvHeader = "timestamp_utc,distance_m,latitude,longitude,altitude_m,hr_bpm,pace_s_per_km,speed_kmh,cadence_spm,power_w,temperature_c,wind_speed_ms,wind_from_deg,zone_index,event,media_title"

    /// Export CSV : une ligne par point GPS (métriques fusionnées par proximité ± 2 s),
    /// plus des lignes d'événements (pause/reprise, médias). Décimales à point (échange de données).
    public static func csv_string(session: RunningSession) -> String {
        var lines: [String] = []
        // Métadonnées en commentaires de tête (lignes #), puis l'en-tête de colonnes.
        lines.append("# iWorkout export CSV")
        lines.append("# session_id,\(session.id.uuidString)")
        lines.append("# start,\(isoFormatter.string(from: session.startDate))")
        lines.append("# end,\(isoFormatter.string(from: session.endDate))")
        lines.append("# distance_m,\(Formatters.decimal_export(session.distanceMeters, decimals: 1))")
        lines.append("# active_duration_s,\(Formatters.decimal_export(session.activeDuration, decimals: 0))")
        lines.append(csvHeader)
        // Distance cumulée par point : interpolation sur la série système si présente,
        // sinon longueur du tracé GPS acceptés (documentée dans l'en-tête).
        let cumulativeGpsDistance = cumulative_gps_distances(points: session.gpsPoints)
        for (index, point) in session.gpsPoints.enumerated() {
            var distanceValue: Double?
            if session.distanceSamples.count >= 2 {
                distanceValue = interpolated_distance(at: point.timestamp, session: session)
            }
            if distanceValue == nil {
                distanceValue = cumulativeGpsDistance[index]
            }
            let pace = pace_at(point.timestamp, session: session)
            let speed = speed_at(point.timestamp, session: session)
            let weather = nearest_weather(session.weather, at: point.timestamp)
            // Vent exporté uniquement s'il est réellement fourni (jamais un zéro fictif).
            var windSpeedExport: Double?
            var windFromExport: Double?
            if let weather {
                windSpeedExport = weather.windSpeedMs
                windFromExport = weather.windFromDegrees
            }
            let zone = zone_at(point.timestamp, session: session)
            let cells: [String?] = [
                isoFormatter.string(from: point.timestamp),
                optional_double(distanceValue, decimals: 1),
                Formatters.decimal_export(point.latitude, decimals: 6),
                Formatters.decimal_export(point.longitude, decimals: 6),
                point.hasValidAltitude ? Formatters.decimal_export(point.altitude, decimals: 1) : nil,
                optional_int(nearest_value(session.heartRateSamples, at: point.timestamp)),
                optional_double(pace, decimals: 0),
                optional_double(speed, decimals: 1),
                optional_int(nearest_value(session.cadenceSamples, at: point.timestamp)),
                optional_double(nearest_value(session.powerSamples, at: point.timestamp), decimals: 0),
                optional_double(weather?.temperatureCelsius, decimals: 1),
                optional_double(windSpeedExport, decimals: 1),
                optional_double(windFromExport, decimals: 0),
                optional_zone(zone),
                "",
                ""
            ]
            lines.append(cells.map { cell in
                cell ?? ""
            }.joined(separator: ","))
        }
        // Lignes d'événements : pauses et médias.
        for pause in session.pauses {
            lines.append(event_row(isoFormatter.string(from: pause.start), event: "pause"))
            lines.append(event_row(isoFormatter.string(from: pause.end), event: "reprise"))
        }
        for media in session.mediaEvents {
            let title = (media.title ?? "").replacingOccurrences(of: ",", with: ";")
            lines.append(event_row(isoFormatter.string(from: media.observedAt), event: "media", extra: title))
        }
        return lines.joined(separator: "\n")
    }

    /// Ligne d'événement : horodatage en colonne 0, nom de l'événement en colonne 14,
    /// détail (titre du média) en colonne 15 ; les autres colonnes restent vides.
    private static func event_row(_ timestamp: String, event: String, extra: String = "") -> String {
        var cells: [String] = Array(repeating: "", count: 16)
        cells[0] = timestamp
        cells[14] = event
        if extra.isEmpty == false {
            cells[15] = extra
        }
        return cells.joined(separator: ",")
    }

    // MARK: - JSON

    /// Export JSON complet : la séance structurée telle qu'enregistrée.
    public static func json_data(session: RunningSession) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(session)
    }

    // MARK: - Fusion des séries

    /// Distance cumulée (m) interpolée sur la série système à un instant donné.
    private static func interpolated_distance(at time: Date, session: RunningSession) -> Double? {
        let series = session.distanceSamples
        let count = series.count
        var result: Double?
        if count >= 1 {
            if time <= series.first!.timestamp {
                result = series.first!.value
            } else if time >= series[count - 1].timestamp {
                result = series[count - 1].value
            } else {
                var i = 0
                while i + 1 < count {
                    let lower = series[i]
                    let upper = series[i + 1]
                    if time >= lower.timestamp && time <= upper.timestamp {
                        let span = upper.timestamp.timeIntervalSince(lower.timestamp)
                        if span > 0 {
                            let fraction = time.timeIntervalSince(lower.timestamp) / span
                            result = lower.value + (upper.value - lower.value) * fraction
                        } else {
                            result = upper.value
                        }
                        break
                    }
                    i += 1
                }
            }
        }
        return result
    }

    /// Longueur cumulée du tracé GPS accepté (Haversine) pour chaque point.
    private static func cumulative_gps_distances(points: [GPSSample]) -> [Double] {
        var result: [Double] = []
        var total = 0.0
        var previous: GPSSample?
        for point in points {
            if let previous {
                total += RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: point.latitude,
                    to_lon: point.longitude
                )
            }
            result.append(total)
            previous = point
        }
        return result
    }

    /// Valeur de la série la plus proche d'un instant (tolérance ± 2 s), sinon nil.
    private static func nearest_value(_ samples: [MetricSample], at time: Date) -> Double? {
        var result: Double?
        var bestGap: TimeInterval = 2.0
        for sample in samples {
            let gap = abs(sample.timestamp.timeIntervalSince(time))
            if gap <= bestGap {
                bestGap = gap
                result = sample.value
            }
        }
        return result
    }

    /// Allure (s/km) à un instant depuis la série d'allure lissée (± 2 s).
    private static func pace_at(_ time: Date, session: RunningSession) -> Double? {
        nearest_value(session.paceSamples, at: time)
    }

    /// Vitesse (km/h) à un instant : conversion exacte de l'allure lissée (speed = 3600 / pace).
    private static func speed_at(_ time: Date, session: RunningSession) -> Double? {
        var result: Double?
        if let pace = pace_at(time, session: session), pace > 0 {
            result = 3600.0 / pace
        }
        return result
    }

    private static func nearest_weather(_ snapshots: [WeatherSnapshot], at time: Date) -> WeatherSnapshot? {
        var result: WeatherSnapshot?
        var bestGap: TimeInterval = 30 * 60
        for snapshot in snapshots {
            let gap = abs(snapshot.fetchedAt.timeIntervalSince(time))
            if gap <= bestGap {
                bestGap = gap
                result = snapshot
            }
        }
        return result
    }

    private static func zone_at(_ time: Date, session: RunningSession) -> Int? {
        var result: Int?
        if let heartRate = nearest_value(session.heartRateSamples, at: time) {
            result = session.heartRateZones.zone_index(for_bpm: heartRate)
        }
        return result
    }

    // MARK: - Formats CSV

    private static func optional_int(_ value: Double?) -> String? {
        var result: String?
        if let value {
            result = "\(Int(value.rounded()))"
        }
        return result
    }

    private static func optional_double(_ value: Double?, decimals: Int) -> String? {
        var result: String?
        if let value {
            result = Formatters.decimal_export(value, decimals: decimals)
        }
        return result
    }

    private static func optional_zone(_ zone: Int?) -> String? {
        var result: String?
        if let zone {
            result = "\(zone)"
        }
        return result
    }

    private static func escape_xml(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "&", with: "&amp;")
        result = result.replacingOccurrences(of: "<", with: "&lt;")
        result = result.replacingOccurrences(of: ">", with: "&gt;")
        result = result.replacingOccurrences(of: "\"", with: "&quot;")
        return result
    }
}
