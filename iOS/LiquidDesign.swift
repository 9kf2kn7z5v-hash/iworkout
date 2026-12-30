import SwiftUI

// MARK: - Fond

/// Fond de l'app : une couleur calme et une lumière douce en haut, à la teinte du thème. Il est dessiné une seule fois
/// par thème, puis affiché comme une image : un fond animé obligeait à recalculer tout l'écran en continu.
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let image = Self.image(AppLook.shared.palette, liquid: IWTheme.isLiquid, dark: scheme == .dark) {
                Image(uiImage: image).resizable()
            } else { IWTheme.colors.background }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static let cache = NSCache<NSString, UIImage>()

    private static func image(_ palette: AppPalette, liquid: Bool, dark: Bool) -> UIImage? {
        let key = "\(palette.rawValue)-\(liquid)-\(dark)" as NSString
        if let known = cache.object(forKey: key) { return known }
        // Un point par pixel suffit à des formes aussi douces, et l'image reste légère.
        let renderer = ImageRenderer(content: BackdropArtwork(colors: palette.colors, editorial: palette == .encre, liquid: liquid, dark: dark)
            .frame(width: 402, height: 874).environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.uiImage else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

private struct BackdropArtwork: View {
    let colors: AppPalette.Colors
    let editorial: Bool
    let liquid: Bool
    let dark: Bool

    var body: some View {
        ZStack {
            colors.background
            if editorial {
                LinearGradient(colors: [colors.glow, colors.aura], startPoint: .top, endPoint: .bottom)
                Relief().stroke(dark ? colors.text.opacity(0.05) : .white.opacity(0.5), lineWidth: 1.6)
            } else if liquid {
                light(colors.glow, at: .init(x: 0.12, y: 0), radius: 520)
                light(colors.aura, at: .init(x: 1.05, y: 0.42), radius: 460)
                light(colors.glow, at: .init(x: 0, y: 1.02), radius: 430)
            } else if colors.isDuo {
                light(colors.aura, at: .init(x: 1.05, y: 0.12), radius: 520)
                light(colors.glow, at: .init(x: 0, y: -0.04), radius: 470)
                light(colors.aura, at: .init(x: 0.1, y: 1.05), radius: 420).opacity(0.7)
            } else {
                light(colors.glow, at: .init(x: 0.3, y: -0.06), radius: 430).opacity(dark ? 0.8 : 0.9)
            }
        }
    }

    private func light(_ color: Color, at center: UnitPoint, radius: CGFloat) -> some View {
        // Chute en douceur : un dégradé à deux couleurs laisse voir son bord.
        RadialGradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.62), location: 0.35),
                               .init(color: color.opacity(0.2), location: 0.7), .init(color: color.opacity(0), location: 1)],
                       center: center, startRadius: 0, endRadius: radius)
    }
}

/// Courbes de niveau : des boucles emboîtées, déformées de la même façon, qui ne se croisent jamais.
private struct Relief: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.width * 0.72, y: rect.height * 0.3)
        for ring in 1...30 {
            let radius = Double(ring) * 27
            for step in 0...120 {
                let angle = Double(step) / 120 * 2 * .pi
                let bend = 1 + 0.2 * sin(2 * angle + 0.7) + 0.09 * sin(3 * angle + 2) + 0.04 * sin(5 * angle)
                let point = CGPoint(x: center.x + cos(angle) * radius * bend * 0.8, y: center.y + sin(angle) * radius * bend)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
        return path
    }
}

// MARK: - Cartes

/// Surface d'une carte. Aucun flou calculé en direct : le fond est déjà doux, un voile suffit, et le défilement reste
/// fluide. L'ombre porte sur la forme seule, jamais sur le contenu ; en sombre, la clarté de la carte la remplace.
private struct CardSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), dark = scheme == .dark, glass = IWTheme.isLiquid && !opaque
        content
            .background {
                shape.fill(IWTheme.surface.opacity(glass ? 0.7 : 1))
                    .shadow(color: .black.opacity(dark || glass ? 0 : 0.055), radius: 12, y: 4)
            }
            // Couleur unie : un dégradé sur ce contour était repeint par le processeur à chaque image.
            .overlay { shape.strokeBorder(.white.opacity(dark ? 0.07 : glass ? 0.8 : 0), lineWidth: dark ? 0.5 : 1).allowsHitTesting(false) }
    }
}

extension View {
    /// Surface d'une carte : unie en design simple, translucide en design liquide.
    func iw_card(_ radius: CGFloat = IWTheme.cardCornerRadius) -> some View { modifier(CardSurface(radius: radius)) }
}

// MARK: - Jauge

