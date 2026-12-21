import Foundation
import CoreLocation
import MapKit

/// Calculs purs sur un tracé GPS.
public enum GPSMath {

    /// Longueur totale d'un tracé, en mètres (somme des distances entre points consécutifs).
    public static func track_length_meters(_ points: [GPSSample]) -> Double {
        var total: Double = 0
        var previous: GPSSample?
        for point in points {
            if let previous {
                let segment = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: point.latitude,
                    to_lon: point.longitude
                )
                total += segment
            }
            previous = point
        }
        return total
    }

    /// Région englobante du tracé avec une marge de 25 %, pour cadrer la carte.
    /// Renvoie nil si le tracé est vide ou réduit à un point fixe.
    public static func bounding_region(points: [GPSSample], paddingFactor: Double = 1.25) -> MKCoordinateRegion? {
        var result: MKCoordinateRegion?
        if points.count >= 2 {
            var minLat = Double.greatestFiniteMagnitude
            var maxLat = -Double.greatestFiniteMagnitude
            var minLon = Double.greatestFiniteMagnitude
            var maxLon = -Double.greatestFiniteMagnitude
            for point in points {
                minLat = min(minLat, point.latitude)
                maxLat = max(maxLat, point.latitude)
                minLon = min(minLon, point.longitude)
                maxLon = max(maxLon, point.longitude)
            }
            let centerLatitude = (minLat + maxLat) / 2
            let centerLongitude = (minLon + maxLon) / 2
            let spanLatitude = max((maxLat - minLat) * paddingFactor, 0.005)
            let spanLongitude = max((maxLon - minLon) * paddingFactor, 0.005)
            let coordinate = CLLocationCoordinate2D(latitude: centerLatitude, longitude: centerLongitude)
            let span = MKCoordinateSpan(latitudeDelta: spanLatitude, longitudeDelta: spanLongitude)
            result = MKCoordinateRegion(center: coordinate, span: span)
        }
        return result
    }
}
