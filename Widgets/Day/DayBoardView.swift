import SwiftUI
import iWorkoutShared

/// Grand widget « Ma journée » : anneaux, nuit, énergie, stress estimé, distance, pas et pouls.
struct DayBoardView: View {
    let board: DayBoard
    let date: Date

    static let background = tone(0xFFFFFF, 0x0E1116)
    private static let move = tone(0xE8174B, 0xFF375F), exercise = tone(0x4C9A00, 0xA6F000), stand = tone(0x0092A8, 0x1FE0E8)
    /// De vide à plein.
    private static let vivid = [tone(0xFF2D78, 0xFF3B82), tone(0xFF8A1F, 0xFF9630), tone(0xFFCC00, 0xFFD92E), tone(0x4CD964, 0x5BEB72), tone(0x00CDB8, 0x16E3CC)]
    /// Tous les chiffres du widget, hors score de la nuit.
    private static let figure = Font.system(size: 16, weight: .semibold, design: .rounded)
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
                stress
                Spacer(minLength: 8)
                facts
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
                        Text(tr("Touche ici pour autoriser les anneaux")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Self.move)
                            .multilineTextAlignment(.center).lineLimit(2).frame(height: 32)
                    }
                } else {
                    HStack(spacing: 4) {
                        goal(tr("Bouger"), board.move, board.moveIsTime ? "min" : "kcal", Self.move)
                        goal(tr("Exercice"), board.exercise, "min", Self.exercise)
                        goal(tr("Debout"), board.stand, "h", Self.stand)
                    }
                    .frame(height: 32)
                }
            }
            .frame(maxWidth: .infinity)
            Link(destination: URL(string: "iworkout-action://sleep")!) {
            VStack(spacing: 8) {
                NightRing(night: board.sleep).frame(width: size, height: size).accessibilityHidden(true)
                VStack(spacing: 0) {
                    Text(board.sleep.map { span($0.asleep) } ?? "—").font(Self.figure)
                    Text(board.sleep.map { tr("Score estimé : \($0.word)") } ?? tr("Nuit non mesurée")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .frame(height: 32)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(night)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(Color.primary, Color.secondary)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Ouvre la carte Sommeil"))
        }
    }

    private func goal(_ name: String, _ ring: DayBoard.Ring?, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(ring.map { whole($0.value) } ?? "—").font(Self.figure).foregroundStyle(color)
            Text(ring.map { "/\(whole($0.goal)) \(unit)" } ?? unit).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ring.map { tr("\(name) : \(whole($0.value)) sur \(whole($0.goal)) \(unit)") } ?? tr("\(name) : pas de mesure"))
    }

    private var night: String {
        guard let sleep = board.sleep else { return tr("Nuit non mesurée") }
        let stages = SleepNight.Stage.allCases.compactMap { stage -> String? in
            let seconds = sleep.phases.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return seconds >= 60 ? "\(stage.label) \(span(seconds))" : nil
        }
        return tr("Sommeil \(span(sleep.asleep)), score estimé \(sleep.score) sur 100. ") + stages.joined(separator: ", ")
    }

    private func span(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : tr("\(minutes / 60) h \(String(format: "%02d", minutes % 60))")
    }

    // MARK: Énergie et stress

    private static let calm = [tone(0x3DB5C9, 0x45C6DB), tone(0xF2C14E, 0xF5C95C), tone(0xE4573D, 0xFF6B4F)]

    /// Restant sur départ : « 72/85 ».
    private var energy: some View {
        let level = board.energy?.level(at: date), start = board.energy.map { Double($0.morning) }
        return gauge("bolt.fill", level.map { "\(whole($0))/\(whole(start ?? 0))" }, tr("énergie"), level: level, start: start, colors: Self.vivid)
            .accessibilityLabel(level.map { tr("Énergie : \(whole($0)), sur \(whole(start ?? 0)) au réveil") } ?? tr("Énergie non mesurée"))
    }

    private var stress: some View {
        gauge("waveform.path.ecg", board.stress?.word, tr("stress estimé"), note: board.stress.map { hour($0.latest) }, level: board.stress?.level, colors: Self.calm)
            .accessibilityLabel(board.stress.map { tr("Stress estimé : \($0.word), relevé \(hour($0.latest))") } ?? tr("Stress : pas assez de relevés"))
    }

    /// Une valeur, son nom, puis une barre remplie jusqu'au niveau. Les couleurs tiennent à la place dans la barre.
    private func gauge(_ symbol: String, _ value: String?, _ name: String, note: String? = nil, level: Double?, start: Double? = nil, colors: [Color]) -> some View {
        let gradient = LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
        let color = level.map { colors[min(colors.count - 1, max(0, Int($0 / 100 * Double(colors.count))))] } ?? .secondary
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color).frame(width: 16)
                Text(value ?? "—").font(Self.figure)
                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let note { Text(note).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.secondary) }
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Self.track)
                    // Ce qui a été dépensé depuis le réveil reste en clair.
                    if let start { gradient.opacity(0.28).mask(alignment: .leading) { Capsule().frame(width: bar.size.width * start / 100) } }
                    if let level { gradient.mask(alignment: .leading) { Capsule().frame(width: max(10, bar.size.width * min(100, level) / 100)) }.widgetAccentable() }
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .ignore)
    }

    // MARK: Distance, pas, pouls

    /// Calées sur les bords des barres : à gauche, au centre, à droite.
    private var facts: some View {
        HStack(spacing: 0) {
            fact(board.meters.map { decimal($0 / (board.imperial ? 1_609.344 : 1_000)) }, board.imperial ? "mi" : "km", tr("Distance"), .leading)
            fact(board.steps.map(whole), "", tr("Pas"), .center)
            fact(board.heart.map { whole($0.value) }, "bpm", board.heart.map { tr("Pouls · \(hour($0.timestamp))") } ?? tr("Pouls"), .trailing)
        }
    }

    private func fact(_ value: String?, _ unit: String, _ name: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—").font(Self.figure)
                if value != nil, !unit.isEmpty { Text(unit).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.secondary) }
            }
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: side, vertical: .center))
        .accessibilityElement(children: .combine)
    }

    // MARK: Textes

    private func whole(_ value: Double) -> String { value.rounded().formatted(.number.locale(.app).precision(.fractionLength(0))) }
    private func decimal(_ value: Double) -> String { value.formatted(.number.locale(.app).precision(.fractionLength(1))) }
    private func hour(_ time: Date) -> String {
        Calendar.current.isDate(time, inSameDayAs: date) ? time.text(date: .omitted, time: .shortened) : tr("hier")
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
        .core: DayBoardView.tone(0x0A7AFF, 0x2F8CFF), .deep: DayBoardView.tone(0x35349D, 0x5A57D6),
        .asleep: DayBoardView.tone(0x9DBCE6, 0x7F9DC9)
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
