import SwiftUI
import iWorkoutShared

/// Phases du sommeil, de la plus légère à la plus profonde. La position dans le graphique et le
/// libellé portent l'information ; la couleur la renforce (écarts vérifiés, daltonisme compris).
enum SleepStage: Int, CaseIterable, Identifiable {
    /// `asleep` : sommeil réel, dont Santé ne précise pas la phase. Il n'est rangé dans aucune des trois.
    case awake, rem, core, deep, asleep
    var id: Int { rawValue }

    /// Étages du graphique. Le sommeil sans phase partage celui du milieu, dans sa propre couleur.
    static let lanes: [SleepStage] = [.awake, .rem, .core, .deep]
    var lane: SleepStage { self == .asleep ? .core : self }

    init?(_ name: String) {
        switch name {
        case "éveillé": self = .awake
        case "paradoxal": self = .rem
        case "essentiel": self = .core
        case "profond": self = .deep
        case "non spécifié": self = .asleep
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .awake: tr("Éveillé")
        case .rem: tr("Paradoxal")
        case .core: tr("Lent")
        case .deep: tr("Profond")
        case .asleep: tr("Sans phase")
        }
    }

    var color: Color {
        switch self {
        case .awake: IWTheme.dynamic(light: 0xF2925F, dark: 0xF39A6C)
        case .rem: IWTheme.dynamic(light: 0x57C1C4, dark: 0x5CC4C6)
        case .core: IWTheme.dynamic(light: 0x5C8EF2, dark: 0x6699FA)
        case .deep: IWTheme.dynamic(light: 0x5A4BBE, dark: 0x8C78E6)
        case .asleep: IWTheme.dynamic(light: 0x9FB3D9, dark: 0x8093BA)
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
        for segment in SleepRecoveryMath.bridged(segments) {
            guard let stage = SleepStage(segment.stageName) else { continue }
            // Un recouvrement entre deux mesures n'est compté qu'une fois.
            let from = max(segment.start, start, result.last?.end ?? start), to = min(segment.end, end)
            // Quelques secondes de désaccord entre deux mesures ne font pas une phase.
            guard to > from, stage != .asleep || to.timeIntervalSince(from) >= 60 else { continue }
            if let last = result.last, last.stage == stage, from.timeIntervalSince(last.end) < 1 {
                result[result.count - 1].end = to
            } else {
                result.append(SleepPhase(id: result.count, stage: stage, start: from, end: to))
            }
        }
        return result
    }
}

enum SleepFormat {
    static func hour(_ date: Date) -> String { date.clockText }
    static func span(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : tr("\(minutes / 60) h \(String(format: "%02d", minutes % 60))")
    }
}

/// Nuit complète, sur le modèle de Santé : des blocs pleins, un étage par phase, reliés par une enveloppe
/// pâle continue ; puis le temps passé dans chacune.
struct HypnogramChart: View {
    private let phases: [SleepPhase]
    private let start: Date
    private let end: Date
    private let asleep: TimeInterval
    @State private var selected: SleepPhase?
    @State private var focus: SleepStage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let laneHeight: CGFloat = 30
    private let block: CGFloat = 16
    /// Débord de l'enveloppe autour des blocs ; une liaison en fait deux fois la largeur.
    private let margin: CGFloat = 1.25

    init(segments: [SleepRecoveryMath.SleepSegment], episodeStart: Date, episodeEnd: Date) {
        phases = SleepPhase.phases(segments, from: episodeStart, to: episodeEnd)
        start = episodeStart
        end = max(episodeEnd, episodeStart.addingTimeInterval(60))
        asleep = phases.reduce(0) { $0 + ($1.stage == .awake ? 0 : $1.seconds) }
    }

