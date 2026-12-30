import SwiftUI
import UIKit

// Mouvements de l'app. Trois règles : un mouvement répond à un geste ou accompagne une arrivée, il ne se répète pas
// tout seul, et il s'efface avec « Réduire les animations » comme dans une image exportée (`isPrinted`).

enum Motion {
    /// Réponse à un geste : immédiate, avec un léger rebond.
    static let tap = Animation.spring(duration: 0.28, bounce: 0.34)
    /// Changement de valeur ou d'état.
    static let change = Animation.snappy(duration: 0.38, extraBounce: 0.06)
    /// Arrivée d'un bloc à l'écran.
    static let arrive = Animation.spring(duration: 0.55, bounce: 0.2)
}

// MARK: - Arrivée à l'écran

extension View {
    /// Trace un graphique de gauche à droite, ou de bas en haut, quand il arrive à l'écran.
    func iw_draw(rising: Bool = false) -> some View { modifier(DrawIn(rising: rising)) }

    /// Appelé une fois, quand la vue est réellement visible. `onAppear` part dès que la vue existe,
    /// souvent bien plus bas que l'écran : l'animation était finie avant d'avoir été vue.
    func on_sight(_ action: @escaping () -> Void) -> some View { modifier(Sight(action: action)) }

    /// Carte d'une page : elle monte à sa place à l'ouverture, juste après celle qui la précède.
    func iw_enters(_ rank: Int) -> some View { modifier(Entrance(rank: rank)).iw_settles() }

    /// Carte d'une longue page : elle prend sa taille en entrant par le bas de l'écran.
    func iw_settles() -> some View { modifier(Settling()) }
}

private struct Sight: ViewModifier {
    let action: () -> Void
    @State private var seen = false
    @MainActor private static let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first ?? CGSize(width: 402, height: 874)

    func body(content: Content) -> some View {
        let screen = Self.screen, seen = self.seen
        content.onGeometryChange(for: Bool.self) { proxy in
            // Déjà vue : plus rien à mesurer pendant le défilement.
            if seen { return true }
            let frame = proxy.frame(in: .global)
            return frame.width > 0 && frame.minY + min(70, frame.height * 0.4) < screen.height - 80 && frame.maxY > 90
                && frame.midX > 0 && frame.midX < screen.width
        } action: { visible in
            guard visible, !self.seen else { return }
            self.seen = true
            action()
        }
    }
}

private struct Entrance: ViewModifier {
    let rank: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    func body(content: Content) -> some View {
        let still = reduceMotion
        content
            .opacity(arrived || still ? 1 : 0)
            .offset(y: arrived || still ? 0 : 28)
            .onAppear {
                guard !arrived else { return }
                // Au-delà du premier écran, rien n'attend.
                withAnimation(Motion.arrive.delay(0.045 * Double(min(rank, 4)))) { arrived = true }
            }
    }
}

private struct Settling: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion
        // Une simple transformation, confiée au processeur graphique : la carte n'est pas redessinée. Elle a pris sa
        // taille dès qu'un cinquième est visible : au repos, toutes les cartes ont la même largeur.
        content.scrollTransition(.interactive.threshold(.visible(0.2)), axis: .vertical) { view, phase in
            view.scaleEffect(still ? 1 : 1 - 0.05 * max(0, phase.value), anchor: .top)
        }
    }
}

/// Avancement d'une animation d'arrivée, de 0 à 1. Toujours 1 dans une image exportée ou quand
/// « Réduire les animations » est actif.
struct Arrival<Content: View>: View {
    var duration = 0.9
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @State private var progress = 0.0

    var body: some View {
        if isPrinted || reduceMotion { content(1) } else {
            content(progress).on_sight { withAnimation(.smooth(duration: duration)) { progress = 1 } }
        }
    }
}

private struct DrawIn: ViewModifier {
    let rising: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @State private var shown = 0.0

    func body(content: Content) -> some View {
        if isPrinted || reduceMotion { content } else {
            content.clipShape(Curtain(open: shown, rising: rising))
                .on_sight { withAnimation(.smooth(duration: rising ? 0.8 : 1.1)) { shown = 1 } }
        }
    }
}

