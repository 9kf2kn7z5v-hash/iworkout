import Foundation
import MapKit

/// Géométrie d'affichage d'un parcours, préparée une seule fois hors de l'interface :
/// coupures de signal, allègement et cadrage. Les positions originales restent dans la séance.
public struct RouteGeometry: Sendable {
    public struct Line: Sendable {
        public let coordinates: [TrackCoordinate]
        /// Un horodatage par position ; vide pour une silhouette sans mesures.
        public let times: [Date]
    }

    public let lines: [Line]
    public let region: MKCoordinateRegion
    /// Identité du contenu, pour les caches d'images.
    public let signature: String

    /// `limit` borne le nombre total de positions : une sortie de plusieurs heures
    /// s'affiche avec un point tous les dix mètres environ.
    public init?(points: [GPSSample], activityTypeName: String, limit: Int = 4_000) {
        let segments = GPSMath.display_segments(points, maxSpeed: GPSMath.display_speed_limit(activityTypeName: activityTypeName))
        let total = max(1, segments.reduce(0) { $0 + $1.count })
        self.init(lines: segments.map { segment in
            let kept = TrackSimplifier.thinned(segment, count: max(2, limit * segment.count / total))
            return Line(coordinates: kept.map { TrackCoordinate(latitude: $0.latitude, longitude: $0.longitude) }, times: kept.map(\.timestamp))
        })
    }

    public init?(shape: RouteShape?) {
        guard let shape else { return nil }
        self.init(lines: shape.segments.map { Line(coordinates: $0, times: []) })
    }

    init?(lines: [Line]) {
        let usable = lines.filter { $0.coordinates.count >= 2 }
        let all = usable.flatMap(\.coordinates)
        guard let first = all.first, let last = all.last, let region = GPSMath.bounding_region(coordinates: all) else { return nil }
        self.lines = usable
        self.region = region
        let middle = all[all.count / 2]
        signature = [Double(all.count), Double(usable.count), first.latitude, first.longitude, middle.latitude, middle.longitude,
                     last.latitude, last.longitude, region.span.latitudeDelta, region.span.longitudeDelta]
            .map { String(format: "%.5f", $0) }.joined(separator: "|")
    }

    public var start: TrackCoordinate? { lines.first?.coordinates.first }
    public var finish: TrackCoordinate? { lines.last?.coordinates.last }
    public var hasTimes: Bool { lines.contains { !$0.times.isEmpty } }

    /// Portions du tracé comprises entre deux instants. La position suivante est incluse
    /// pour que deux portions consécutives se touchent.
    public func portions(from start: Date, to end: Date) -> [[TrackCoordinate]] {
        lines.compactMap { line in
            guard !line.times.isEmpty, end > start else { return nil }
            let lower = Self.firstIndex(in: line.times, notBefore: start)
            var upper = Self.firstIndex(in: line.times, notBefore: end)
            guard lower < line.times.count, line.times[lower] <= end else { return nil }
            upper = min(upper, line.times.count - 1)
            return upper > lower ? Array(line.coordinates[lower...upper]) : nil
        }
    }

    /// Position au plus proche d'un instant, si le signal était disponible (30 s au plus).
    public func position(at date: Date) -> TrackCoordinate? {
        var best: (TrackCoordinate, Double)?
        for line in lines where !line.times.isEmpty {
            let index = Self.firstIndex(in: line.times, notBefore: date)
            for candidate in [index - 1, index] where line.times.indices.contains(candidate) {
                let gap = abs(line.times[candidate].timeIntervalSince(date))
                if gap <= 30, best.map({ gap < $0.1 }) ?? true { best = (line.coordinates[candidate], gap) }
            }
        }
        return best?.0
    }

    private static func firstIndex(in times: [Date], notBefore date: Date) -> Int {
        var low = 0, high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] < date { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

extension TrackCoordinate {
    public var location: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
