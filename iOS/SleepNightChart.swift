import SwiftUI
import iWorkoutShared

/// Phases du sommeil, de la plus légère à la plus profonde. La position dans le graphique et le
/// libellé portent l'information ; la couleur la renforce (écarts vérifiés, daltonisme compris).
enum SleepStage: Int, CaseIterable, Identifiable {
    case awake, rem, core, deep
    var id: Int { rawValue }

    /// Nil quand Santé ne précise pas la phase : ce temps n'est rangé dans aucune des quatre.
    init?(_ name: String) {
        switch name {
        case "éveillé": self = .awake
        case "paradoxal": self = .rem
        case "essentiel": self = .core
        case "profond": self = .deep
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .awake: "Éveillé"
        case .rem: "Paradoxal"
        case .core: "Lent"
        case .deep: "Profond"
        }
    }

    var color: Color {
        switch self {
        case .awake: IWTheme.dynamic(light: 0xE8683A, dark: 0xE8683A)
        case .rem: IWTheme.dynamic(light: 0x0F9FA8, dark: 0x1FA9A9)
        case .core: IWTheme.dynamic(light: 0x2F6FE8, dark: 0x4C8DFF)
        case .deep: IWTheme.dynamic(light: 0x5B34A8, dark: 0x8148D0)
        }
    }
}

extension SleepStage {
    /// Teintes éclaircies pour le fond de nuit.
    var nightColor: Color {
        switch self {
        case .awake: Color(red: 1.00, green: 0.60, blue: 0.40)
        case .rem: Color(red: 0.30, green: 0.83, blue: 0.84)
        case .core: Color(red: 0.40, green: 0.62, blue: 1.00)
        case .deep: Color(red: 0.66, green: 0.47, blue: 0.96)
        }
    }
}

/// Une phase continue : les mesures voisines d'un même stade n'en forment qu'une.
struct SleepPhase: Identifiable, Equatable {
    let id: Int
    let stage: SleepStage
    let start: Date
    var end: Date
    var seconds: TimeInterval { end.timeIntervalSince(start) }

    static func phases(_ segments: [SleepRecoveryMath.SleepSegment], from start: Date, to end: Date) -> [SleepPhase] {
        var result: [SleepPhase] = []
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            guard let stage = SleepStage(segment.stageName) else { continue }
            // Un recouvrement entre deux mesures n'est compté qu'une fois.
            let from = max(segment.start, start, result.last?.end ?? start), to = min(segment.end, end)
            guard to > from else { continue }
            if let last = result.last, last.stage == stage, from.timeIntervalSince(last.end) < 1 {
                result[result.count - 1].end = to
            } else {
                result.append(SleepPhase(id: result.count, stage: stage, start: from, end: to))
            }
        }
        return result
    }
}

private enum SleepFormat {
    static func hour(_ date: Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()) }
    static func span(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}

/// Nuit complète, sur un ciel nocturne : une seule ligne descend et remonte entre les phases,
/// puis le temps passé dans chacune.
struct HypnogramChart: View {
    private let phases: [SleepPhase]
    private let start: Date
    private let end: Date
    private let asleep: TimeInterval
    private let unstaged: TimeInterval
    @State private var selected: SleepPhase?
    @State private var focus: SleepStage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let laneHeight: CGFloat = 44
    private let line: CGFloat = 11
    private let gutter: CGFloat = 66

    init(segments: [SleepRecoveryMath.SleepSegment], episodeStart: Date, episodeEnd: Date) {
        phases = SleepPhase.phases(segments, from: episodeStart, to: episodeEnd)
        start = episodeStart
        end = max(episodeEnd, episodeStart.addingTimeInterval(60))
        // Sommeil réel, mais sans phase dans Santé : compté dans le total, jamais dessiné.
        unstaged = segments.filter { $0.stageName == "non spécifié" }
            .reduce(0) { $0 + max(0, min($1.end, episodeEnd).timeIntervalSince(max($1.start, episodeStart))) }
        asleep = phases.reduce(0) { $0 + ($1.stage == .awake ? 0 : $1.seconds) } + unstaged
    }

