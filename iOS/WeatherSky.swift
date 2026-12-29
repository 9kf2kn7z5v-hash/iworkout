import SwiftUI
import iWorkoutShared

/// Ciel d'une carte : dégradé, astre, nuages en volume, puis pluie ou neige.
/// Les nuages sont calculés une seule fois ; ensuite, ils ne font que glisser.
struct WeatherSky: View {
    let condition: WeatherCondition
    let light: SkyLight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// La carte est à l'écran : hors de vue, rien n'est redessiné.
    @State private var isSeen = true
    @State private var isOpen = true
    @State private var clouds: [CGImage] = []

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / rate, paused: reduceMotion || savesPower || !isSeen || !isOpen || scenePhase != .active)) { time in
            let now = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36_000)
            Canvas(rendersAsynchronously: true) { context, size in draw(&context, size, now) }
        }
        .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY > 0 && $0.frame(in: .global).minY < 1_000 } action: { isSeen = $0 }
        .onAppear { isOpen = true }
        .onDisappear { isOpen = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        .task(id: condition) {
            let kind = condition
            clouds = await Task.detached(priority: .userInitiated) { CloudTexture.layers(kind) }.value
        }
        .accessibilityHidden(true)
    }

    /// Des nuages qui glissent n'ont pas besoin de la cadence d'une averse.
    private var rate: Double {
        switch condition {
        case .drizzle, .rain, .storm, .snow: 30
        case .clear, .partlyCloudy, .cloudy, .fog: 15
        }
    }

    // MARK: - Couleurs

    private var colors: [Color] {
        func mix(_ values: UInt...) -> [Color] { values.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) } }
        return switch (condition, light) {
        case (.clear, .day), (.partlyCloudy, .day): mix(0x1757A6, 0x2C74BE, 0x4B8FCB)
        case (.clear, .golden), (.partlyCloudy, .golden): mix(0x2B3F78, 0x7B4F86, 0xC76A5B)
        case (.clear, .night), (.partlyCloudy, .night): mix(0x060B1F, 0x101C40, 0x233463)
        case (.cloudy, .night), (.fog, .night): mix(0x12171F, 0x1F2833, 0x303B48)
        case (.cloudy, _): mix(0x4A6078, 0x61788F, 0x7689A0)
        case (.fog, _): mix(0x5E6B76, 0x73808A, 0x7F8B94)
        case (.drizzle, .night), (.rain, .night): mix(0x0B121C, 0x172230, 0x263546)
        case (.drizzle, _): mix(0x3F566C, 0x546C82, 0x6A8196)
        case (.rain, _): mix(0x26394D, 0x3A5168, 0x526A80)
        case (.snow, .night): mix(0x141C2C, 0x26324A, 0x3D4B66)
        case (.snow, _): mix(0x5A7590, 0x708AA3, 0x819AB1)
        case (.storm, _): mix(0x14162A, 0x272A47, 0x40415F)
        }
    }

    // MARK: - Dessin

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, _ now: Double) {
        let area = CGRect(origin: .zero, size: size)
        context.fill(Path(area), with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.15, y: size.height)))
        let open = condition == .clear || condition == .partlyCloudy
        if open, light == .night { stars(context, size, now) }
        if open { light == .night ? moon(context, size) : sun(context, size, now) }
        for (index, image) in clouds.enumerated() { cloud(context, size, image, index, now) }
        switch condition {
        case .rain: rain(context, size, now, count: 90, length: 17)
        case .drizzle: rain(context, size, now, count: 45, length: 9)
        case .storm: lightning(context, size, now); rain(context, size, now, count: 80, length: 19)
        case .snow: snow(context, size, now)
        default: break
        }
        // Voile sous le texte : la lisibilité ne dépend pas de la forme des nuages.
        context.fill(Path(area), with: .linearGradient(Gradient(colors: [.black.opacity((condition == .partlyCloudy ? 0.46 : 0.3) + (contrast == .increased ? 0.25 : 0)), .clear]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
        context.fill(Path(area), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.2)]), startPoint: CGPoint(x: 0, y: size.height * 0.45), endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func glow(_ context: GraphicsContext, _ center: CGPoint, _ radius: Double, _ stops: [Gradient.Stop]) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                     with: .radialGradient(Gradient(stops: stops), center: center, startRadius: 0, endRadius: radius))
    }

    private func sun(_ context: GraphicsContext, _ size: CGSize, _ now: Double) {
        let golden = light == .golden, center = CGPoint(x: size.width * 0.84, y: size.height * (golden ? 0.5 : 0.2))
        let tint = golden ? Color(red: 1, green: 0.72, blue: 0.42) : Color(red: 1, green: 0.95, blue: 0.8)
        let breath = 1 + 0.03 * sin(now * 0.5)
        // Halo fondu normalement : ajouté à la lumière du bleu, il saturait en un anneau cyan.
        glow(context, center, size.width * 0.5 * breath, [.init(color: tint.opacity(0.42), location: 0), .init(color: tint.opacity(0.2), location: 0.22), .init(color: tint.opacity(0.06), location: 0.55), .init(color: tint.opacity(0), location: 1)])
        glow(context, center, 44 * breath, [.init(color: tint.opacity(0.95), location: 0), .init(color: tint.opacity(0.4), location: 0.5), .init(color: tint.opacity(0), location: 1)])
        glow(context, center, 19, [.init(color: .white, location: 0), .init(color: .white, location: 0.78), .init(color: .white.opacity(0), location: 1)])
    }

    private func moon(_ context: GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width * 0.84, y: size.height * 0.23), pale = Color(red: 0.93, green: 0.94, blue: 0.98)
        glow(context, center, 95, [.init(color: pale.opacity(0.3), location: 0), .init(color: pale.opacity(0.08), location: 0.4), .init(color: .clear, location: 1)])
        let disc = Path(ellipseIn: CGRect(x: center.x - 18, y: center.y - 18, width: 36, height: 36))
        context.fill(disc, with: .radialGradient(Gradient(colors: [.white, pale, Color(red: 0.72, green: 0.75, blue: 0.84)]), center: CGPoint(x: center.x - 6, y: center.y - 7), startRadius: 2, endRadius: 30))
        var inside = context
        inside.clip(to: disc)
        for (x, y, radius) in [(-6.0, -4.0, 5.0), (5, 3, 6.5), (-3, 8, 3.5), (8, -8, 3)] {
            glow(inside, CGPoint(x: center.x + x, y: center.y + y), radius, [.init(color: Color(red: 0.6, green: 0.63, blue: 0.72).opacity(0.45), location: 0), .init(color: .clear, location: 1)])
        }
    }

    private func stars(_ context: GraphicsContext, _ size: CGSize, _ now: Double) {
        for index in 0..<70 {
            let x = Self.random(index, 1) * size.width, y = Self.random(index, 2) * size.height * 0.8, radius = 0.4 + Self.random(index, 3) * 0.9
            let twinkle = 0.45 + 0.4 * sin(now * (0.5 + Self.random(index, 4)) + Double(index))
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(max(0.1, twinkle) * (1 - y / size.height))))
        }
    }

    private func cloud(_ context: GraphicsContext, _ size: CGSize, _ image: CGImage, _ index: Int, _ now: Double) {
        let width = size.width * (index == 0 ? 1.9 : 1.5), height = size.height * (condition == .partlyCloudy ? 1.0 : 1.15)
        let shift = (now * (index == 0 ? 3 : 6.5) + Double(index) * 140).truncatingRemainder(dividingBy: width)
        var layer = context
        layer.opacity = (light == .night ? 0.4 : 1) * (index == 0 ? 0.75 : 0.95)
        if light == .golden { layer.addFilter(.colorMultiply(Color(red: 1, green: 0.78, blue: 0.7))) }
        let picture = layer.resolve(Image(decorative: image, scale: 1))
        // L'image contient le motif deux fois : aucun raccord ne traverse la carte.
        layer.draw(picture, in: CGRect(x: -shift, y: -size.height * 0.08, width: width * 2, height: height * 1.1))
    }

    private func rain(_ context: GraphicsContext, _ size: CGSize, _ now: Double, count: Int, length: Double) {
        for near in [false, true] {
            var path = Path()
            let scale = near ? 1.0 : 0.6, speed = size.height * (near ? 2.3 : 1.5)
            for index in 0..<(near ? count / 2 : count) {
                let seed = index + (near ? 500 : 0), pace = 0.85 + Self.random(seed, 3) * 0.3
                let span = size.height + length * 2, fall = (Self.random(seed, 1) * span + now * speed * pace).truncatingRemainder(dividingBy: span) - length
                let x = Self.random(seed, 2) * (size.width + 40) - fall * 0.16
                path.move(to: CGPoint(x: x, y: fall))
                path.addLine(to: CGPoint(x: x - length * 0.16 * scale, y: fall + length * scale))
            }
            context.stroke(path, with: .color(Color(red: 0.86, green: 0.92, blue: 1).opacity(near ? 0.42 : 0.22)), style: StrokeStyle(lineWidth: near ? 1.2 : 0.7, lineCap: .round))
        }
    }

    private func snow(_ context: GraphicsContext, _ size: CGSize, _ now: Double) {
        for index in 0..<85 {
            let depth = Self.random(index, 3), radius = 0.8 + depth * 2.2, span = size.height + 12
            let fall = (Self.random(index, 1) * span + now * (14 + depth * 26)).truncatingRemainder(dividingBy: span) - 6
            let x = Self.random(index, 2) * size.width + sin(now * (0.5 + depth * 0.5) + Double(index)) * 7
            // Plus discrets du côté du texte : blanc sur blanc, il se lirait mal.
            let force = 0.35 + 0.65 * min(1, max(0, x / size.width * 1.7 - 0.5))
            glow(context, CGPoint(x: x, y: fall), radius * 1.4, [.init(color: .white.opacity((0.45 + depth * 0.5) * force), location: 0), .init(color: .white.opacity((0.4 + depth * 0.4) * force), location: 0.5), .init(color: .clear, location: 1)])
        }
    }

    /// Un éclair doux toutes les neuf secondes, jamais de clignotement rapide.
    private func lightning(_ context: GraphicsContext, _ size: CGSize, _ now: Double) {
        let moment = now.truncatingRemainder(dividingBy: 9), force = moment < 0.12 ? moment / 0.12 : max(0, 1 - (moment - 0.12) / 0.9)
        guard force > 0 else { return }
        var bright = context
        bright.blendMode = .plusLighter
        let top = CGPoint(x: size.width * 0.8, y: size.height * 0.16)
        glow(bright, top, size.width * 0.6, [.init(color: Color(red: 0.72, green: 0.74, blue: 1).opacity(0.55 * force), location: 0), .init(color: .clear, location: 1)])
        var bolt = Path(), point = top
        bolt.move(to: point)
        for index in 0..<7 {
            point = CGPoint(x: point.x + (Self.random(index, Int(now / 9) + 7) - 0.55) * 24, y: point.y + size.height * 0.085)
            bolt.addLine(to: point)
        }
        var halo = bright
        halo.addFilter(.blur(radius: 5))
        halo.stroke(bolt, with: .color(Color(red: 0.75, green: 0.78, blue: 1).opacity(force)), lineWidth: 5)
        bright.stroke(bolt, with: .color(.white.opacity(force)), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
    }

    /// Valeur stable entre 0 et 1 : la même goutte garde sa place d'une image à l'autre.
    private static func random(_ index: Int, _ salt: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: index &* 374_761_393 &+ salt &* 668_265_263)
        value = (value ^ (value >> 13)) &* 1_274_126_177
        return Double((value ^ (value >> 16)) & 0xFFFF) / 65_535
    }
}

