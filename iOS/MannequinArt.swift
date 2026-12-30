import SwiftUI
import iWorkoutShared

/// Mannequin choisi dans les réglages.
enum Mannequin: String, CaseIterable, Identifiable, Sendable {
    case male, female
    static let key = "strengthMannequin"
    var id: String { rawValue }
    var title: String { self == .male ? tr("Homme") : tr("Femme") }
}

/// Images du mannequin : le corps et chacun de ses muscles sont préparés une fois à la bonne taille, puis
/// seulement affichés. Allumer un muscle ne redessine donc jamais le corps.
enum MannequinArt {
    struct View: Hashable, Sendable {
        let kind: Mannequin
        let back: Bool
    }

    /// Image, et sa place dans la vue entière (de 0 à 1).
    struct Patch: Sendable {
        let image: CGImage
        let frame: CGRect
    }

    static let aspect = MannequinDrawing.size.width / MannequinDrawing.size.height
    /// Pixels de l'image par unité du dessin : net jusqu'à 400 points de haut sur l'iPhone, 280 sur la montre.
    #if os(watchOS)
    private static let scale = 560 / MannequinDrawing.size.height
    #else
    private static let scale = 1_200 / MannequinDrawing.size.height
    #endif

    private struct Key: Hashable { let view: View, muscle: Muscle? }

    /// Partagé entre l'affichage et la préparation en arrière-plan.
    private final class Shelf: @unchecked Sendable {
        private let lock = NSLock()
        private var patches: [Key: Patch] = [:]

        func patch(_ key: Key, _ paint: () -> Patch?) -> Patch? {
            if let known = lock.withLock({ patches[key] }) { return known }
            guard let fresh = paint() else { return nil }
            lock.withLock { patches[key] = fresh }
            return fresh
        }
    }

    private static let shelf = Shelf()

    static func body(_ view: View) -> Patch? {
        shelf.patch(Key(view: view, muscle: nil)) {
            guard let source = UIImage(named: MannequinDrawing.imageName(view.kind, back: view.back))?.cgImage else { return nil }
            return paint(CGRect(origin: .zero, size: MannequinDrawing.size)) { MannequinDrawing.drawBody(source, in: $0) }
        }
    }

    /// Nil quand le muscle ne se voit pas de ce côté.
    static func muscle(_ muscle: Muscle, _ view: View) -> Patch? {
        guard let path = MannequinDrawing.muscles(view.kind, back: view.back)[muscle] else { return nil }
        return shelf.patch(Key(view: view, muscle: muscle)) {
            guard let body = body(view)?.image else { return nil }
            return paint(path.boundingBox.insetBy(dx: -12, dy: -12).integral) { MannequinDrawing.drawMuscle(path, body: body, in: $0) }
        }
    }

    /// Dessine d'avance, hors du fil d'affichage, ce que la première page de musculation montrera.
    static func prepare(_ kind: Mannequin, muscles: [Muscle]) {
        for back in [false, true] {
            let view = View(kind: kind, back: back)
            _ = body(view)
            for item in muscles { _ = muscle(item, view) }
        }
    }

    private static func paint(_ area: CGRect, _ draw: (CGContext) -> Void) -> Patch? {
        let width = Int((area.width * scale).rounded(.up)), height = Int((area.height * scale).rounded(.up)), whole = MannequinDrawing.size
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Repère du dessin : origine en haut à gauche, y vers le bas.
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        draw(context)
        return context.makeImage().map {
            Patch(image: $0, frame: CGRect(x: area.minX / whole.width, y: area.minY / whole.height,
                                           width: Double(width) / scale / whole.width, height: Double(height) / scale / whole.height))
        }
    }

    // MARK: - Toucher

    /// Muscle touché, ou le plus proche à portée de doigt. Le point va de 0 à 1 dans la vue entière.
    static func muscle(at point: CGPoint, _ view: View) -> Muscle? {
        let x = point.x * MannequinDrawing.size.width, y = point.y * MannequinDrawing.size.height
        let shapes = MannequinDrawing.muscles(view.kind, back: view.back)
        for reach in stride(from: 0.0, through: 72, by: 12) {
            for step in 0..<(reach == 0 ? 1 : 16) {
                let angle = Double(step) / 8 * .pi, probe = CGPoint(x: x + cos(angle) * reach, y: y + sin(angle) * reach)
                if let found = Muscle.allCases.first(where: { shapes[$0]?.contains(probe) == true }) { return found }
            }
        }
        return nil
    }
}

/// Une vue du mannequin. Chaque muscle s'allume et s'éteint seul, sans redessiner le corps.
struct MannequinView: View {
    let view: MannequinArt.View
    /// Force de la couleur de chaque muscle, de 0 à 1.
    let muscles: [Muscle: Double]

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .topLeading) {
                if let body = MannequinArt.body(view) { layer(body, area.size) }
                ForEach(Muscle.allCases.filter { muscles[$0] != nil }) { muscle in
                    if let patch = MannequinArt.muscle(muscle, view) {
                        layer(patch, area.size).opacity(muscles[muscle] ?? 0)
                            .transition(.opacity)
                    }
                }
            }
        }
        .aspectRatio(MannequinArt.aspect, contentMode: .fit)
    }

    private func layer(_ patch: MannequinArt.Patch, _ size: CGSize) -> some View {
        Image(decorative: patch.image, scale: 1).resizable().interpolation(.high)
            .frame(width: patch.frame.width * size.width, height: patch.frame.height * size.height)
            .position(x: patch.frame.midX * size.width, y: patch.frame.midY * size.height)
    }
}
