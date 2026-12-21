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
    /// Précision verticale (m), nil sur les anciens enregistrements.
    public let verticalAccuracy: Double?

    public init(
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        altitude: Double,
        horizontalAccuracy: Double,
        speedMs: Double,
        verticalAccuracy: Double? = nil
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude.isFinite ? altitude : 0
        self.horizontalAccuracy = horizontalAccuracy.isFinite ? horizontalAccuracy : -1
        self.speedMs = speedMs.isFinite ? speedMs : -1
        self.verticalAccuracy = altitude.isFinite ? (verticalAccuracy.map { $0.isFinite ? $0 : -1 }) : -1
    }

    public var hasValidCoordinate: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    public var hasValidAltitude: Bool {
        altitude.isFinite && (verticalAccuracy.map { $0.isFinite && $0 > 0 } ?? true)
    }

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
