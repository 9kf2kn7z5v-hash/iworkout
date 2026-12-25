import Foundation

/// Tracé simplifié pour dessiner ou comparer un parcours, découpé là où le signal a été
/// perdu. Il ne porte aucun horodatage : aucune allure ne peut en être tirée par erreur.
public struct RouteShape: Codable, Hashable, Sendable {
    public let lines: [EncodedTrack]

    public init(lines: [[TrackCoordinate]]) {
        self.lines = lines.filter { $0.count >= 2 }.map(EncodedTrack.init)
    }

    /// Mêmes coupures que la carte détaillée, puis simplification répartie entre les portions.
    public init(points: [GPSSample], activityTypeName: String, limit: Int = 160) {
        let segments = GPSMath.display_segments(points, maxSpeed: GPSMath.display_speed_limit(activityTypeName: activityTypeName))
        let total = max(1, segments.reduce(0) { $0 + $1.count })
        self.init(lines: segments.map { segment in
            TrackSimplifier.simplify(segment.map { TrackCoordinate(latitude: $0.latitude, longitude: $0.longitude) },
                                     limit: max(2, limit * segment.count / total))
        })
    }

    public var isEmpty: Bool { lines.isEmpty }
    public var segments: [[TrackCoordinate]] { lines.map(\.coordinates) }
    /// Toutes les positions à la suite, pour comparer des parcours.
    public var coordinates: [TrackCoordinate] { segments.flatMap { $0 } }
}
