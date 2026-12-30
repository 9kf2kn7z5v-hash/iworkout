import SwiftUI
import iWorkoutShared

/// Reproduction du cadran de la boussole de watchOS. Le repère bleu, dans l'anneau noir,
/// est du côté d'où vient le vent : en haut, le vent est de face.
struct WorkoutCompassPage: View {
    @Environment(WorkoutEngine.self) private var engine

    var body: some View {
        let weather = engine.liveMetrics.latestWeather ?? engine.currentSession?.weather.last
        // Sans capteur de cap, la direction de course mesurée par le GPS le remplace.
        let heading = engine.heading.headingDegrees
            ?? engine.direction.headingDegrees
        GeometryReader { area in
            // Proportions relevées sur la boussole native (écran de 396 × 484 points).
            let side = min(area.size.width, area.size.height * 396 / 484)
            let button = side * 72 / 396, edge = side * 25 / 396
            ZStack {
                CompassDial(heading: heading, reliable: engine.heading.isReliable, wind: weather?.windFromDegrees,
                            speed: weather?.windGustMs ?? weather?.windSpeedMs, isGust: weather?.windGustMs != nil)
                    .frame(width: side * 346 / 396, height: side * 346 / 396)
                    .position(x: area.size.width / 2, y: area.size.height / 2)
                if let weather {
                    corner(button) {
                        if let from = weather.windFromDegrees {
                            Image(systemName: "arrow.down").font(.system(size: button * 0.3, weight: .bold))
                                .rotationEffect(.degrees(from - (heading ?? 0))).foregroundStyle(WatchTheme.wind)
                        } else { Image(systemName: "wind").font(.system(size: button * 0.3)).foregroundStyle(WatchTheme.wind) }
                        Text(WatchTheme.number((weather.windGustMs ?? weather.windSpeedMs).map { WindMath.kmh(from_ms: $0) }))
                            .font(.system(size: button * 0.38, weight: .semibold, design: .rounded))
                    }
                    .position(x: edge + button / 2, y: area.size.height - button * 0.92)
                    .accessibilityLabel(Self.description(weather, heading: heading))
                    corner(button) {
                        Image(systemName: weather.displaySymbol).symbolRenderingMode(.multicolor).font(.system(size: button * 0.34))
                        Text(WatchTheme.number(weather.temperatureCelsius) + "°")
                            .font(.system(size: button * 0.34, weight: .semibold, design: .rounded))
                    }
                    .position(x: area.size.width - edge - button / 2, y: area.size.height - button * 0.92)
                    .accessibilityLabel(tr(grouped: "\(weather.condition?.label ?? tr("Température")), \(WatchTheme.number(weather.temperatureCelsius)) degrés"))
                }
                HStack(spacing: 4) {
                    Image(systemName: "mountain.2.fill").font(.system(size: button * 0.32))
                    Text(altitude).font(.system(size: button * 0.36, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                .padding(.horizontal, 7).frame(height: button * 0.48)
                .background(WatchTheme.card, in: Capsule())
                .position(x: area.size.width / 2, y: area.size.height - button * 0.6)
                .accessibilityElement(children: .ignore).accessibilityLabel(tr("Altitude ") + altitude)
            }
        }
        .ignoresSafeArea()
    }

    private var altitude: String {
        engine.liveMetrics.lastPosition.flatMap { $0.hasValidAltitude ? WatchTheme.number($0.altitude) + " M" : nil } ?? "-- M"
    }

    private func corner(_ size: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: -1, content: content).frame(width: size, height: size)
            .background(WatchTheme.card, in: Circle()).overlay(Circle().stroke(.white.opacity(0.08)))
            .accessibilityElement(children: .ignore)
    }

    static func description(_ weather: WeatherSnapshot, heading: Double?) -> String {
        let speed = (weather.windGustMs ?? weather.windSpeedMs).map { tr("\(weather.windGustMs == nil ? "" : tr(", rafales")) à \(WatchTheme.number(WindMath.kmh(from_ms: $0))) kilomètres par heure") } ?? ""
        guard let from = weather.windFromDegrees, let heading,
              let side = WindRelativeMath.side(wind_from: from, runner_heading: heading) else { return tr("Vent") + speed }
        return tr("Vent \(side.spoken)\(speed)")
    }
}

extension WindRelativeMath.Side {
    /// Orange : le vent freine. Vert : il pousse. Bleu : il vient de côté.
    var color: Color {
        switch self {
        case .front: Color(red: 1, green: 0.5, blue: 0.1)
        case .back: Color(red: 0.3, green: 0.9, blue: 0.35)
        case .left, .right: WatchTheme.wind
        }
    }
}

/// Angle continu : passer de 359° à 1° ne fait pas faire un tour complet.
private func unwrapped(_ value: Double, after turn: Double) -> Double {
    let delta = (value - turn).truncatingRemainder(dividingBy: 360)
    return turn + (delta > 180 ? delta - 360 : delta < -180 ? delta + 360 : delta)
}

/// Aiguille tournée vers le centre : le vent arrive sur le coureur. Dos creusé, angles adoucis et deux facettes.
private struct WindArrow: View {
    let color: Color

    private struct Half: Shape {
        var mirrored = false
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: mirrored ? rect.maxX : rect.minX, y: rect.minY),
                              control: CGPoint(x: rect.midX + (mirrored ? 1 : -1) * rect.width * 0.2, y: rect.minY + rect.height * 0.5))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.24))
            path.closeSubpath()
            return path
        }
    }

    var body: some View {
        GeometryReader { area in
            let round = StrokeStyle(lineWidth: area.size.width * 0.14, lineJoin: .round)
            ZStack {
                // Liseré sombre : l'aiguille se détache du fond clair comme du fond noir.
                ForEach([false, true], id: \.self) { Half(mirrored: $0).stroke(.black.opacity(0.85), style: StrokeStyle(lineWidth: area.size.width * 0.26, lineJoin: .round)) }
                ForEach([false, true], id: \.self) { Half(mirrored: $0).stroke(color, style: round) }
                Half().fill(color)
                Half(mirrored: true).fill(color)
                Half(mirrored: true).fill(.black.opacity(0.22))
            }
        }
    }
}

