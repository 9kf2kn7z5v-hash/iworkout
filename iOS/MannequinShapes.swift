import SwiftUI
import iWorkoutShared

/// Mannequin choisi dans les réglages.
enum Mannequin: String, CaseIterable, Identifiable {
    case male, female
    static let key = "strengthMannequin"
    var id: String { rawValue }
    var title: String { self == .male ? "Homme" : "Femme" }
}

/// Dessin des mannequins, dans un repère de 100 × 242 centré sur l'axe du corps. Une seule anatomie est
/// décrite, celle de l'homme ; celle de la femme s'en déduit par ses proportions, y compris les muscles.
enum MannequinShapes {
    static let size = CGSize(width: 86, height: 242)

    struct Region { let muscle: Muscle?, path: Path }

    static func body(_ kind: Mannequin) -> Path {
        let half = torsoTop.map { place($0, kind, arm: false) } + arm.map { place($0, kind, arm: true) } + torso.map { place($0, kind, arm: false) }
        return closed(half + half.reversed().map { CGPoint(x: -$0.x, y: $0.y) })
    }

    static func regions(_ kind: Mannequin, back: Bool) -> [Region] {
        (back ? backMuscles : frontMuscles).flatMap { muscle, isArm, values in
            let points = values.map { place($0, kind, arm: isArm) }
            return [Region(muscle: muscle, path: closed(points)), Region(muscle: muscle, path: closed(points.map { CGPoint(x: -$0.x, y: $0.y) }))]
        }
    }

    static func head(_ kind: Mannequin) -> Path {
        let w = kind == .male ? 1.0 : 0.93
        let half = [(0.0, 3.5), (5.5, 4.6), (8.7, 9), (9.2, 15), (8.2, 21.5), (5.4, 27), (2.4, 29.4)].map { CGPoint(x: $0.0 * w, y: $0.1) }
        var path = closed(half + half.dropFirst().reversed().map { CGPoint(x: -$0.x, y: $0.y) })
        if kind == .male { for side in [-1.0, 1.0] { path.addEllipse(in: CGRect(x: side * 9.3 - 1.3, y: 14, width: 2.6, height: 5.6)) } }
        return path
    }

    static func hair(_ kind: Mannequin, back: Bool) -> Path {
        func both(_ half: [(Double, Double)]) -> Path {
            let points = half.map { CGPoint(x: $0.0, y: $0.1) }
            return closed(points + points.reversed().filter { $0.x != 0 }.map { CGPoint(x: -$0.x, y: $0.y) })
        }
        switch (kind, back) {
        case (.male, false): return both([(0, 1.8), (6, 2.8), (9.6, 7.5), (9.5, 13.5), (8.2, 10.6), (5, 8.6), (0, 8.8)])
        case (.male, true): return both([(0, 1.8), (6, 2.8), (9.6, 7.5), (9.6, 14.5), (8, 20.5), (4.5, 23.4), (0, 23.8)])
        case (.female, false):
            var path = both([(0, 1.6), (6, 2.6), (9.6, 7.6), (9.8, 15), (9, 20), (8, 14), (5.4, 9), (0, 7)])
            path.addEllipse(in: CGRect(x: -4.2, y: -4, width: 8.4, height: 7.4))
            return path
        case (.female, true):
            var path = both([(0, 1.6), (6, 2.6), (9.6, 7.6), (9.7, 15), (7.6, 21.5), (3.6, 25), (0, 25.6)])
            path.addEllipse(in: CGRect(x: -4.6, y: -4, width: 9.2, height: 9))
            return path
        }
    }

    // MARK: - Proportions

    private static func between(_ table: [(Double, Double)], _ y: Double) -> Double {
        guard let next = table.firstIndex(where: { $0.0 >= y }) else { return table.last!.1 }
        guard next > 0 else { return table[0].1 }
        let a = table[next - 1], b = table[next]
        return a.1 + (b.1 - a.1) * (y - a.0) / (b.0 - a.0)
    }