/// Nuages en volume : un bruit à plusieurs échelles, éclairé par le haut. Le bord droit rejoint le gauche.
enum CloudTexture {
    private struct Style { let cover: Float, soft: Float, stretch: Float, light: Float, dark: Float, opacity: Float }

    static func layers(_ condition: WeatherCondition) -> [CGImage] {
        let styles: [Style] = switch condition {
        case .clear: []
        case .partlyCloudy: [Style(cover: 0.5, soft: 0.2, stretch: 1.3, light: 1, dark: 0.72, opacity: 0.6), Style(cover: 0.5, soft: 0.17, stretch: 1, light: 1, dark: 0.74, opacity: 0.9)]
        case .cloudy: [Style(cover: 0.36, soft: 0.34, stretch: 1, light: 0.9, dark: 0.55, opacity: 0.6), Style(cover: 0.5, soft: 0.26, stretch: 1, light: 0.98, dark: 0.58, opacity: 0.62)]
        case .fog: [Style(cover: 0.3, soft: 0.5, stretch: 3.4, light: 0.96, dark: 0.84, opacity: 0.5), Style(cover: 0.42, soft: 0.45, stretch: 4, light: 1, dark: 0.9, opacity: 0.45)]
        case .drizzle, .rain: [Style(cover: 0.32, soft: 0.36, stretch: 1.2, light: 0.62, dark: 0.26, opacity: 0.65), Style(cover: 0.48, soft: 0.28, stretch: 1.1, light: 0.72, dark: 0.3, opacity: 0.6)]
        case .snow: [Style(cover: 0.36, soft: 0.4, stretch: 1.2, light: 0.95, dark: 0.68, opacity: 0.5)]
        case .storm: [Style(cover: 0.3, soft: 0.34, stretch: 1.1, light: 0.48, dark: 0.12, opacity: 0.75), Style(cover: 0.46, soft: 0.26, stretch: 1, light: 0.58, dark: 0.14, opacity: 0.7)]
        }
        return styles.enumerated().compactMap { image($1, seed: UInt32(17 + $0 * 91)) }
    }

