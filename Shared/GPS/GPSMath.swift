import Foundation
import CoreLocation
import MapKit

/// Calculs purs sur un tracé GPS.
public enum GPSMath {

    /// Les limites servent à détecter les ruptures du signal dans les parcours affichés.
    public static func display_speed_limit(activityTypeName: String) -> Double {
        let name = activityTypeName.lowercased()
        if name.contains("marche") || name.contains("walk") { return 4.5 }
        if name.contains("cycl") || name.contains("vélo") || name.contains("cycling") { return 30 }
        if name.contains("course") || name.contains("run") { return 12 }
        return 18
    }

    /// Conserve les portions mesurées et coupe les liaisons sans signal fiable.
    /// Les coordonnées originales restent intactes dans la séance.
    public static func display_segments(_ raw: [GPSSample], maxSpeed: Double) -> [[GPSSample]] {
        let points = TrackSeries.normalized_points(raw).filter {
            $0.horizontalAccuracy.isFinite && (0...50).contains($0.horizontalAccuracy)
        }
        guard points.count >= 2 else { return [] }
        func connected(_ a: GPSSample, _ b: GPSSample) -> Bool {
            let seconds = b.timestamp.timeIntervalSince(a.timestamp)
            guard seconds > 0, seconds <= 30 else { return false }
            let distance = RunningMath.haversine_meters(
                from_lat: a.latitude, from_lon: a.longitude, to_lat: b.latitude, to_lon: b.longitude)
            let uncertainty = min(15, max(5, max(a.horizontalAccuracy, b.horizontalAccuracy)))
            return distance <= maxSpeed * seconds + uncertainty
        }
        var result: [[GPSSample]] = []
        var current: [GPSSample] = []
        for index in points.indices {
            let point = points[index]
            if let last = current.last, !connected(last, point) {
                // Un point isolé peut faire un aller-retour aberrant entre deux bons relevés.
                if index + 1 < points.count, connected(last, points[index + 1]) { continue }
                if current.count >= 2 { result.append(current) }
                current = []
            }
            current.append(point)
        }
        if current.count >= 2 { result.append(current) }
        return result
    }

    /// Longueur totale d'un tracé, en mètres (somme des distances entre points consécutifs).
    public static func track_length_meters(_ points: [GPSSample]) -> Double {
        TrackSeries.cumulative_distance_samples(from: points).last?.value ?? 0
    }

    /// Région englobante du tracé avec une marge de 25 %, pour cadrer la carte.
    /// Renvoie nil si le tracé est vide ou réduit à un point fixe.
    public static func bounding_region(points: [GPSSample], paddingFactor: Double = 1.25) -> MKCoordinateRegion? {
        bounding_region(coordinates: points.map { TrackCoordinate(latitude: $0.latitude, longitude: $0.longitude) }, paddingFactor: paddingFactor)
    }

    public static func bounding_region(coordinates: [TrackCoordinate], paddingFactor: Double = 1.25) -> MKCoordinateRegion? {
        let valid = coordinates.filter {
            $0.latitude.isFinite && $0.longitude.isFinite && (-90...90).contains($0.latitude) && (-180...180).contains($0.longitude)
        }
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
