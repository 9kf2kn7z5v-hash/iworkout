import Foundation

/// Temps couru selon le côté d'où venait le vent.
///
/// Le vent est celui du service météo pour l'heure la plus proche ; le cap vient du parcours.
/// Les pauses, les trous du GPS et les moments sans vent notable ne sont pas comptés.
public struct WindExposure: Equatable, Sendable {
    /// Secondes par côté, dans les quatre secteurs de 90° de `WindRelativeMath.side`.
    public let seconds: [WindRelativeMath.Side: Double]

    public var total: Double { seconds.values.reduce(0, +) }
    public var behind: Double { seconds[.back] ?? 0 }
    /// De face ou en partie de face : tout ce qui n'est pas dans le dos.
    public var facing: Double { total - behind }
    public var facingShare: Double { facing / total }

    /// En dessous, la direction annoncée n'a pas de sens pour le coureur.
    static let calm = 0.5
    /// Un cap se lit sur 25 m au moins : l'erreur d'une position ne le retourne pas.
    static let stride = 25.0
    static let longestGap = 60.0

    public init?(points: [GPSSample], weather: [WeatherSnapshot], pauses: [PauseInterval]) {
        let winds = weather.compactMap { snapshot -> (date: Date, from: Double)? in
            guard let speed = snapshot.windSpeedMs, speed >= Self.calm, let from = snapshot.windFromDegrees, from.isFinite else { return nil }
            return (snapshot.observedAt, from)
        }
        let track = points.filter { $0.hasValidCoordinate && (0...30).contains($0.horizontalAccuracy) }.sorted { $0.timestamp < $1.timestamp }
        guard !winds.isEmpty, var anchor = track.first else { return nil }
        var totals: [WindRelativeMath.Side: Double] = [:], previous = anchor
        for point in track.dropFirst() {
            defer { previous = point }
            // Trou ou pause : le cap repart du point suivant.
            guard point.timestamp.timeIntervalSince(previous.timestamp) <= Self.longestGap,
                  !pauses.contains(where: { $0.start < point.timestamp && $0.end > previous.timestamp }) else {
                anchor = point
                continue
            }
            let from = CoursePin(anchor.latitude, anchor.longitude), to = CoursePin(point.latitude, point.longitude)
            guard from.distance(to: to) >= Self.stride else { continue }
            let heading = WindRelativeMath.initial_bearing_degrees(from_lat: from.latitude, from_lon: from.longitude, to_lat: to.latitude, to_lon: to.longitude)
            let wind = winds.min { abs($0.date.timeIntervalSince(point.timestamp)) < abs($1.date.timeIntervalSince(point.timestamp)) }
            if let wind, let side = WindRelativeMath.side(wind_from: wind.from, runner_heading: heading) {
                totals[side, default: 0] += point.timestamp.timeIntervalSince(anchor.timestamp)
            }
            anchor = point
        }
        guard totals.values.reduce(0, +) >= 60 else { return nil }
        seconds = totals
    }
}
