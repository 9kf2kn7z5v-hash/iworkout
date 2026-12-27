import SwiftUI

extension IWTheme {
    static var isLiquid: Bool { AppLook.shared.design == .liquid || isUnifiedInk }
    /// Thème Encre commun aux deux designs, à l'essai sur l'iPhone : `false` rend les deux anciens rendus.
    static let triesInk = true
    static var isUnifiedInk: Bool { triesInk && isEditorial }
    /// Blanc cassé des cartes de l'Encre simple : les crèmes 0xFAF2E3 et 0xFDF8EE ont été jugés trop foncés.
    static let inkCard = dynamic(light: 0xFFFCF6, dark: 0x1E3A55)
    static var colors: AppPalette.Colors { AppLook.shared.palette.colors }

    static func choice(_ simple: Color, _ liquid: Color) -> Color { isLiquid ? liquid : simple }

    /// Verre plus ou moins dense, selon l'apparence claire ou sombre. Une couleur créée à chaque
    /// affichage est toujours vue comme nouvelle et redessine la vue : à garder dans une constante.
    static func veil(light: Double, dark: Double) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: dark) : UIColor(white: 1, alpha: light) })
    }

    enum Glass {
        static let block = veil(light: 0.5, dark: 0.09)
        static let surface = veil(light: 0.62, dark: 0.13)
        static let row = veil(light: 0.72, dark: 0.15)
        static let tube = veil(light: 0.55, dark: 0.1)
        static let track = veil(light: 0.4, dark: 0.08)
        static let drop = veil(light: 0.85, dark: 0.22)
    }
}

// MARK: - Fond

/// Fond des icônes : dégradé profond, lueurs et rubans. Il est dessiné une seule fois par thème,
/// puis affiché comme une image : un fond animé obligeait à recalculer tout l'écran en continu.
struct LiquidBackdrop: View {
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
        let renderer = ImageRenderer(content: BackdropArtwork(colors: palette.colors, editorial: palette == .encre, liquid: liquid, dark: dark).frame(width: 402, height: 874)
            .environment(\.colorScheme, dark ? .dark : .light))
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
        if editorial { ink } else if let wash = colors.wash {
            ZStack {
                LinearGradient(stops: [.init(color: wash.top, location: 0), .init(color: wash.top, location: 0.1), .init(color: wash.middle, location: 0.32),
                                       .init(color: colors.background, location: liquid ? 0.75 : 0.55)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [wash.glow.opacity(0.75), wash.glow.opacity(0)], center: .init(x: 0.98, y: 0.24), startRadius: 0, endRadius: 270)
                if liquid {
                    ribbon(0.36, 0.08, 0.15, 0, dark ? 0.22 : 0.45)
                    ribbon(0.62, -0.13, 0.13, 1.9, dark ? 0.16 : 0.4)
                    ribbon(0.90, 0.09, 0.20, 3.4, dark ? 0.14 : 0.4)
                }
            }
        } else { classic }
    }