    private let lanes = SleepStage.lanes
    private var hasStages: Bool { phases.contains { $0.stage != .awake && $0.stage != .asleep } }
    private var hasUnstaged: Bool { phases.contains { $0.stage == .asleep } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 16) {
                headline
                if hasStages || phases.count > 1 { plot.iw_draw() }
            }
            if hasStages { breakdown }
            if hasUnstaged {
                Text(hasStages ? tr("Sans phase : Santé a mesuré ce sommeil sans dire s’il était lent, profond ou paradoxal.")
                     : tr("Santé ne donne que la durée de cette nuit, pas ses phases."))
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    // MARK: - En-tête : la nuit, ou la phase touchée

    private var headline: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let selected { Circle().fill(selected.stage.color).frame(width: 9, height: 9) }
                    HStack(spacing: 0) {
                        Text(selected?.stage.label ?? tr("Temps de sommeil")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                        GuideDot(title: selected == nil ? tr("Temps de sommeil") : tr("Phases"))
                    }
                }
                Text(SleepFormat.span(selected?.seconds ?? asleep))
                    .font(.system(.largeTitle, design: IWTheme.numbers).weight(.bold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            Spacer()
            if let selected {
                Text("\(SleepFormat.hour(selected.start)) – \(SleepFormat.hour(selected.end))")
                    .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Hypnogramme

    private var plot: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                ZStack {
                    Canvas { context, size in draw(context, size) }
                    ChartTouchSurface(release: { selected = nil }) { x in
                        let date = start.addingTimeInterval(end.timeIntervalSince(start) * Double(min(1, max(0, x / max(1, proxy.size.width)))))
                        let hit = phases.first { $0.start <= date && date < $0.end }
                        guard hit != selected else { return }
                        selected = hit
                        ChartSelectionFeedback.shared.changed()
                    }
                }
            }
            .frame(height: CGFloat(lanes.count) * laneHeight)
            HStack {
                Text(SleepFormat.hour(start))
                Spacer()
                Text(SleepFormat.hour(end))
            }
            .font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Phases du sommeil"))
        .accessibilityValue(totals.map { "\($0.stage.label) \(SleepFormat.span($0.seconds))" }.joined(separator: ", "))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        // Une couleur par étage, qui glisse de l'une à l'autre le long des liaisons.
        let colors = Gradient(stops: lanes.flatMap { stage in
            [-block / 2, block / 2].map { Gradient.Stop(color: stage.color, location: (level(stage) + $0) / max(1, size.height)) }
        })
        context.drawLayer { layer in
            layer.opacity = selected == nil && focus == nil ? 0.38 : 0.2
            // Morceaux opaques peints un à un, puis éclaircis ensemble : leurs recouvrements restent invisibles.
            layer.drawLayer { inner in
                for piece in envelope(size.width) { inner.fill(piece, with: .linearGradient(colors, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))) }
            }
        }
        for phase in phases {
            let bounds = frame(phase, size.width), dimmed = selected.map { $0 != phase } ?? (focus.map { $0 != phase.stage } ?? false)
            context.fill(Path(roundedRect: bounds, cornerRadius: min(3.5, bounds.width / 2)), with: .color(phase.stage.color.opacity(dimmed ? 0.25 : 1)))
        }
    }

    private func level(_ stage: SleepStage) -> CGFloat { (CGFloat(lanes.firstIndex(of: stage.lane) ?? 0) + 0.5) * laneHeight }

    private func frame(_ phase: SleepPhase, _ width: CGFloat) -> CGRect {
        let left = margin + x(phase.start, width - 2 * margin), right = margin + x(phase.end, width - 2 * margin)
        return CGRect(x: left, y: level(phase.stage) - block / 2, width: max(1, right - left), height: block)
    }

    /// Une seule forme : les blocs élargis de `margin`, les liaisons entre voisins, et un petit quart de cercle
    /// creux là où une liaison rejoint un bloc.
    private func envelope(_ width: CGFloat) -> [Path] {
        let frames = phases.map { frame($0, width) }
        /// 1 : la voisine est plus bas, -1 : plus haut, 0 : même étage ou mesures interrompues.
        func side(_ index: Int, _ next: Int) -> CGFloat {
            guard phases.indices.contains(next), linked(min(index, next)), phases[index].stage.lane != phases[next].stage.lane else { return 0 }
            return frames[next].minY > frames[index].minY ? 1 : -1
        }
        var pieces: [Path] = []
        for (index, bounds) in frames.enumerated() {
            let outer = bounds.insetBy(dx: -margin, dy: -margin), before = side(index, index - 1), after = side(index, index + 1)
            let round = min(4.5, outer.width / 2)
            pieces.append(Path(roundedRect: outer, cornerRadii: RectangleCornerRadii(
                topLeading: before < 0 ? 0 : round, bottomLeading: before > 0 ? 0 : round,
                bottomTrailing: after > 0 ? 0 : round, topTrailing: after < 0 ? 0 : round), style: .circular))
            // Bords intérieurs des deux liaisons : l'espace libre entre eux, ou jusqu'au coin arrondi d'en face.
            let left = before == 0 ? outer.minX : max(outer.minX, frames[index - 1].maxX + margin)
            let right = after == 0 ? outer.maxX : min(outer.maxX, frames[index + 1].minX - margin)
            func fillet(_ edge: CGFloat, _ side: CGFloat, inward: CGFloat, room: CGFloat) {
                let radius = min(5, room), y = side > 0 ? outer.maxY : outer.minY
                guard side != 0, radius > 0.3 else { return }
                var path = Path()
                path.move(to: CGPoint(x: edge - inward * 0.3, y: y - side))
                path.addLine(to: CGPoint(x: edge + inward * radius, y: y - side))
                path.addLine(to: CGPoint(x: edge + inward * radius, y: y))
                path.addQuadCurve(to: CGPoint(x: edge, y: y + side * radius), control: CGPoint(x: edge, y: y))
                path.addLine(to: CGPoint(x: edge - inward * 0.3, y: y + side * radius))
                path.closeSubpath()
                pieces.append(path)
            }
            let both = before != 0 && before == after
            fillet(left, before, inward: 1, room: both ? (right - left) / 2 : outer.maxX - left - round)
            fillet(right, after, inward: -1, room: both ? (right - left) / 2 : right - outer.minX - round)
            guard index + 1 < frames.count, linked(index) else { continue }
            let next = frames[index + 1], from = min(next.minX - margin, outer.maxX - 2 * margin), to = max(outer.maxX, next.minX + margin)
            let top = min(bounds.midY, next.midY), bottom = max(bounds.midY, next.midY)
            // Même étage : l'enveloppe continue sous la courte coupure.
            pieces.append(Path(after == 0 ? CGRect(x: from, y: outer.minY, width: to - from, height: outer.height) : CGRect(x: from, y: top, width: to - from, height: bottom - top)))
        }
        return pieces
    }

    /// Une coupure de plus de 90 s dans les mesures n'est pas reliée.
    private func linked(_ index: Int) -> Bool { phases[index + 1].start.timeIntervalSince(phases[index].end) < 90 }

    private func x(_ date: Date, _ width: CGFloat) -> CGFloat {
        width * CGFloat(min(1, max(0, date.timeIntervalSince(start) / end.timeIntervalSince(start))))
    }

    // MARK: - Répartition

    private var totals: [(stage: SleepStage, seconds: TimeInterval, count: Int)] {
        SleepStage.allCases.compactMap { stage in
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
                    Text(stage == .awake ? "\(count)×" : asleep > 0 ? tr("\(Int((seconds / asleep * 100).rounded())) %") : "")
                        .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                }
                Text(SleepFormat.span(seconds)).font(.system(.headline, design: IWTheme.numbers)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.tile, in: RoundedRectangle(cornerRadius: 12))
            .overlay { if focus == stage { RoundedRectangle(cornerRadius: 12).strokeBorder(stage.color, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(focus == stage ? [.isButton, .isSelected] : .isButton)
    }
}