    private static func image(_ style: Style, seed: UInt32) -> CGImage? {
        let width = 640, height = 260
        var field = [Float](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width { field[y * width + x] = noise(Float(x) / Float(width), Float(y) / Float(height) * style.stretch, seed) } }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            // Les nuages se défont vers le bas de la carte.
            let fade = 1 - smooth(0.4, 0.92, Float(y) / Float(height))
            for x in 0..<width {
                let value = field[y * width + x], alpha = smooth(style.cover, style.cover + style.soft, value) * style.opacity * fade
                // Moins de matière au-dessus : la lumière arrive.
                let above = field[max(0, y - 12) * width + (x + 9) % width], far = field[max(0, y - 30) * width + (x + 20) % width]
                let lit = min(1, max(0, 0.55 + (value - above) * 2.6 + (value - far) * 1.5))
                let tone = style.dark + (style.light - style.dark) * lit, index = (y * width + x) * 4
                pixels[index] = UInt8(tone * alpha * 0.985 * 255)
                pixels[index + 1] = UInt8(tone * alpha * 0.993 * 255)
                pixels[index + 2] = UInt8(min(1, tone * 1.015) * alpha * 255)
                pixels[index + 3] = UInt8(alpha * 255)
            }
        }
        var twice = [UInt8]()
        twice.reserveCapacity(pixels.count * 2)
        for y in 0..<height { let row = pixels[(y * width * 4)..<((y + 1) * width * 4)]; twice += row; twice += row }
        guard let provider = CGDataProvider(data: Data(twice) as CFData) else { return nil }
        return CGImage(width: width * 2, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 8, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func smooth(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    private static func noise(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
        var total: Float = 0, weight: Float = 0.5, columns = 5, sum: Float = 0
        for octave in 0..<6 {
            total += weight * value(x * Float(columns), y * Float(columns) * 0.62, columns, seed &+ UInt32(octave) &* 57)
            sum += weight
            weight *= 0.52
            columns *= 2
        }
        return total / sum
    }

    private static func value(_ x: Float, _ y: Float, _ columns: Int, _ seed: UInt32) -> Float {
        let column = Int(x), row = Int(y), u = x - Float(column), v = y - Float(row)
        func corner(_ a: Int, _ b: Int) -> Float {
            var hash = UInt32(truncatingIfNeeded: (a % columns) &* 374_761_393 &+ b &* 668_265_263) &+ seed &* 1_442_695_040
            hash = (hash ^ (hash >> 13)) &* 1_274_126_177
            return Float((hash ^ (hash >> 16)) & 0xFFFF) / 65_535
        }
        let a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
        let top = corner(column, row) + (corner(column + 1, row) - corner(column, row)) * a
        let bottom = corner(column, row + 1) + (corner(column + 1, row + 1) - corner(column, row + 1)) * a
        return top + (bottom - top) * b
    }
}