    /// Simple : lignes de relief sur le crème, quadrillage sur le bleu nuit. Liquide : couloirs de piste.
    @ViewBuilder private var ink: some View {
        if IWTheme.isUnifiedInk {
            ZStack {
                LinearGradient(colors: dark ? colors.deep : [Color(red: 0.85, green: 0.91, blue: 0.95), Color(red: 0.73, green: 0.83, blue: 0.90)], startPoint: .top, endPoint: .bottom)
                Relief().stroke(dark ? colors.gleam.opacity(0.16) : .white.opacity(0.55), lineWidth: 1.6)
            }
        } else if liquid {
            ZStack {
                LinearGradient(colors: dark ? colors.deep : colors.pale, startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [colors.glow.opacity(dark ? 0.16 : 0.8), .clear], center: .init(x: 0.05, y: 0.02), startRadius: 0, endRadius: 300)
                TrackLanes().stroke(LinearGradient(colors: [colors.gleam.opacity(dark ? 0.42 : 0.5), colors.gleam.opacity(dark ? 0.16 : 0.2)],
                                                   startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 17)
            }
        } else {
            ZStack {
                colors.background
                if dark {
                    Quadrille(step: 20).stroke(colors.gleam.opacity(0.09), lineWidth: 0.8)
                    Quadrille(step: 80).stroke(colors.gleam.opacity(0.1), lineWidth: 1.2)
                } else { Relief().stroke(.white.opacity(0.75), lineWidth: 1.6) }
            }
        }
    }

    private var classic: some View {
        ZStack {
            LinearGradient(colors: dark ? colors.deep : colors.pale, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [colors.glow.opacity(dark ? 0.55 : 0.6), .clear], center: .init(x: 0.04, y: 0.02), startRadius: 0, endRadius: 260)
            RadialGradient(colors: [colors.gleam.opacity(dark ? 0.4 : 0.35), .clear], center: .init(x: 1.05, y: 0.42), startRadius: 0, endRadius: 330)
            ribbon(0.12, 0.045, 0.10, 0.4, dark ? 0.42 : 0.8)
            ribbon(0.36, 0.08, 0.15, 0, dark ? 0.30 : 0.7)
            ribbon(0.62, -0.13, 0.13, 1.9, dark ? 0.24 : 0.6)
            ribbon(0.90, 0.09, 0.20, 3.4, dark ? 0.20 : 0.6)
        }
    }

    private func ribbon(_ level: Double, _ sway: Double, _ width: Double, _ phase: Double, _ strength: Double) -> some View {
        Ribbon(phase: phase, level: level, sway: sway, thickness: width)
            .fill(LinearGradient(colors: [colors.gleam.opacity(strength), .white.opacity(strength * 0.55), colors.flow.opacity(strength * 0.4)],
                                 startPoint: .leading, endPoint: .trailing))
    }
}

/// Couloirs d'une piste d'athlétisme, plus grande que l'écran.
private struct TrackLanes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let oval = CGRect(x: rect.width * 0.2, y: rect.height * 0.12, width: rect.width * 1.25, height: rect.height * 0.8)
        for lane in 0..<5 {
            let inset = CGFloat(lane) * 23
            path.addPath(Capsule(style: .circular).path(in: oval.insetBy(dx: inset, dy: inset)))
        }
        return path
    }
}

private struct Quadrille: Shape {
    let step: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX, through: rect.maxX, by: step) { path.move(to: CGPoint(x: x, y: rect.minY)); path.addLine(to: CGPoint(x: x, y: rect.maxY)) }
        for y in stride(from: rect.minY, through: rect.maxY, by: step) { path.move(to: CGPoint(x: rect.minX, y: y)); path.addLine(to: CGPoint(x: rect.maxX, y: y)) }
        return path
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

/// Route souple des icônes : large d'un côté, effilée de l'autre.
private struct Ribbon: Shape {
    let phase: Double
    let level: Double
    let sway: Double
    let thickness: Double