    private static let womanWidth: [(Double, Double)] = [(29, 0.78), (40, 0.84), (50, 0.86), (62, 0.87), (76, 0.83), (92, 0.79), (102, 0.9), (113, 1.07), (128, 1.05), (145, 0.99),
                                                         (165, 0.93), (182, 0.88), (194, 0.9), (208, 0.88), (226, 0.86), (240, 0.88)]
    private static let armAxis: [(Double, Double)] = [(44, 26), (60, 28.5), (74, 29.3), (86, 30.4), (104, 33.4), (119, 34.2), (142, 36)]

    private static func place(_ point: (Double, Double), _ kind: Mannequin, arm: Bool) -> CGPoint {
        guard kind == .female else { return CGPoint(x: point.0, y: point.1) }
        guard arm else { return CGPoint(x: point.0 * between(womanWidth, point.1), y: point.1) }
        let axis = between(armAxis, point.1)
        return CGPoint(x: axis - 4.4 + (point.1 > 90 ? min(1.6, (point.1 - 90) * 0.06) : 0) + (point.0 - axis) * 0.8, y: point.1)
    }

    /// Contour lisse passant par tous les points.
    static func closed(_ points: [CGPoint]) -> Path {
        Path { path in
            let count = points.count
            path.move(to: points[0])
            for index in 0..<count {
                let a = points[(index + count - 1) % count], b = points[index], c = points[(index + 1) % count], d = points[(index + 2) % count]
                path.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                              control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
            }
            path.closeSubpath()
        }
    }

    // MARK: - Anatomie

    /// Moitié gauche de l'image miroir : du cou à l'épaule, le bras, puis le flanc et la jambe.
    private static let torsoTop: [(Double, Double)] = [(6, 24), (6.4, 31), (8, 36), (14.5, 40), (21, 42.4)]
    private static let arm: [(Double, Double)] = [(27, 45), (31.2, 51), (32.6, 60), (33, 70), (33.2, 79), (34, 87), (37, 95), (37.4, 104), (36.4, 118),
        (38.4, 125), (39.6, 133), (38.4, 141), (36, 144.5), (34, 140), (33.2, 134), (31.8, 130), (32, 119), (29.6, 105), (27.4, 94), (27, 86), (25.8, 74), (24.2, 63.5)]
    private static let torso: [(Double, Double)] = [(23.4, 67), (22.4, 77), (19, 92), (18.8, 101), (20.6, 112), (23, 126), (22.8, 143), (19.6, 163), (17.6, 174), (17.8, 182),
        (19.8, 193), (17.8, 208), (13.4, 224), (13.6, 230), (17, 236.5), (15.4, 240), (8, 240), (7, 235), (7.4, 224), (6.6, 206), (6.4, 193), (7.8, 180), (7, 170), (4, 150), (1.4, 128), (0.3, 122.5)]

    private typealias Drawn = (Muscle?, Bool, [(Double, Double)])
    private static let forearm: Drawn = (nil, true, [(28.6, 88.5), (32.6, 88), (35.8, 96), (35.8, 105), (34.8, 116), (33.2, 116), (31, 105), (28.8, 96)])