/// Rideau qui s'ouvre, avec une marge pour ne pas couper les libellés.
private struct Curtain: Shape {
    var open: Double
    let rising: Bool
    var animatableData: Double {
        get { open }
        set { open = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let full = rect.insetBy(dx: -12, dy: -12)
        return Path(rising ? CGRect(x: full.minX, y: full.maxY - full.height * open, width: full.width, height: full.height * open)
                    : CGRect(x: full.minX, y: full.minY, width: full.width * open, height: full.height))
    }
}

/// Part de disque qui s'ouvre depuis le haut, dans le sens des aiguilles d'une montre.
struct Sweep: Shape {
    var open: Double
    var animatableData: Double {
        get { open }
        set { open = newValue }
    }
    func path(in rect: CGRect) -> Path {
        guard open < 0.999 else { return Path(rect) }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return Path { path in
            path.move(to: center)
            path.addArc(center: center, radius: rect.width + rect.height, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * open), clockwise: false)
            path.closeSubpath()
        }
    }
}

// MARK: - Nombres

/// Nombre dont les chiffres roulent jusqu'à leur valeur, à l'arrivée puis à chaque changement.
struct RisingNumber: View {
    let value: Double
    let format: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @State private var arrived = false

    var body: some View {
        if reduceMotion || isPrinted { Text(format(value)) } else {
            // La valeur finale réserve la largeur : rien ne bouge autour pendant que les chiffres roulent.
            Text(format(value)).hidden().overlay(alignment: .leading) {
                Text(format(arrived ? value : 0)).contentTransition(.numericText(value: arrived ? value : 0))
            }
            .animation(Motion.change, value: value)
            .on_sight { withAnimation(.smooth(duration: 0.8)) { arrived = true } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(format(value))
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

// MARK: - Toucher

/// Retour tactile d'une carte ou d'un bouton : il s'enfonce sous le doigt et rebondit en le quittant.
struct IWCardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : Motion.tap, value: configuration.isPressed)
    }
}

// MARK: - Fête

/// Pluie de confettis lancée par un changement de `trigger`, puis plus rien. Le système d'affichage calcule la chute.
struct Confetti: UIViewRepresentable {
    let trigger: Int
    let colors: [Color]

    func makeUIView(context: Context) -> ConfettiView {
        let view = ConfettiView()
        view.trigger = trigger
        return view
    }

    func updateUIView(_ view: ConfettiView, context: Context) {
        guard view.trigger != trigger else { return }
        view.trigger = trigger
        if !context.environment.accessibilityReduceMotion { view.burst(colors.map { UIColor($0).resolvedColor(with: view.traitCollection) }) }
    }

    final class ConfettiView: UIView {
        fileprivate var trigger = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { nil }

        private static let paper = UIGraphicsImageRenderer(size: CGSize(width: 7, height: 10)).image { context in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 7, height: 10), cornerRadius: 2).fill()
        }.cgImage

        fileprivate func burst(_ colors: [UIColor]) {
            let emitter = CAEmitterLayer()
            emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
            emitter.emitterSize = CGSize(width: 12, height: 12)
            emitter.beginTime = CACurrentMediaTime()
            emitter.emitterCells = colors.map { color in
                let cell = CAEmitterCell()
                cell.contents = Self.paper
                cell.color = color.cgColor
                cell.birthRate = 75
                cell.lifetime = 1.5
                cell.lifetimeRange = 0.4
                cell.velocity = 240
                cell.velocityRange = 110
                cell.emissionLongitude = -.pi / 2
                cell.emissionRange = .pi * 0.55
                cell.yAcceleration = 520
                cell.spin = 3
                cell.spinRange = 8
                cell.scale = 0.75
                cell.scaleRange = 0.3
                cell.alphaSpeed = -0.6
                return cell
            }
            layer.addSublayer(emitter)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { emitter.birthRate = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { emitter.removeFromSuperlayer() }
        }
    }
}
