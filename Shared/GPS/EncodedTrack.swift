import Foundation

/// Position sans horodatage, suffisante pour dessiner ou comparer un parcours.
public struct TrackCoordinate: Hashable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public func meters(to other: TrackCoordinate) -> Double {
        RunningMath.haversine_meters(from_lat: latitude, from_lon: longitude, to_lat: other.latitude, to_lon: other.longitude)
    }
}

/// Silhouette compacte d'un parcours : format « polyline » public, cinq décimales
/// (environ un mètre). Un tracé de 400 points tient en deux kilo-octets.
public struct EncodedTrack: Hashable, Codable, Sendable {
    public let text: String

    public init(_ coordinates: [TrackCoordinate]) {
        var bytes: [UInt8] = []
        var latitude = 0, longitude = 0
        for point in coordinates where point.latitude.isFinite && point.longitude.isFinite {
            let lat = Int((point.latitude * 100_000).rounded())
            let lon = Int((point.longitude * 100_000).rounded())
            Self.append(lat - latitude, to: &bytes)
            Self.append(lon - longitude, to: &bytes)
            latitude = lat
            longitude = lon
        }
        text = String(decoding: bytes, as: UTF8.self)
    }

    public init(from decoder: Decoder) throws { text = try decoder.singleValueContainer().decode(String.self) }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    public var coordinates: [TrackCoordinate] {
        var result: [TrackCoordinate] = []
        var latitude = 0, longitude = 0
        var iterator = text.utf8.makeIterator()
        while let lat = Self.next(&iterator), let lon = Self.next(&iterator) {
            latitude += lat
            longitude += lon
            result.append(TrackCoordinate(latitude: Double(latitude) / 100_000, longitude: Double(longitude) / 100_000))
        }
        return result
    }

    private static func append(_ value: Int, to bytes: inout [UInt8]) {
        var rest = value < 0 ? ~(value << 1) : value << 1
        while rest >= 0x20 {
            bytes.append(UInt8((0x20 | (rest & 0x1f)) + 63))
            rest >>= 5
        }
        bytes.append(UInt8(rest + 63))
    }

    private static func next(_ iterator: inout String.UTF8View.Iterator) -> Int? {
        var result = 0, shift = 0
        while let byte = iterator.next() {
            guard byte >= 63, shift < 60 else { return nil }
            let chunk = Int(byte) - 63
            result |= (chunk & 0x1f) << shift
            shift += 5
            if chunk < 0x20 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
        }
        return nil
    }
}

/// Simplification de Douglas–Peucker en plan local, bornée en nombre de points.
public enum TrackSimplifier {
    public static func simplify(_ source: [TrackCoordinate], tolerance: Double = 4, limit: Int = 400) -> [TrackCoordinate] {
        var points = source.filter { $0.latitude.isFinite && $0.longitude.isFinite }
        guard limit >= 2, points.count > 2, let origin = points.first else { return points }
        // Un enregistrement de plusieurs heures est d'abord aminci : le coût reste borné.
        if points.count > 6_000 { points = thinned(points, count: 6_000) }
        let scale = cos(origin.latitude * .pi / 180)
        let xs = points.map { ($0.longitude - origin.longitude) * 111_320 * scale }
        let ys = points.map { ($0.latitude - origin.latitude) * 110_540 }
        var allowed = max(0.5, tolerance)
        for _ in 0..<12 {
            let kept = keep(xs, ys, tolerance: allowed)
            if kept.count <= limit { return kept.map { points[$0] } }
            allowed *= 1.7
        }
        return thinned(points, count: limit)
    }

    static func thinned<Element>(_ items: [Element], count: Int) -> [Element] {
        guard count >= 2, items.count > count else { return items }
        return (0..<count).map { items[Int((Double($0) * Double(items.count - 1) / Double(count - 1)).rounded())] }
    }

    private static func keep(_ xs: [Double], _ ys: [Double], tolerance: Double) -> [Int] {
        var kept = [Bool](repeating: false, count: xs.count)
        kept[0] = true
        kept[xs.count - 1] = true
        var stack = [(0, xs.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            let dx = xs[last] - xs[first], dy = ys[last] - ys[first]
            let length = hypot(dx, dy)
            var worst = -1.0, index = first
            for i in (first + 1)..<last {
                let px = xs[i] - xs[first], py = ys[i] - ys[first]
                // Sur une boucle fermée, la distance au point de départ remplace celle à la corde.
                let distance = length > 0.01 ? abs(px * dy - py * dx) / length : hypot(px, py)
                if distance > worst { worst = distance; index = i }
            }
            if worst > tolerance {
                kept[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return kept.indices.filter { kept[$0] }
    }
}