    func path(in rect: CGRect) -> Path {
        func edge(_ t: Double, _ side: Double) -> CGPoint {
            let wave = sin(t * 4.4 + phase) * sway + sin(t * 2.1 + phase * 0.6) * sway * 0.5
            let half = thickness * (0.12 + 0.88 * pow(sin((t * 0.85 + 0.1) * .pi), 2)) / 2
            return CGPoint(x: rect.minX + (t * 1.2 - 0.1) * rect.width, y: rect.minY + (level + wave + side * half) * rect.height)
        }
        var path = Path()
        let steps = 48
        for index in 0...steps {
            let point = edge(Double(index) / Double(steps), -1)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        for index in stride(from: steps, through: 0, by: -1) { path.addLine(to: edge(Double(index) / Double(steps), 1)) }
        path.closeSubpath()
        return path
    }
}

// MARK: - Verre

/// Surface d'une carte. Aucun flou calculé en direct : le fond est déjà doux, un voile suffit, et
/// le défilement reste fluide. L'ombre porte sur la forme seule, jamais sur le contenu.
private struct CardSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), dark = scheme == .dark
        let glass = IWTheme.isLiquid && !opaque
        content
            .background {
                shape.fill(IWTheme.isUnifiedInk ? IWTheme.inkCard : glass ? IWTheme.colors.card(dark: dark) : IWTheme.colors.surface)
                    .shadow(color: .black.opacity(dark ? 0.38 : 0.09), radius: dark ? 7 : 8, y: 3)
            }
            .overlay {
                // Couleur unie : un dégradé ici était repeint par le processeur sur toute la surface
                // de chaque carte, et coûtait à lui seul plus de la moitié du défilement.
                shape.strokeBorder(.white.opacity(glass ? (dark ? 0.2 : 0.75) : (dark ? 0.07 : 0)), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Surface d'une carte : unie en design simple, en verre en design liquide.
    func iw_card(_ radius: CGFloat = IWTheme.cardCornerRadius) -> some View { modifier(CardSurface(radius: radius)) }

    /// Trace un graphique de gauche à droite, ou de bas en haut, quand il arrive à l'écran.
    func iw_draw(rising: Bool = false) -> some View { modifier(DrawIn(rising: rising)) }

    /// Appelé une fois, quand la vue est réellement visible. `onAppear` part dès que la vue existe,
    /// souvent bien plus bas que l'écran : l'animation était finie avant d'avoir été vue.
    func on_sight(_ action: @escaping () -> Void) -> some View { modifier(Sight(action: action)) }
}

private struct Sight: ViewModifier {
    let action: () -> Void
    @State private var seen = false

    func body(content: Content) -> some View {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first ?? CGSize(width: 402, height: 874)
        content.onGeometryChange(for: Bool.self) { proxy in
            let frame = proxy.frame(in: .global)
            return frame.width > 0 && frame.minY + min(70, frame.height * 0.4) < screen.height - 80 && frame.maxY > 90
                && frame.midX > 0 && frame.midX < screen.width
        } action: { visible in
            guard visible, !seen else { return }
            seen = true
            action()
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

// MARK: - Nombres et jauges

/// Nombre qui monte jusqu'à sa valeur. Le texte lu par VoiceOver reste la valeur finale.
struct CountingText: View, @MainActor Animatable {
    var value: Double
    let format: (Double) -> String
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View { Text(format(value)) }
}

struct RisingNumber: View {
    let value: Double
    let format: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @State private var shown = 0.0
    @State private var arrived = false

    var body: some View {
        if reduceMotion || isPrinted { Text(format(value)) } else {
            // La valeur finale réserve la largeur : rien ne bouge autour pendant que le nombre monte.
            Text(format(value)).hidden().overlay(alignment: .leading) { CountingText(value: shown, format: format).fixedSize() }
                .on_sight { arrived = true; withAnimation(.smooth(duration: 1)) { shown = value } }
                .onChange(of: value) { if arrived { withAnimation(.smooth(duration: 0.6)) { shown = value } } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(format(value))
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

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
                Capsule().fill(IWTheme.Glass.tube)
                Capsule().fill(color.opacity(0.22)).frame(width: area.size.width * min(1, max(0, origin)))
                LiquidTube(level: visible || reduceMotion ? level : 0, color: color, dark: scheme == .dark, still: reduceMotion)
                Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5)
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

/// Choix de période : une goutte de verre glisse d'une option à l'autre.
struct LiquidPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let active = option == selection
                Button { withAnimation(reduceMotion ? nil : .bouncy(duration: 0.45, extraBounce: 0.08)) { selection = option } } label: {
                    Text(title(option)).font(.subheadline.weight(active ? .semibold : .regular)).foregroundStyle(IWTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if active {
                                Capsule().fill(IWTheme.Glass.drop)
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 0.5))
                                    .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "goutte", in: space)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3).background(IWTheme.Glass.track, in: Capsule())
    }
}