/// Tube de verre rempli d'un liquide qui ondule tant qu'il est à l'écran. Le mouvement est confié au
/// système d'affichage : l'app elle-même ne calcule rien pendant ce temps.
struct LiquidGauge: View {
    /// Part remplie et part de départ, de 0 à 1.
    let level: Double
    let origin: Double
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var visible = false

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(IWTheme.track)
                Capsule().fill(color.opacity(0.22)).frame(width: area.size.width * min(1, max(0, origin)))
                LiquidTube(level: visible || reduceMotion ? level : 0, color: color, dark: scheme == .dark, still: reduceMotion)
                            }
        }
        .on_sight { visible = true }
    }
}

private struct LiquidTube: UIViewRepresentable {
    let level: Double
    let color: Color
    let dark: Bool
    let still: Bool

    func makeUIView(context: Context) -> LiquidTubeView { LiquidTubeView() }
    func updateUIView(_ view: LiquidTubeView, context: Context) {
        let tint = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        view.apply(level: min(1, max(0, level)), tint: tint, still: still)
    }
}

private final class LiquidTubeView: UIView {
    /// Le liquide entier glisse pour monter ; ses vagues défilent à l'intérieur.
    private let liquid = CALayer(), back = CAShapeLayer(), front = CAShapeLayer(), shine = CAGradientLayer()
    private var level = 0.0, still = false, drawn = CGSize.zero
    private static let period: CGFloat = 26

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.masksToBounds = true
        layer.addSublayer(liquid)
        [back, front, shine].forEach(liquid.addSublayer)
        shine.startPoint = CGPoint(x: 0, y: 0.5)
        shine.endPoint = CGPoint(x: 1, y: 0.5)
        shine.colors = [0, 0.4, 0].map { UIColor(white: 1, alpha: $0).cgColor }
        // Réveil de l'app : le système peut avoir retiré les mouvements.
        NotificationCenter.default.addObserver(self, selector: #selector(flow), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }

    func apply(level: Double, tint: UIColor, still: Bool) {
        quietly {
            front.fillColor = tint.cgColor
            back.fillColor = tint.withAlphaComponent(0.45).cgColor
        }
        if self.still != still { self.still = still; flow() }
        guard self.level != level else { return }
        let from = liquid.presentation()?.position.x ?? liquid.position.x
        self.level = level
        place()
        guard !still, bounds.width > 0 else { return }
        let rise = CABasicAnimation(keyPath: "position.x")
        rise.fromValue = from
        rise.duration = 1.5
        rise.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
        liquid.add(rise, forKey: "rise")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawn, bounds.width > 0 else { return }
        drawn = bounds.size
        quietly {
            layer.cornerRadius = bounds.height / 2
            liquid.bounds = bounds
            front.path = wave(lead: 0, phase: 0)
            back.path = wave(lead: 5, phase: .pi * 0.9)
            shine.frame = CGRect(x: -90, y: 0, width: 80, height: bounds.height)
        }
        place()
        flow()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { flow() }
    }

    private func place() {
        quietly { liquid.position = CGPoint(x: bounds.width * (level - 0.5) - (level <= 0 ? 16 : 0), y: bounds.midY) }
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// Bord droit ondulé, d'une période de plus que la hauteur : il peut défiler sans raccord.
    private func wave(lead: CGFloat, phase: CGFloat) -> CGPath {
        let path = CGMutablePath(), bottom = bounds.height + Self.period
        path.move(to: CGPoint(x: -20, y: -Self.period))
        for y in stride(from: -Self.period, through: bottom, by: 1) {
            path.addLine(to: CGPoint(x: bounds.width - 5 + lead + sin(y / Self.period * 2 * .pi + phase) * 3, y: y))
        }
        path.addLine(to: CGPoint(x: -20, y: bottom))
        path.closeSubpath()
        return path
    }

    @objc private func flow() {
        [front, back, shine].forEach { $0.removeAllAnimations() }
        guard !still, window != nil, bounds.width > 0 else { return }
        for (wave, duration) in [(front, 1.9), (back, 2.9)] {
            let roll = CABasicAnimation(keyPath: "transform.translation.y")
            roll.fromValue = 0
            roll.toValue = Self.period
            roll.duration = duration
            roll.repeatCount = .infinity
            roll.isRemovedOnCompletion = false
            roll.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
            wave.add(roll, forKey: "roll")
        }
        let glide = CABasicAnimation(keyPath: "transform.translation.x")
        glide.fromValue = 0
        glide.toValue = bounds.width + 180
        glide.duration = 2.4
        let pass = CAAnimationGroup()
        pass.animations = [glide]
        pass.duration = 4.2
        pass.repeatCount = .infinity
        pass.isRemovedOnCompletion = false
        pass.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        shine.add(pass, forKey: "glide")
    }
}