    private static let frontMuscles: [Drawn] = [
        (nil, false, [(7.2, 36.5), (13.5, 40.4), (19, 42.8), (9, 42.6), (4.5, 40.5)]),
        (.chest, false, [(0.8, 47.5), (7, 45), (16, 45.4), (21.6, 49.5), (23, 56.5), (20.4, 63), (13, 67.4), (5.5, 66.8), (0.8, 63.5)]),
        (.shoulders, true, [(20.6, 44.3), (26, 45.8), (30.4, 51), (31.6, 59), (30.6, 66), (27.6, 63.5), (25.4, 56), (23.2, 49.4)]),
        (.biceps, true, [(26.4, 65.4), (29.6, 68), (31.6, 74), (31.4, 81), (29.4, 85.4), (27.6, 81), (26.4, 73)]),
        forearm,
        (.abs, false, [(0.7, 69.6), (5.6, 69), (8.6, 70.8), (8.6, 75.6), (4.4, 76.8), (0.7, 76.4)]),
        (.abs, false, [(0.7, 78), (4.6, 78.2), (8.6, 77.4), (8.7, 84.6), (4.6, 85.8), (0.7, 85.4)]),
        (.abs, false, [(0.7, 87), (4.6, 87.2), (8.6, 86.4), (8.5, 94), (4.6, 95.4), (0.7, 95)]),
        (.abs, false, [(0.7, 96.6), (4.6, 96.8), (8.4, 95.8), (8.4, 103), (5.4, 112), (0.9, 118.5)]),
        (.abs, false, [(10.4, 72), (15, 69.6), (21, 69), (20.4, 78), (17.4, 91), (17.4, 101), (13.4, 108), (10, 104), (10.4, 88)]),
        (nil, false, [(1.4, 124), (6.8, 119.5), (7, 133), (4.6, 143), (2.6, 134)]),
        (.quads, false, [(17.8, 113), (21, 124), (21.2, 142), (18.4, 160), (15.8, 166.5), (14.6, 152), (16.2, 131)]),
        (.quads, false, [(8.4, 119.5), (13.4, 112.6), (15.4, 124), (13.8, 148), (12.4, 164), (10.4, 163), (8.2, 144)]),
        (.quads, false, [(6.6, 143), (9, 153), (10.6, 166), (9.4, 172), (7.4, 167), (5, 151)]),
        (nil, false, [(11.2, 183), (15, 182), (18, 193), (16.2, 207), (12.4, 221), (10.8, 205)]),
        (.calves, false, [(8, 186), (9.6, 186.5), (9.8, 199), (8.8, 212), (7.6, 200), (7.4, 193)])
    ]

    private static let backMuscles: [Drawn] = [
        (.back, false, [(0.7, 28), (4.6, 30.5), (7, 37), (13.6, 41), (19.6, 43.6), (13.6, 48.4), (8.6, 57), (4.2, 68), (0.7, 76)]),
        (.shoulders, true, [(21, 44.6), (26.4, 46), (30.4, 51.4), (31.6, 59), (30.2, 65), (27, 60), (23, 54), (17.8, 49.4)]),
        (.back, false, [(12.6, 52), (16.8, 51), (23, 58), (22.8, 63.4), (16.6, 63), (10, 60.4)]),
        (.back, false, [(9, 62.6), (16, 65.4), (22.2, 65.6), (21.2, 77), (17.4, 90), (11.8, 96.5), (6, 89), (5, 74)]),
        (.back, false, [(0.7, 79.5), (3.6, 77), (5, 90.4), (10, 98.6), (7.4, 103), (0.7, 108)]),
        (.triceps, true, [(29.4, 66.6), (31.6, 70), (32, 78), (30.8, 84.4), (29.4, 79), (28.6, 71)]),
        (.triceps, true, [(25.6, 64.5), (27.8, 70), (28.8, 79), (28.4, 85), (27, 81), (26, 73)]),
        forearm,
        (.glutes, false, [(0.8, 111), (6.6, 105.4), (14.6, 104), (19.6, 111), (21, 121), (17, 129.6), (8.6, 131.6), (0.8, 127.6)]),
        (.hamstrings, false, [(12, 134), (17, 132.6), (21, 129.6), (21, 145), (18, 162), (16, 172), (13.6, 161), (11.8, 147)]),
        (.hamstrings, false, [(3, 133), (6.8, 134.4), (10.4, 134.4), (10.4, 148), (11.8, 162), (9.2, 172), (7.4, 166), (4.6, 149)]),
        (.calves, false, [(12.8, 181), (16.2, 181), (18.6, 193), (16.8, 205), (13.6, 209), (12.4, 196)]),
        (.calves, false, [(8.6, 182), (11.4, 181), (11.2, 196), (11.8, 209), (8.8, 207), (7.4, 194)]),
        (nil, false, [(9.4, 211), (12, 212), (14.6, 210.6), (12.6, 222), (9.6, 222)])
    ]
}
