import Foundation

/// Calcule le vent relatif pour chaque observation météo d'une séance,
/// en utilisant le cap moyen du segment de tracé autour de l'observation
/// (le cap GPS instantané est trop bruité pour cette analyse).
public enum WindReportCalculator {

    public static let formulaVersion = 2

    /// Fenêtre de tracé utilisée pour estimer le cap autour d'une observation (± secondes).
    public static let headingWindowSeconds: TimeInterval = 5 * 60
    /// Nombre minimal de points de tracé dans la fenêtre pour un cap exploitable.
    public static let minPointsForHeading = 3

    /// Construit le rapport de vent relatif depuis les observations et le tracé.
    /// Seules les observations portant VITESSE ET DIRECTION du vent sont utilisées :
    /// sans ces deux valeurs, le vent relatif n'est pas calculable (jamais inventé).
    public static func compute(weather: [WeatherSnapshot], gpsPoints: [GPSSample]) -> WindReport? {
        var result: WindReport?
        let usable = weather.filter { snapshot in
            snapshot.windSpeedMs != nil && snapshot.windFromDegrees != nil
        }
        if !usable.isEmpty {
            let sortedPoints = gpsPoints.sorted { $0.timestamp < $1.timestamp }
            var samples: [WindSample] = []
            for snapshot in usable {
                // Valeurs garanties présentes par le filtre ci-dessus.
                guard let windSpeedMs = snapshot.windSpeedMs, let windFromDegrees = snapshot.windFromDegrees else {
                    continue
                }
                guard windSpeedMs.isFinite, windSpeedMs >= 0, windFromDegrees.isFinite else { continue }
                let heading = heading_around(snapshot.observedAt, points: sortedPoints)
                var along: Double?
                var cross: Double?
                var label = "cap indisponible"
                if let heading {
                    let relative = WindRelativeMath.relative_wind(
                        wind_speed_mps: windSpeedMs,
                        wind_from_degrees: windFromDegrees,
                        runner_heading_degrees: heading
                    )
                    along = relative.alongMs
                    cross = relative.crossMs
                    label = relative.label
                }
                let sample = WindSample(
                    timestamp: snapshot.observedAt,
                    windSpeedMs: windSpeedMs,
                    windFromDegrees: windFromDegrees,
                    runnerHeadingDegrees: heading,
                    alongMs: along,
                    crossMs: cross,
                    label: label
                )
                samples.append(sample)
            }
            guard !samples.isEmpty else { return nil }
            let withHeading = samples.filter { $0.runnerHeadingDegrees != nil }.count
            let reliability: MetricReliability
            if withHeading == samples.count && withHeading > 0 {
                reliability = .medium
            } else if withHeading > 0 {
                reliability = .low
            } else {
                reliability = .none
            }
            let trace = MetricTrace(
                source: .calculated,
                reliability: reliability,
                sampleCount: samples.count,
                coveredSeconds: nil,
                formulaVersion: Self.formulaVersion,
                limitations: "Vent fourni par la météo enregistrée, les métadonnées Santé ou une archive ; cap moyen par segment, pas de mesure locale."
            )
            result = WindReport(samples: samples, trace: trace)
        }
        return result
    }

    /// Cap horaire moyen du segment de tracé tombant dans ± `headingWindowSeconds` autour de `time`.
    private static func heading_around(_ time: Date, points: [GPSSample]) -> Double? {
        var result: Double?
        let windowStart = time.addingTimeInterval(-headingWindowSeconds)
        let windowEnd = time.addingTimeInterval(headingWindowSeconds)
        var segment: [GPSSample] = []
        for point in points {
            if point.timestamp >= windowStart && point.timestamp <= windowEnd {
                segment.append(point)
            }
        }
        if segment.count >= minPointsForHeading {
            result = WindRelativeMath.segment_heading_degrees(points: segment)
        }
        return result
    }
}
