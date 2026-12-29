import SwiftUI
import iWorkoutShared

/// Codes visuels de l'app Exercice d'Apple : fond noir, chiffres arrondis, temps en jaune.
enum WatchTheme {
    static let lime = Color(red: 0.62, green: 1, blue: 0.09)
    static let time = Color(red: 1, green: 0.9, blue: 0.13)
    static let heart = Color(red: 1, green: 0.23, blue: 0.27)
    static let elevation = Color(red: 0.44, green: 0.93, blue: 0.32)
    static let power = Color(red: 0.73, green: 0.55, blue: 1)
    static let wind = Color(red: 0.25, green: 0.8, blue: 1)
    static let card = Color(white: 0.13)

    static func zone(_ index: Int?) -> Color {
        switch index {
        case 1: Color(red: 0.24, green: 0.6, blue: 1)
        case 2: Color(red: 0.2, green: 0.86, blue: 0.86)
        case 3: Color(red: 0.5, green: 0.92, blue: 0.28)
        case 4: Color(red: 1, green: 0.62, blue: 0.1)
        case 5: Color(red: 1, green: 0.27, blue: 0.42)
        default: .gray
        }
    }

    static func number(_ value: Double?, decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "--" }
        return Formatters.number_string(value, decimals: decimals)
    }

    /// Allure sans son unité, écrite à part.
    static func pace(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "--'--\"" }
        return Formatters.pace_string(sec_per_km: value).replacingOccurrences(of: "/km", with: "")
    }
}

/// Une ligne de mesure : grand chiffre, unité, puis le nom sur deux lignes au plus.
struct MetricLine: View {
    let value: String
    var unit = ""
    var label = ""
    var color: Color = .white
    /// Cœur qui bat à côté de la valeur.
    var heart = false
    var size: CGFloat = 34

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: size, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
            if !unit.isEmpty {
                Text(unit).font(.system(size: size * 0.5, weight: .medium, design: .rounded)).foregroundStyle(color)
                    .lineLimit(1)
            }
            if heart { BeatingHeart(size: size * 0.45) }
            if !label.isEmpty {
                Text(label).font(.system(size: max(10, size * 0.32), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75)).lineLimit(2).minimumScaleFactor(0.8)
                    .alignmentGuide(.firstTextBaseline) { $0[.lastTextBaseline] }
                    .padding(.leading, 2)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Cœur rouge qui bat au rythme mesuré. Immobile sans mesure, en pause ou écran atténué.
struct BeatingHeart: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var still
    let size: CGFloat

    var body: some View {
        let image = Image(systemName: "heart.fill").font(.system(size: size)).foregroundStyle(WatchTheme.heart)
        if let rate = engine.liveMetrics.heartRateBpm, rate > 0, engine.state == .running, !dimmed, !still {
            let beat = 60 / min(200, max(40, rate))
            image.phaseAnimator([0.86, 1.14]) { heart, scale in heart.scaleEffect(scale) } animation: { scale in
                scale > 1 ? .easeOut(duration: beat * 0.35) : .easeInOut(duration: beat * 0.65)
            }
        } else { image }
    }
}

/// Chronomètre actif, avec les centièmes tant que l'écran est pleinement allumé.
struct WorkoutClock: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.isLuminanceReduced) private var dimmed
    var size: CGFloat = 38

    var body: some View {
        let paused = engine.state != .running
        // Après une heure, les centièmes ne sont plus affichés : redessiner 20 fois par seconde userait la batterie pour rien.
        let interval = dimmed ? 1 : engine.liveMetrics.elapsedActiveSeconds >= 3_600 ? 0.25 : 0.05
        TimelineView(.animation(minimumInterval: interval, paused: paused)) { context in
            Text(Self.text(engine.active_elapsed(now: context.date), precise: !dimmed))
                .font(.system(size: size, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(WatchTheme.time.opacity(paused ? 0.5 : 1)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityLabel("Temps " + Formatters.duration_string(seconds: engine.liveMetrics.elapsedActiveSeconds))
    }

    static func text(_ seconds: Double, precise: Bool) -> String {
        let total = max(0, Int(seconds)), minutes = total / 60 % 60, rest = total % 60
        if total >= 3_600 { return String(format: "%d:%02d:%02d", total / 3_600, minutes, rest) }
        guard precise else { return String(format: "%d:%02d", minutes, rest) }
        return String(format: "%d:%02d,%02d", minutes, rest, Int((max(0, seconds) - Double(total)) * 100))
    }
}

/// Icône de l'exercice et force du signal GPS, à hauteur de l'heure.
struct WorkoutBadge: View {
    @Environment(WorkoutEngine.self) private var engine

    var body: some View {
        // Relu à chaque seconde : un signal perdu ne produit plus aucune mise à jour.
        TimelineView(.periodic(from: .now, by: 2)) { context in
            HStack(spacing: 4) {
                Image(systemName: engine.sport.symbol).foregroundStyle(.green).accessibilityLabel(engine.sport.title)
                // En pause, le GPS est coupé : seule la pause compte.
                if !engine.isIndoor, !engine.liveMetrics.isPaused {
                    let signal = Self.signal(engine.liveMetrics.lastPosition, now: context.date, paused: engine.liveMetrics.isPaused)
                    Image(systemName: signal.color == nil ? "location.slash.fill" : "location.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(signal.color ?? .gray).accessibilityLabel(signal.label)
                }
                if engine.liveMetrics.isPaused {
                    Text("PAUSE").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(WatchTheme.time, in: Capsule())
                        .fixedSize().accessibilityLabel("En pause")
                }
            }
            .font(.system(size: 17, weight: .semibold))
        }
    }

    static func signal(_ position: GPSSample?, now: Date, paused: Bool, maxAge: TimeInterval = 15) -> (label: String, color: Color?) {
        if paused { return ("GPS en pause", nil) }
        guard let position, position.horizontalAccuracy > 0, now.timeIntervalSince(position.timestamp) <= maxAge else {
            return ("Recherche du GPS", nil)
        }
        if position.horizontalAccuracy <= 10 { return ("GPS fort", .green) }
        if position.horizontalAccuracy <= 25 { return ("GPS moyen", .orange) }
        return ("GPS faible", .red)
    }
}
