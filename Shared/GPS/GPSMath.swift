import Foundation
import CoreLocation
import MapKit

/// Calculs purs sur un tracé GPS.
public enum GPSMath {

    /// Longueur totale d'un tracé, en mètres (somme des distances entre points consécutifs).
    public static func track_length_meters(_ points: [GPSSample]) -> Double {
        TrackSeries.cumulative_distance_samples(from: points).last?.value ?? 0
    }

    /// Région englobante du tracé avec une marge de 25 %, pour cadrer la carte.
    /// Renvoie nil si le tracé est vide ou réduit à un point fixe.
    public static func bounding_region(points: [GPSSample], paddingFactor: Double = 1.25) -> MKCoordinateRegion? {
        let valid = points.filter(\.hasValidCoordinate)
        guard valid.count >= 2,
              let minLat = valid.map(\.latitude).min(), let maxLat = valid.map(\.latitude).max() else { return nil }
        // Plus petit arc couvrant les longitudes : complément du plus grand
        // intervalle vide sur le cercle. Évite un cadrage mondial au méridien ±180°.
        let longitudes = valid.map { WindMath.normalized_degrees($0.longitude) }.sorted()
        var largestGap = -1.0
        var arcStart = longitudes[0]
        for index in longitudes.indices {
            let next = index + 1 == longitudes.count ? longitudes[0] + 360 : longitudes[index + 1]
            let gap = next - longitudes[index]
            if gap > largestGap {
                largestGap = gap
                arcStart = WindMath.normalized_degrees(next)
            }
        }
        let arc = 360 - largestGap
        guard maxLat > minLat || arc > 0 else { return nil }
        var centerLon = WindMath.normalized_degrees(arcStart + arc / 2)
        if centerLon > 180 { centerLon -= 360 }
        let margin = paddingFactor.isFinite ? max(1, paddingFactor) : 1.25
        let latDelta = min(180.0, max((maxLat - minLat) * margin, 0.005))
        let lonDelta = min(360.0, max(arc * margin, 0.005))
        let centerLat = min(90 - latDelta / 2, max(-90 + latDelta / 2, (minLat + maxLat) / 2))
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLat, longitude: centerLon),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}
