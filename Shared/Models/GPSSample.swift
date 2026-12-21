import CoreLocation
import Foundation

/// Point GPS collecté pendant une séance.
/// Seuls les points acceptés par le filtre sont conservés dans le tracé.
public struct GPSSample: Codable, Hashable, Sendable {
    public let timestamp: Date
    public let latitude: Double
    public let longitude: Double
    public let altitude: Double
    /// Précision horizontale fournie par le système, en mètres (0 si inconnu).
    public let horizontalAccuracy: Double
    /// Vitesse instantanée fournie par le système, en m/s (-1 si indisponible).
    public let speedMs: Double

    public init(
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        altitude: Double,
        horizontalAccuracy: Double,
        speedMs: Double
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.horizontalAccuracy = horizontalAccuracy
        self.speedMs = speedMs
    }

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