    private let stages = SleepStage.allCases
    private var hasStages: Bool { phases.contains { $0.stage != .awake } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 16) {
                headline
                if hasStages { plot.iw_draw() }
            }
            .padding(16)
            .background { sky }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            if hasStages { breakdown }
            if unstaged >= 60 {
                Text(hasStages ? "\(SleepFormat.span(unstaged)) de sommeil sans phase dans Santé : comptées dans le total, absentes du graphique."
                     : "Santé ne donne que la durée de cette nuit, pas ses phases.")
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    /// Fond de nuit, identique en clair et en sombre : les couleurs des phases y sont vérifiées.
    private var sky: some View {
        LinearGradient(colors: [Color(red: 0.13, green: 0.11, blue: 0.30), Color(red: 0.06, green: 0.07, blue: 0.19), Color(red: 0.03, green: 0.04, blue: 0.11)],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { context, size in
                    // Étoiles fixes, seulement dans le ciel de l'en-tête.
                    for index in 0..<26 {
                        let x = CGFloat((index * 73 + 19) % 100) / 100 * size.width, y = CGFloat((index * 37 + 11) % 100) / 100 * 74
                        let radius = index % 5 == 0 ? 1.1 : 0.6
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2 * radius, height: 2 * radius)), with: .color(.white.opacity(index % 3 == 0 ? 0.45 : 0.22)))
                    }
                }
            }
            .accessibilityHidden(true)
    }

    // MARK: - En-tête : la nuit, ou la phase touchée

    private var headline: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let selected { Circle().fill(selected.stage.nightColor).frame(width: 9, height: 9) }
                    Text(selected?.stage.label ?? "Temps de sommeil").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                Text(SleepFormat.span(selected?.seconds ?? asleep))
                    .font(.system(.largeTitle, design: IWTheme.numbers).weight(.bold)).monospacedDigit().foregroundStyle(.white)
            }
            Spacer()
            Text("\(SleepFormat.hour(selected?.start ?? start)) – \(SleepFormat.hour(selected?.end ?? end))")
                .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Hypnogramme

    private var plot: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(stages) { stage in
                        Text(stage.label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white.opacity(focus == nil || focus == stage ? 0.8 : 0.4))
                            .frame(width: gutter, height: laneHeight, alignment: .leading)
                    }
                }
                GeometryReader { proxy in
                    ZStack {
                        Canvas { context, size in draw(context, size) }
                        ChartTouchSurface { x in
                            let date = start.addingTimeInterval(end.timeIntervalSince(start) * Double(min(1, max(0, x / max(1, proxy.size.width)))))
                            let hit = phases.first { $0.start <= date && date < $0.end }
                            guard hit != selected else { return }
                            selected = hit
                            ChartSelectionFeedback.shared.changed()
                        }
                    }
                }
            }
            .frame(height: CGFloat(stages.count) * laneHeight)
            HStack(spacing: 0) {
                Color.clear.frame(width: gutter)
                GeometryReader { proxy in
                    ForEach(ticks, id: \.self) { tick in
                        Text(tick.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)))).font(.caption2).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                            .position(x: min(max(12, x(tick, proxy.size.width)), max(12, proxy.size.width - 12)), y: 7)
                    }
                }
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Phases du sommeil")
        .accessibilityValue(totals.map { "\($0.stage.label) \(SleepFormat.span($0.seconds))" }.joined(separator: ", "))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        func level(_ stage: SleepStage) -> CGFloat { (CGFloat(stages.firstIndex(of: stage) ?? 0) + 0.5) * laneHeight }
        for stage in stages {
            var guide = Path()
            guide.move(to: CGPoint(x: 0, y: level(stage)))
            guide.addLine(to: CGPoint(x: size.width, y: level(stage)))
            context.stroke(guide, with: .color(.white.opacity(0.09)), style: StrokeStyle(lineWidth: 1, dash: [1, 5]))
        }
        func dimmed(_ phase: SleepPhase) -> Bool { selected.map { $0 != phase } ?? (focus.map { $0 != phase.stage } ?? false) }
        func span(_ phase: SleepPhase) -> CGRect {
            let left = x(phase.start, size.width), width = max(4, x(phase.end, size.width) - left)
            return CGRect(x: min(left, size.width - width), y: level(phase.stage) - line / 2, width: width, height: line)
        }
        // Lueur sous la ligne : plus la phase est profonde, plus la colonne est courte.
        for phase in phases {
            let rect = span(phase), color = phase.stage.nightColor
            context.fill(Path(CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: size.height - rect.midY)),
                         with: .linearGradient(Gradient(colors: [color.opacity(dimmed(phase) ? 0.06 : 0.30), color.opacity(0)]),
                                               startPoint: CGPoint(x: 0, y: rect.midY), endPoint: CGPoint(x: 0, y: size.height)))
        }
        for (previous, next) in zip(phases, phases.dropFirst()) where next.start.timeIntervalSince(previous.end) < 90 {
            let from = level(previous.stage), to = level(next.stage), position = min(max(1.5, x(next.start, size.width)), size.width - 1.5)
            var link = Path()
            link.move(to: CGPoint(x: position, y: from))
            link.addLine(to: CGPoint(x: position, y: to))
            let opacity = selected == nil && focus == nil ? 0.85 : 0.22
            context.stroke(link, with: .linearGradient(Gradient(colors: [previous.stage.nightColor.opacity(opacity), next.stage.nightColor.opacity(opacity)]),
                                                       startPoint: CGPoint(x: position, y: from), endPoint: CGPoint(x: position, y: to)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        for phase in phases {
            let rect = span(phase)
            context.fill(Path(roundedRect: rect, cornerRadius: min(line, rect.width) / 2), with: .color(phase.stage.nightColor.opacity(dimmed(phase) ? 0.3 : 1)))
        }
    }

    private func x(_ date: Date, _ width: CGFloat) -> CGFloat {
        width * CGFloat(min(1, max(0, date.timeIntervalSince(start) / end.timeIntervalSince(start))))
    }

    private var ticks: [Date] {
        let calendar = Calendar.current
        let step = end.timeIntervalSince(start) / 3_600 > 6 ? 2 : 1
        var date = calendar.dateInterval(of: .hour, for: start)?.end ?? start
        while step == 2, calendar.component(.hour, from: date) % 2 != 0 { date = date.addingTimeInterval(3_600) }
        return Array(stride(from: date, to: end, by: Double(step) * 3_600).prefix(9))
    }

    // MARK: - Répartition

    private var totals: [(stage: SleepStage, seconds: TimeInterval, count: Int)] {
        stages.compactMap { stage in
            let own = phases.filter { $0.stage == stage }
            return own.isEmpty ? nil : (stage, own.reduce(0) { $0 + $1.seconds }, own.count)
        }
    }

    private var breakdown: some View {
        let all = max(1, totals.reduce(0) { $0 + $1.seconds })
        return VStack(spacing: 12) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(totals, id: \.stage) { item in
                        Rectangle().fill(item.stage.color.opacity(focus == nil || focus == item.stage ? 1 : 0.3))
                            .frame(width: max(3, (proxy.size.width - 2 * CGFloat(totals.count - 1)) * item.seconds / all))
                    }
                }
            }
            .frame(height: 12).clipShape(Capsule()).accessibilityHidden(true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(totals, id: \.stage) { tile($0.stage, $0.seconds, $0.count) }
            }
        }
    }

    private func tile(_ stage: SleepStage, _ seconds: TimeInterval, _ count: Int) -> some View {
        Button {
            selected = nil
            focus = focus == stage ? nil : stage
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(stage.color).frame(width: 9, height: 9)
                    Text(stage.label).font(.footnote).foregroundStyle(IWTheme.textSecondary)
                    Spacer(minLength: 0)
                    // La part se compte sur le sommeil : un éveil n'en fait pas partie.
                    Text(stage == .awake ? "\(count)×" : asleep > 0 ? "\(Int((seconds / asleep * 100).rounded())) %" : "")
                        .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                }
                Text(SleepFormat.span(seconds)).font(.system(.headline, design: IWTheme.numbers)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay { if focus == stage { RoundedRectangle(cornerRadius: 12).strokeBorder(stage.color, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(focus == stage ? [.isButton, .isSelected] : .isButton)
    }
}