/// Mini boussole d'un écran de mesures. Le repère blanc fixe, en haut, est la direction de course relevée
/// par le GPS : le balancement du bras ne la fait pas tourner. À l'arrêt, le capteur de cap prend le relais.
/// La couronne porte le nord et le vent ; le centre ne contient que le chiffre, que rien ne recouvre.
struct MiniCompass: View {
    @Environment(WorkoutEngine.self) private var engine
    let size: CGFloat
    var style: WatchCompassStyle = .wind
    @State private var turn = 0.0
    @State private var shownSide: WindRelativeMath.Side?

    var body: some View {
        let weather = style == .wind ? engine.liveMetrics.latestWeather ?? engine.currentSession?.weather.last : nil
        let heading = engine.direction.headingDegrees
        let from = weather?.windFromDegrees
        let side = heading.flatMap { value in from.flatMap { WindRelativeMath.side(wind_from: $0, runner_heading: value, previous: shownSide) } }
        ZStack {
            Circle().fill(WatchTheme.card)
            dial.rotationEffect(.degrees(-turn)).opacity(heading == nil ? 0.35 : 1)
            if let from, let side {
                ZStack {
                    Circle().trim(from: 0, to: 0.16).rotation(.degrees(-90 - 28.8))
                        .stroke(side.color, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round)).padding(size * 0.0425)
                    WindArrow(color: side.color).frame(width: size * 0.21, height: size * 0.2).offset(y: -size * 0.355)
                }
                .rotationEffect(.degrees(from - turn))
            }
            if heading != nil {
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: size * 0.13)).foregroundStyle(.white)
                    .shadow(color: .black, radius: 1).offset(y: -size * 0.47)
            }
            center(weather, heading)
        }
        .frame(width: size, height: size).contentShape(Circle())
        .onAppear { turn = heading ?? 0 }
        .onChange(of: side, initial: true) { _, value in shownSide = value }
        .onChange(of: heading) { _, value in
            guard let value else { return }
            withAnimation(.easeOut(duration: 0.4)) { turn = unwrapped(value, after: turn) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([heading.map { tr("Cap \(CompassDial.cardinal($0))") } ?? tr("Boussole, cap indisponible"),
                             weather.map { WorkoutCompassPage.description($0, heading: heading) }].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }

    /// Couronne graduée : un trait tous les 30°, plus marqué à l'est, au sud et à l'ouest, et la lettre du nord.
    private var dial: some View {
        ZStack {
            ForEach(1..<12, id: \.self) { index in
                let strong = index % 3 == 0
                Capsule().fill(.white.opacity(strong ? 0.95 : 0.45)).frame(width: size * (strong ? 0.035 : 0.022), height: size * (strong ? 0.1 : 0.065))
                    .offset(y: -size * (strong ? 0.43 : 0.4475)).rotationEffect(.degrees(Double(index) * 30))
            }
            Text("N").font(.system(size: size * 0.18, weight: .heavy, design: .rounded)).foregroundStyle(CompassDial.orange)
                .rotationEffect(.degrees(turn)).offset(y: -size * 0.395)
        }
    }

    @ViewBuilder private func center(_ weather: WeatherSnapshot?, _ heading: Double?) -> some View {
        // Les rafales ; sans elles, le vent moyen, et le mot affiché le dit.
        let speed = (weather?.windGustMs ?? weather?.windSpeedMs).map { WatchTheme.number(WindMath.kmh(from_ms: $0)) }
        VStack(spacing: -size * 0.045) {
            Text(speed ?? heading.map(CompassDial.cardinal) ?? "–")
                .font(.system(size: size * (speed == nil ? 0.29 : 0.33), weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(speed != nil ? (weather?.windGustMs == nil ? tr("VENT") : tr("RAFALES")) : heading.map { "\(Int($0.rounded()) % 360)°" } ?? tr("CAP"))
                .font(.system(size: size * (speed == nil ? 0.17 : 0.125), weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
        }
        .monospacedDigit().lineLimit(1).fixedSize()
    }
}

fileprivate struct CompassDial: View {
    let heading: Double?
    let reliable: Bool
    let wind: Double?
    let speed: Double?
    let isGust: Bool
    @State private var turn = 0.0

    var body: some View {
        GeometryReader { area in
            let size = area.size.width
            ZStack {
                Rose().equatable().rotationEffect(.degrees(-turn))
                Circle().fill(.black).frame(width: size * 0.734)
                // Secteur clair : le champ de vision, 65° de part et d'autre du cap.
                Circle().trim(from: 0, to: 130.0 / 360).rotation(.degrees(-155))
                    .stroke(LinearGradient(colors: [Color(white: 0.36), Color(white: 0.17)], startPoint: .top, endPoint: .center),
                            lineWidth: size * 0.061)
                    .frame(width: size * 0.673, height: size * 0.673)
                Circle().fill(Self.paper).frame(width: size * 0.613)
                if let wind, let side {
                    // Large arc du côté d'où vient le vent, et flèche qui entre dans le cadran.
                    Circle().trim(from: 0, to: 0.22).rotation(.degrees(-129.6))
                        .stroke(side.color, style: StrokeStyle(lineWidth: size * 0.061, lineCap: .round))
                        .frame(width: size * 0.673, height: size * 0.673).rotationEffect(.degrees(wind - turn))
                    WindArrow(color: side.color)
                        .frame(width: size * 0.13, height: size * 0.145)
                        .offset(y: -size * 0.278).rotationEffect(.degrees(wind - turn))
                }
                if let wind, let side {
                    let angle = (wind - turn) * .pi / 180
                    VStack(spacing: -size * 0.012) {
                        Text(heading.map { "\(Self.cardinal($0)) \(reliable ? "" : "~")\(Int($0.rounded()) % 360)°" } ?? "")
                            .font(.system(size: size * 0.085, weight: .medium)).monospacedDigit()
                        Text(tr(stored: side.rawValue)).font(.system(size: size * (side == .front || side == .back ? 0.165 : 0.115), weight: .black, design: .rounded))
                        Text(speed.map { "\(isGust ? tr("Raf. ") : "")\(WatchTheme.number(WindMath.kmh(from_ms: $0))) km/h" } ?? tr("Vent"))
                            .font(.system(size: size * 0.07, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    .foregroundStyle(.black).lineLimit(1).fixedSize()
                    .offset(x: -sin(angle) * size * 0.045, y: cos(angle) * size * 0.05)
                } else {
                VStack(spacing: -size * 0.055) {
                    Text(heading.map(Self.cardinal) ?? "–").font(.system(size: size * 0.23, weight: .bold))
                    Text(heading.map { (reliable ? "" : "~") + "\(Int($0.rounded()) % 360)°" } ?? "--°")
                        .font(.system(size: size * 0.2, weight: .light)).monospacedDigit()
                }
                .foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7).frame(width: size * 0.56)
                }
            }
            .overlay(alignment: .top) {
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: size * 0.045))
                    .foregroundStyle(Self.orange).offset(y: -size * 0.058)
            }
        }
        .onAppear { turn = heading ?? 0 }
        .onChange(of: heading) { _, value in
            guard let value else { return }
            withAnimation(.linear(duration: 0.2)) { turn = unwrapped(value, after: turn) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading.map { tr("Cap \(Self.cardinal($0)), \(Int($0.rounded()) % 360) degrés") } ?? tr("Cap indisponible"))
    }

    private var side: WindRelativeMath.Side? {
        guard let wind, let heading else { return nil }
        return WindRelativeMath.side(wind_from: wind, runner_heading: heading)
    }

    static let paper = Color(white: 0.95)
    static let orange = Color(red: 1, green: 0.42, blue: 0.13)

    static func cardinal(_ value: Double) -> String {
        ["N", "NE", "E", "SE", "S", tr("SO"), tr("O"), tr("NO")][Int((WindMath.normalized_degrees(value) + 22.5) / 45) % 8]
    }

    /// Rose dessinée une seule fois puis simplement tournée.
    private struct Rose: View, Equatable {
        nonisolated static func == (lhs: Rose, rhs: Rose) -> Bool { true }

        var body: some View {
            Canvas { context, canvas in
                let size = canvas.width, center = CGPoint(x: size / 2, y: size / 2)
                context.fill(Path(ellipseIn: CGRect(origin: .zero, size: canvas)), with: .color(CompassDial.paper))
                for degree in 0..<360 {
                    // Les lettres E, S et O interrompent la graduation, comme sur l'original.
                    let gap = min(degree % 90, 90 - degree % 90)
                    if gap < 8, degree > 8, degree < 352 { continue }
                    let strong = degree % 30 == 0, angle = Double(degree) * .pi / 180
                    var tick = Path()
                    for radius in [0.488, strong ? 0.452 : degree % 10 == 0 ? 0.455 : 0.462] {
                        let point = CGPoint(x: center.x + sin(angle) * size * radius, y: center.y - cos(angle) * size * radius)
                        if radius == 0.488 { tick.move(to: point) } else { tick.addLine(to: point) }
                    }
                    context.stroke(tick, with: .color(strong ? .black : CompassDial.orange), lineWidth: size * (strong ? 0.006 : 0.0052))
                }
                for index in 0..<12 {
                    var layer = context
                    layer.translateBy(x: center.x, y: center.y)
                    layer.rotate(by: .degrees(Double(index) * 30))
                    let cardinal = index % 3 == 0
                    if index == 0 {
                        let mark = Text(Image(systemName: "chevron.up")).font(.system(size: size * 0.075, weight: .semibold))
                            .foregroundStyle(CompassDial.orange)
                        layer.draw(mark, at: CGPoint(x: 0, y: -size * 0.413))
                    } else {
                        let text = cardinal ? ["E", "S", tr("O")][index / 3 - 1] : "\(index * 30)"
                        layer.draw(Text(text).font(.system(size: size * (cardinal ? 0.125 : 0.072), weight: cardinal ? .semibold : .bold,
                                                           design: cardinal ? .default : .monospaced)).foregroundStyle(.black),
                                   at: CGPoint(x: 0, y: -size * (cardinal ? 0.428 : 0.411)))
                    }
                }
            }
        }
    }
}
