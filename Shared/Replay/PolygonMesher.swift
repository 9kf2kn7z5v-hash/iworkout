import Foundation

/// Découpe une surface en triangles : les trous sont reliés au contour, puis les « oreilles »
/// sont retirées une à une.
public enum PolygonMesher {
    public typealias Point = SIMD2<Float>

    /// Aire signée : positive pour un contour extérieur (axe y vers le bas, sens horaire à l'écran).
    public static func area(_ ring: [Point]) -> Float {
        guard var last = ring.last else { return 0 }
        var sum: Float = 0
        for point in ring {
            sum += last.x * point.y - point.x * last.y
            last = point
        }
        return sum / 2
    }

    /// Sommets des triangles, trois par trois. Le premier contour est l'extérieur, les suivants des trous.
    public static func triangles(_ rings: [[Point]]) -> [Point] {
        guard let first = rings.first, var outline = cleaned(first, positive: true) else { return [] }
        let holes = rings.dropFirst().compactMap { cleaned($0, positive: false) }
            .sorted { ($0.map(\.x).max() ?? 0) > ($1.map(\.x).max() ?? 0) }
        for hole in holes { join(hole, to: &outline) }
        return clip(outline)
    }

    private static func cleaned(_ ring: [Point], positive: Bool) -> [Point]? {
        var result: [Point] = []
        for point in ring where point != result.last { result.append(point) }
        while result.count > 1, result.first == result.last { result.removeLast() }
        guard result.count >= 3 else { return nil }
        let area = area(result)
        guard area != 0 else { return nil }
        return (area > 0) == positive ? result : result.reversed()
    }

    private static func cross(_ a: Point, _ b: Point, _ c: Point) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }

    private static func contains(_ a: Point, _ b: Point, _ c: Point, _ p: Point) -> Bool {
        cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0
    }

    /// Relie le point le plus à droite du trou au sommet visible le plus proche, par un pont aller-retour.
    private static func join(_ hole: [Point], to outline: inout [Point]) {
        guard let start = hole.indices.max(by: { hole[$0].x < hole[$1].x }) else { return }
        let origin = hole[start], count = outline.count
        // Côté du contour touché en premier par un rayon horizontal vers la droite.
        var hit: (x: Float, index: Int)?
        for index in 0..<count {
            let a = outline[index], b = outline[(index + 1) % count]
            guard a.y != b.y, min(a.y, b.y) <= origin.y, max(a.y, b.y) >= origin.y else { continue }
            let x = a.x + (origin.y - a.y) / (b.y - a.y) * (b.x - a.x)
            if x >= origin.x, x < hit?.x ?? .infinity { hit = (x, a.x > b.x ? index : (index + 1) % count) }
        }
        guard let hit else { return }
        var best = hit.index
        let corner = outline[best], contact = Point(hit.x, origin.y)
        // Un sommet rentrant dans le triangle cacherait le coin : le plus proche du rayon le remplace.
        var slope = Float.infinity
        for index in 0..<count where index != hit.index {
            let point = outline[index]
            guard point.x >= origin.x, contains(origin, contact, corner, point) || contains(origin, corner, contact, point) else { continue }
            let before = outline[(index + count - 1) % count], after = outline[(index + 1) % count]
            guard cross(before, point, after) <= 0 else { continue }
            let value = abs(point.y - origin.y) / max(point.x - origin.x, .leastNormalMagnitude)
            if value < slope { (slope, best) = (value, index) }
        }
        let loop = hole[start...] + hole[...start]
        outline.insert(contentsOf: loop + [outline[best]], at: best + 1)
    }

    private static func clip(_ outline: [Point]) -> [Point] {
        let count = outline.count
        var next = (0..<count).map { ($0 + 1) % count }, previous = (0..<count).map { ($0 + count - 1) % count }
        var result: [Point] = [], left = count, index = 0, misses = 0
        result.reserveCapacity(3 * count)
        // Seuls les sommets rentrants peuvent se trouver dans une oreille.
        var hollow = Set((0..<count).filter { cross(outline[previous[$0]], outline[$0], outline[next[$0]]) < 0 })
        while left > 3, misses <= left {
            let before = previous[index], after = next[index]
            let a = outline[before], b = outline[index], c = outline[after], turn = cross(a, b, c)
            let low = pointwiseMin(a, pointwiseMin(b, c)), high = pointwiseMax(a, pointwiseMax(b, c))
            let ear = turn >= 0 && !hollow.contains { other in
                let p = outline[other]
                return other != before && other != after && other != index && p != a && p != b && p != c
                    && p.x >= low.x && p.x <= high.x && p.y >= low.y && p.y <= high.y && contains(a, b, c, p)
            }
            guard ear else { index = after; misses += 1; continue }
            if turn > 0 { result += [a, b, c] }
            next[before] = after
            previous[after] = before
            hollow.remove(index)
            for corner in [before, after] where hollow.contains(corner) {
                if cross(outline[previous[corner]], outline[corner], outline[next[corner]]) >= 0 { hollow.remove(corner) }
            }
            left -= 1
            misses = 0
            index = next[after]
        }
        if left == 3 { result += [outline[previous[index]], outline[index], outline[next[index]]] }
        return result
    }

    /// Coupe les triangles dont un côté dépasse `limit`. Le choix ne dépend que du côté : deux
    /// triangles voisins restent joints.
    public static func refined(_ triangles: [Point], limit: Float) -> [Point] {
        var result: [Point] = [], stack = triangles
        result.reserveCapacity(triangles.count)
        while stack.count >= 3 {
            let c = stack.removeLast(), b = stack.removeLast(), a = stack.removeLast()
            func length(_ p: Point, _ q: Point) -> Float { ((p - q) * (p - q)).sum() }
            let sides = [length(a, b), length(b, c), length(c, a)], longest = max(sides[0], sides[1], sides[2])
            guard longest > limit * limit else { result += [a, b, c]; continue }
            if longest == sides[0] { let m = (a + b) / 2; stack += [a, m, c, m, b, c] }
            else if longest == sides[1] { let m = (b + c) / 2; stack += [a, b, m, a, m, c] }
            else { let m = (c + a) / 2; stack += [a, b, m, m, b, c] }
        }
        return result
    }
}
