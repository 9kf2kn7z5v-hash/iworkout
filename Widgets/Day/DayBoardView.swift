import SwiftUI
import iWorkoutShared

/// Grand widget « Ma journée » : anneaux, nuit, énergie, distance, pas, pouls et stress estimé.
struct DayBoardView: View {
    let board: DayBoard
    let date: Date

    static let background = tone(0xFFFFFF, 0x0E1116)
    private static let move = tone(0xE8174B, 0xFF375F), exercise = tone(0x4C9A00, 0xA6F000), stand = tone(0x0092A8, 0x1FE0E8)
    /// De vide à plein.
    private static let vivid = [tone(0xFF2D78, 0xFF3B82), tone(0xFF8A1F, 0xFF9630), tone(0xFFCC00, 0xFFD92E), tone(0x4CD964, 0x5BEB72), tone(0x00CDB8, 0x16E3CC)]
    private static let track = Color.primary.opacity(0.08)

    fileprivate static func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    var body: some View {
        GeometryReader { area in
            VStack(spacing: 0) {
                circles(size: min(110, area.size.height * 0.31))
                Spacer(minLength: 8)
                energy
                Spacer(minLength: 8)
                facts
                Spacer(minLength: 8)
                stress
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .privacySensitive()
    }

    // MARK: Anneaux et nuit

    private func circles(size: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                ZStack {
                    DayRing(share: board.move?.share ?? 0, color: Self.move, width: size * 0.115)
                    DayRing(share: board.exercise?.share ?? 0, color: Self.exercise, width: size * 0.115).padding(size * 0.135)
                    DayRing(share: board.stand?.share ?? 0, color: Self.stand, width: size * 0.115).padding(size * 0.27)
                }
                .frame(width: size, height: size).widgetAccentable().accessibilityHidden(true)
                if board.needsRings == true {
                    Link(destination: URL(string: "iworkout-action://rings")!) {
                        Text("Touche ici pour autoriser les anneaux").font(.system(size: 11, weight: .semibold)).foregroundStyle(Self.move)
                            .multilineTextAlignment(.center).lineLimit(2).frame(height: 32)
                    }
                } else {
                    HStack(spacing: 4) {
                        goal("Bouger", board.move, board.moveIsTime ? "min" : "kcal", Self.move)
                        goal("Exercice", board.exercise, "min", Self.exercise)
                        goal("Debout", board.stand, "h", Self.stand)
                    }
                    .frame(height: 32)
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                NightRing(night: board.sleep).frame(width: size, height: size).accessibilityHidden(true)
                VStack(spacing: 0) {
                    Text(board.sleep.map { span($0.asleep) } ?? "—").font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text(board.sleep.map { "Score estimé : \($0.word)" } ?? "Nuit non mesurée").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .frame(height: 32)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(night)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func goal(_ name: String, _ ring: DayBoard.Ring?, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(ring.map { whole($0.value) } ?? "—").font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(color)
            Text(ring.map { "/\(whole($0.goal)) \(unit)" } ?? unit).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ring.map { "\(name) : \(whole($0.value)) sur \(whole($0.goal)) \(unit)" } ?? "\(name) : pas de mesure")
    }

    private var night: String {
        guard let sleep = board.sleep else { return "Nuit non mesurée" }
        let stages = SleepNight.Stage.allCases.compactMap { stage -> String? in
            let seconds = sleep.phases.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return seconds >= 60 ? "\(stage.label) \(span(seconds))" : nil
        }
        return "Sommeil \(span(sleep.asleep)), score estimé \(sleep.score) sur 100. " + stages.joined(separator: ", ")
    }

    private func span(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    // MARK: Énergie

    private var energy: some View {
        let level = board.energy?.level(at: date)
        let vivid = LinearGradient(colors: Self.vivid, startPoint: .leading, endPoint: .trailing)
        let color = level.map { Self.vivid[min(Self.vivid.count - 1, Int($0 / 100 * Double(Self.vivid.count)))] } ?? .secondary
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "bolt.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                Text(level.map(whole) ?? "—").font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("énergie").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                pair("Départ", board.energy.map { "\($0.morning)" } ?? "—")
                pair("Fatigue", board.fatigueWord ?? board.fatigue.map(whole) ?? "—").padding(.leading, 8)
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Self.track)
                    // Les couleurs tiennent à la place dans la barre ; ce qui a été dépensé depuis le réveil reste en clair.
                    vivid.opacity(0.28).mask(alignment: .leading) { Capsule().frame(width: bar.size.width * Double(board.energy?.morning ?? 0) / 100) }
                    if let level { vivid.mask(alignment: .leading) { Capsule().frame(width: max(10, bar.size.width * level / 100)) }.widgetAccentable() }
                }
            }
            .frame(height: 10).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func pair(_ name: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold)
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
    }

    // MARK: Distance, pas, pouls

    private var facts: some View {
        HStack(spacing: 0) {
            fact(board.meters.map { decimal($0 / (board.imperial ? 1_609.344 : 1_000)) }, board.imperial ? "mi" : "km", "Distance")
            fact(board.steps.map(whole), "", "Pas")
            fact(board.heart.map { whole($0.value) }, "bpm", board.heart.map { "Pouls · \(hour($0.timestamp))" } ?? "Pouls")
        }
    }

    private func fact(_ value: String?, _ unit: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—").font(.system(size: 21, weight: .semibold, design: .rounded))
                if value != nil, !unit.isEmpty { Text(unit).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.secondary) }
            }
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Stress

    private var stress: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("Stress estimé").foregroundStyle(.secondary)
                Text(board.stress?.word ?? "pas assez de relevés").fontWeight(.semibold)
                Spacer(minLength: 4)
                if let stress = board.stress { Text(hour(stress.latest)).foregroundStyle(.secondary) }
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
            GeometryReader { bar in
                let place = { (score: Double) in 5 + (bar.size.width - 10) * score / 100 }
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Self.tone(0x3DB5C9, 0x45C6DB), Self.tone(0xF2C14E, 0xF5C95C), Self.tone(0xE4573D, 0xFF6B4F)], startPoint: .leading, endPoint: .trailing))
                        .opacity(board.stress == nil ? 0.2 : 0.85).frame(height: 5)
                    if let stress = board.stress {
                        // Relevés précédents, puis le niveau actuel.
                        ForEach(stress.readings.dropLast().suffix(6), id: \.date) { reading in
                            Circle().fill(.white.opacity(0.85)).frame(width: 3, height: 3).offset(x: place(reading.score) - 1.5)
                        }
                        Circle().fill(.white).overlay(Circle().strokeBorder(.black.opacity(0.75), lineWidth: 2.5))
                            .frame(width: 13, height: 13).offset(x: min(bar.size.width - 13, max(0, place(stress.level) - 6.5))).widgetAccentable()
                    }
                }
                .frame(height: 13)
            }
            .frame(height: 13).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Textes

    private func whole(_ value: Double) -> String { value.rounded().formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "fr_FR"))) }
    private func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))) }
    private func hour(_ time: Date) -> String {
        Calendar.current.isDate(time, inSameDayAs: date) ? time.formatted(date: .omitted, time: .shortened) : "hier"
    }
}

