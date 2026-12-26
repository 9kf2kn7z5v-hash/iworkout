import CoreLocation
import Foundation

/// Prépare le tracé d'une séance pour l'app Santé.
public enum HealthRoute {
    /// Santé refuse un tracé dont les points ne se suivent pas dans le temps.
    /// Une mesure inconnue est transmise comme telle (valeur négative), jamais remplacée par zéro.
    public static func locations(_ session: RunningSession) -> [CLLocation] {
        var last = Date.distantPast
        return session.gpsPoints.sorted { $0.timestamp < $1.timestamp }.compactMap { point in
            guard point.hasValidCoordinate, point.horizontalAccuracy >= 0, point.timestamp > last,
                  point.timestamp >= session.startDate, point.timestamp <= session.endDate else { return nil }
            last = point.timestamp
            let vertical = point.verticalAccuracy ?? -1
            return CLLocation(coordinate: point.coordinate, altitude: point.altitude, horizontalAccuracy: point.horizontalAccuracy,
                              verticalAccuracy: vertical > 0 ? vertical : -1, course: -1, speed: point.speedMs >= 0 ? point.speedMs : -1,
                              timestamp: point.timestamp)
        }
    }
}
