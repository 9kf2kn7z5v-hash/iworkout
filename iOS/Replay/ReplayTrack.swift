import Foundation
import iWorkoutShared

/// Repère plan de la vidéo 3D : des mètres autour du centre du parcours, x vers l'est, y vers le sud.
struct ReplayPlane: Sendable {
    private static let circumference = 40_075_016.686
    /// Centre, en proportion de la carte du monde (projection Mercator).
    let center: SIMD2<Double>
    private let scale: Double

    init(center: SIMD2<Double>) {
        self.center = center
        let latitude = atan(sinh(.pi * (1 - 2 * center.y)))
        scale = Self.circumference * cos(latitude)
    }

    static func world(_ point: TrackCoordinate) -> SIMD2<Double> {
        let latitude = point.latitude * .pi / 180
        return SIMD2((point.longitude + 180) / 360, (1 - asinh(tan(latitude)) / .pi) / 2)
    }

    func local(_ world: SIMD2<Double>) -> SIMD2<Float> { SIMD2<Float>((world - center) * scale) }
    func world(_ local: SIMD2<Float>) -> SIMD2<Double> { SIMD2<Double>(local) / scale + center }
}

/// Parcours posé dans le repère de la vidéo, avec l'instant où chaque point est atteint.
struct ReplayTrack: Sendable {
    struct Point: Sendable {
        let place: SIMD2<Float>
        /// Avancement de la vidéo, de 0 au départ à 1 à l'arrivée.
        let time: Float
    }

    let plane: ReplayPlane
    let lines: [[Point]]
    /// Position du coureur à chaque image.
    let head: [SIMD2<Float>]
    /// Moitié du cadre qui contient tout le parcours.
    let half: SIMD2<Float>
    /// Rayon du parcours depuis son centre ; une boucle minuscule garde un quartier autour d'elle.
    let extent: Float

    init(_ replay: RouteReplay) {
        let worlds = replay.geometry.lines.map { $0.coordinates.map(ReplayPlane.world) }, all = worlds.joined()
        let low = all.reduce(SIMD2(repeating: Double.infinity), pointwiseMin), high = all.reduce(SIMD2(repeating: -Double.infinity), pointwiseMax)
        let plane = ReplayPlane(center: (low + high) / 2)
        self.plane = plane
        half = plane.local(high)
        extent = max(260, all.reduce(Float(0)) { let point = plane.local($1); return max($0, (point * point).sum().squareRoot()) })
        head = replay.frames.map { plane.local(ReplayPlane.world($0.position)) }
        let last = Float(max(1, replay.frames.count - 1))
        var frame = 0
        lines = worlds.enumerated().map { line, points in
            while frame < replay.frames.count - 1, replay.frames[frame].line < line { frame += 1 }
            var reached = 0, before = Float(frame) / last
            return points.enumerated().map { index, point in
                // `count` positions sont déjà parcourues à cette image : celles gagnées depuis la
                // précédente se répartissent entre les deux.
                while frame < replay.frames.count - 1, replay.frames[frame].line == line, replay.frames[frame].count <= index {
                    reached = replay.frames[frame].count
                    before = Float(frame) / last
                    frame += 1
                }
                let now = Float(frame) / last, gained = replay.frames[frame].line == line ? replay.frames[frame].count - reached : points.count - reached
                let time = before + (now - before) * min(1, Float(index + 1 - reached) / Float(max(1, gained)))
                return Point(place: plane.local(point), time: time)
            }
        }
    }

    /// Points espacés d'au plus `step` mètres : les longues lignes droites suivent la courbure de la planète.
    func dense(_ step: Float) -> [[Point]] {
        lines.map { line in
            guard let first = line.first else { return [] }
            var result = [first]
            for point in line.dropFirst() {
                let from = result[result.count - 1], gap = point.place - from.place, length = (gap * gap).sum().squareRoot()
                guard length > 0.3 else { continue }
                let pieces = max(1, Int((length / step).rounded(.up)))
                for piece in 1...pieces {
                    let share = Float(piece) / Float(pieces)
                    result.append(Point(place: from.place + gap * share, time: from.time + (point.time - from.time) * share))
                }
            }
            return result
        }
    }
}