/// Anneau aux bouts ronds. Au-delà de l'objectif, un second tour passe par-dessus le premier.
private struct DayRing: View {
    let share: Double
    let color: Color
    let width: CGFloat

    var body: some View {
        let line = StrokeStyle(lineWidth: width, lineCap: .round)
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: width)
            if share > 0 { Circle().trim(from: 0, to: min(1, share)).stroke(color, style: line).rotationEffect(.degrees(-90)) }
            if share > 1 {
                let extra = min(1, share - 1)
                Circle().trim(from: max(0, extra - 0.02), to: extra).stroke(color, style: line).rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.35), radius: 2)
                    .mask(Circle().stroke(lineWidth: width))
            }
        }
        .padding(width / 2)
    }
}

/// La nuit sur un seul anneau : elle commence en haut et tourne comme une horloge. Seule la couleur
/// change avec la phase, dans des teintes proches de celles de Santé.
private struct NightRing: View {
    let night: SleepNight?

    private static let colors: [SleepNight.Stage: Color] = [
        .awake: DayBoardView.tone(0xFF6E52, 0xFF7A5C), .rem: DayBoardView.tone(0x38B0EE, 0x5AC8FA),
        .core: DayBoardView.tone(0x0A7AFF, 0x2F8CFF), .deep: DayBoardView.tone(0x35349D, 0x5A57D6)
    ]

    var body: some View {
        Canvas { context, size in
            let line = size.width * 0.15
            func arc(_ from: Double, _ to: Double) -> Path {
                Path { $0.addArc(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: (size.width - line) / 2, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false) }
            }
            guard let night, night.end > night.start else {
                context.stroke(arc(0, 360), with: .color(.primary.opacity(0.08)), lineWidth: line)
                return
            }
            // Une petite ouverture en haut sépare le coucher du réveil.
            context.stroke(arc(-87, 267), with: .color(.primary.opacity(0.08)), lineWidth: line)
            let total = night.end.timeIntervalSince(night.start)
            func angle(_ date: Date) -> Double { -87 + 354 * date.timeIntervalSince(night.start) / total }
            // Les éveils passent en dernier : très courts, ils seraient recouverts.
            for phase in night.phases.filter({ $0.stage != .awake }) + night.phases.filter({ $0.stage == .awake }) {
                let from = angle(phase.start)
                context.stroke(arc(from, min(267, max(from + 1.5, angle(phase.end)))), with: .color(Self.colors[phase.stage]!), lineWidth: line)
            }
        }
        .overlay {
            VStack(spacing: 0) {
                Image(systemName: "bed.double.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Self.colors[.core]!)
                if let night { Text("\(night.score)").font(.system(size: 25, weight: .semibold, design: .rounded)) }
            }
        }
    }
}
