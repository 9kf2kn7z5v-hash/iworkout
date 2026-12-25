import Foundation

/// Parcours reconnu plusieurs fois dans l'historique.
public struct UsualRoute: Identifiable, Sendable {
    public struct Passage: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let date: Date
        public let seconds: Double
        public let meters: Double
        public let meanHeart: Double?
        public let temperature: Double?
        public let ascent: Double?
        /// Mètres plats par battement : comparable malgré une allure ou un relief différents.
        public let efficiency: Double?
        public var pace: Double { seconds * 1000 / max(1, meters) }
    }

    /// Séance la plus ancienne du groupe : l'identité reste stable quand un passage s'ajoute.
    public let id: UUID
    public let shape: RouteShape
    /// Du plus récent au plus ancien.
    public let passages: [Passage]

    public var meters: Double { RunningMath.median(passages.map(\.meters)) ?? 0 }
    /// Meilleure allure : deux passages ne font jamais exactement la même distance.
    public var best: Passage? { passages.min { $0.pace < $1.pace } }
    public func rank(_ id: UUID) -> Int? {
        passages.sorted { $0.pace < $1.pace }.firstIndex { $0.id == id }.map { $0 + 1 }
    }
}

/// Reconnaît un même parcours : longueurs proches (10 %), départs et arrivées à moins de 250 m,
/// puis 24 points répartis le long du tracé à moins de 60 m en moyenne (2,5 % de la longueur au-delà
/// de 2,4 km). Le sens compte : un parcours inversé n'a pas le même profil.
public enum RouteMatcher {
    static let samples = 24

    public struct Signature: Sendable {
        let points: [TrackCoordinate]
        let meters: Double

        public init?(_ digest: SessionDigest) {
            guard digest.meters >= 1_000, let track = digest.track, track.lines.count <= 4 else { return nil }
            self.init(track.coordinates, meters: digest.meters)
        }

        public init?(_ coordinates: [TrackCoordinate], meters: Double) {
            guard coordinates.count >= 2 else { return nil }
            var marks = [0.0]
            for (a, b) in zip(coordinates, coordinates.dropFirst()) { marks.append(marks.last! + a.meters(to: b)) }
            guard let length = marks.last, length >= 500 else { return nil }
            var result: [TrackCoordinate] = [], index = 0
            for step in 0..<RouteMatcher.samples {
                let target = length * Double(step) / Double(RouteMatcher.samples - 1)
                while index + 2 < marks.count && marks[index + 1] < target { index += 1 }
                let gap = marks[index + 1] - marks[index]
                let fraction = gap > 0 ? min(1, max(0, (target - marks[index]) / gap)) : 0
                let a = coordinates[index], b = coordinates[index + 1]
                result.append(TrackCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                              longitude: a.longitude + (b.longitude - a.longitude) * fraction))
            }
            points = result
            self.meters = meters > 0 ? meters : length
        }

        public func matches(_ other: Signature) -> Bool {
            guard abs(meters - other.meters) <= 0.1 * max(meters, other.meters),
                  abs(points[0].latitude - other.points[0].latitude) < 0.004,
                  points[0].meters(to: other.points[0]) <= 250,
                  points[points.count - 1].meters(to: other.points[other.points.count - 1]) <= 250 else { return false }
            let limit = max(60, 0.025 * min(meters, other.meters))
            var sum = 0.0
            for (a, b) in zip(points, other.points) {
                let gap = a.meters(to: b)
                if gap > 5 * limit { return false }
                sum += gap
            }
            return sum / Double(points.count) <= limit
        }
    }

    static func passage(_ digest: SessionDigest) -> UsualRoute.Passage {
        .init(id: digest.id, date: digest.start, seconds: digest.activeSeconds, meters: digest.meters, meanHeart: digest.meanHeart,
              temperature: digest.temperature, ascent: digest.ascent, efficiency: digest.efficiency)
    }

    /// Groupes d'au moins deux passages, du plus fréquenté au moins fréquenté.
    public static func routes(_ digests: [SessionDigest]) -> [UsualRoute] {
        var groups: [(signature: Signature, members: [SessionDigest])] = []
        for digest in digests.filter(\.isRun).sorted(by: { $0.start < $1.start }) {
            if Task.isCancelled { return [] }
            guard let signature = Signature(digest) else { continue }
            if let index = groups.firstIndex(where: { $0.signature.matches(signature) }) {
                groups[index].members.append(digest)
            } else {
                groups.append((signature, [digest]))
            }
        }
        return groups.filter { $0.members.count >= 2 }.compactMap { group in
            guard let first = group.members.first, let shape = group.members.last?.track else { return nil }
            return UsualRoute(id: first.id, shape: shape, passages: group.members.reversed().map(passage))
        }.sorted { $0.passages.count == $1.passages.count ? $0.passages[0].date > $1.passages[0].date : $0.passages.count > $1.passages.count }
    }
}
