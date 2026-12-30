import SwiftUI
import Charts
import iWorkoutShared


private extension SleepRecoveryMath.Episode {
    /// « Cette nuit », ou les deux dates qu'elle relie.
    var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(end) { return tr("Cette nuit") }
        let last = end.formatted(.dateTime.locale(.app).day().month(.wide))
        return calendar.isDate(start, inSameDayAs: end) ? tr("Nuit du \(last)") : tr("Nuit du \(start.formatted(.dateTime.locale(.app).day())) au \(last)")
    }
}

private func number(_ value: Double, _ unit: String, _ decimals: Int = 0) -> String { Formatters.number_string(value, decimals: decimals) + "\u{00A0}" + unit }

/// Une mesure et son nom, dans une petite case.
private struct SleepTile: View {
    let title: String
    let value: String

    var body: some View { GuidedArea(title: title, value: value) { content } }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Text(title).font(.caption)
                if MetricGuide.named(title) != nil { Image(systemName: "info.circle").font(.system(size: 9)).accessibilityHidden(true) }
            }
            .foregroundStyle(IWTheme.textSecondary)
            Text(value).font(.system(.subheadline, design: IWTheme.numbers).weight(.semibold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 6).padding(.vertical, 8)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
        .accessibilityElement(children: .combine)
    }
}

private struct SleepScoreLine: View {
    let score: SleepNight

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(score.score)").font(.system(.title, design: IWTheme.numbers, weight: .semibold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            Text(tr(grouped: "sur 100 · \(score.word)")).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textSecondary)
            Spacer(minLength: 0)
            Text(tr("Score estimé")).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Carte de l'accueil

struct SleepCard: View {
    @State private var center = SleepCenter.shared
    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        AthleteCard(title: tr("Sommeil"), systemImage: "bed.double.fill", tint: IWTheme.accent, identifier: "sleep-card") {
            SleepView()
        } content: {
            if let report = center.latest {
                SleepBar(report: report).id(report.night.end)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Self.facts(report), id: \.0) { SleepTile(title: $0.0, value: $0.1) }
                }
                NavigationLink { SleepView() } label: {
                    Label(tr("Tout le détail de la nuit"), systemImage: "list.bullet.rectangle").font(IWTheme.labelMedium()).foregroundStyle(IWTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                }
                .accessibilityIdentifier("sleep-open")
            } else if center.isLoaded {
                UnavailableNote(message: tr("Aucune nuit mesurée ces dernières semaines."), systemImage: "moon.zzz",
                                unlock: tr("porter la montre la nuit et autoriser iWorkout à lire le sommeil dans Santé."))
            } else { RowsSkeleton(rows: 3, label: tr("Lecture de la nuit")) }
        }
        .task { await center.refresh() }
    }

    /// L'essentiel seulement : le reste est dans le détail.
    private static func facts(_ report: SleepReport) -> [(String, String)] {
        let heart = SleepRange(report.detail.heartRateSamples)
        return [(tr("Couché"), SleepFormat.hour(report.figures.bedtime)), (tr("Réveil"), SleepFormat.hour(report.figures.wokeUp)),
                (tr("Temps de sommeil"), SleepFormat.span(report.figures.asleep)),
                (tr("FC min"), heart.map { number($0.low.value, "bpm") } ?? "—"), (tr("FC moyenne"), heart.map { number($0.mean, "bpm") } ?? "—"),
                (tr("Score"), report.score.map { "\($0.score)/100" } ?? "—")]
    }
}

/// La nuit sur une seule barre, du coucher au réveil : chaque phase à sa place, reconnue à sa couleur.
/// Le doigt posé sur la barre donne la phase et ses heures.
private struct SleepBar: View {
    private let title: String
    private let start: Date
    private let end: Date
    private let phases: [SleepPhase]
    private let unstaged: [DateInterval]
    @State private var selected: SleepPhase?

    init(report: SleepReport) {
        title = report.night.title
        let start = report.figures.bedtime, end = max(report.figures.wokeUp, report.figures.bedtime.addingTimeInterval(60))
        self.start = start
        self.end = end
        phases = SleepPhase.phases(report.detail.segments, from: start, to: end)
        unstaged = report.detail.segments.filter { $0.stageName == "non spécifié" }.map { DateInterval(start: $0.start, end: $0.end) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let selected {
                    Circle().fill(selected.stage.color).frame(width: 9, height: 9)
                    Text("\(selected.stage.label) · \(SleepFormat.hour(selected.start)) – \(SleepFormat.hour(selected.end))").monospacedDigit()
                } else { Text(title) }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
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
            .frame(height: 30)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Phases du sommeil"))
            .accessibilityValue(legend.map { stage in "\(stage.label) \(SleepFormat.span(phases.filter { $0.stage == stage }.reduce(0) { $0 + $1.seconds }))" }.joined(separator: ", "))
            .accessibilityIdentifier("sleep-bar")
            // Toujours sur une ligne, de bord à bord : un texte agrandi rétrécit au lieu de passer dessous.
            HStack(spacing: 4) {
                ForEach(legend) { stage in
                    HStack(spacing: 5) {
                        Circle().fill(stage.color).frame(width: 8, height: 8)
                        Text(stage.label).font(.caption).foregroundStyle(IWTheme.textSecondary).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    if stage != legend.last { Spacer(minLength: 0) }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var legend: [SleepStage] { SleepStage.allCases.filter { stage in phases.contains { $0.stage == stage } } }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        func rect(_ from: Date, _ to: Date, least: CGFloat = 0) -> CGRect {
            let scale = size.width / end.timeIntervalSince(start), left = from.timeIntervalSince(start) * scale
            return CGRect(x: left, y: 0, width: max(least, to.timeIntervalSince(from) * scale), height: size.height)
        }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(IWTheme.separator))
        for span in unstaged { context.fill(Path(rect(span.start, span.end)), with: .color(IWTheme.accent.opacity(0.45))) }
        // Les éveils passent en dernier : très courts, ils seraient recouverts.
        for phase in phases.filter({ $0.stage != .awake }) + phases.filter({ $0.stage == .awake }) {
            context.fill(Path(rect(phase.start, phase.end, least: 2)), with: .color(phase.stage.color.opacity(selected == nil || selected == phase ? 1 : 0.35)))
        }
    }
}

// MARK: - Détail

struct SleepView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var center = SleepCenter.shared
    /// Fin de la nuit choisie ; nil pour la plus récente.
    @State private var chosen: Date?

    private var index: Int? { center.nights.lastIndex { $0.end == chosen } ?? center.nights.indices.last }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                if let index {
                    let night = center.nights[index]
                    picker(index)
                    if let report = center.reports[night.end] {
                        content(report).id(night.end)
                    } else { RowsSkeleton(rows: 10, label: tr("Lecture de la nuit")) }
                    SleepTrends(nights: center.nights, hearts: center.hearts, wellness: wellness)
                    ProvenanceLine(text: tr("Source : \(night.sourceName), dans Santé. Ce sont des tendances, jamais un diagnostic. Le score de sommeil d’Apple n’est pas accessible aux autres apps."))
                } else if center.isLoaded {
                    UnavailableNote(message: tr("Aucune nuit mesurée ces dernières semaines."), systemImage: "moon.zzz",
                                    unlock: tr("porter la montre la nuit et autoriser iWorkout à lire le sommeil dans Santé."))
                } else { RowsSkeleton(rows: 10, label: tr("Lecture des nuits")) }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(tr("Sommeil")).navigationBarTitleDisplayMode(.inline)
        .folds_tab_bar()
        .refreshable { await center.refresh(force: true) }
        .task { await center.refresh(); await model.refresh_wellness() }
        .task(id: index.map { center.nights[$0] }) {
            if let index { await center.open(center.nights[index]) }
            await center.compare_hearts()
        }
    }

    private var wellness: [WellnessDay] { model.digests.athlete?.wellness ?? [] }

    private func picker(_ index: Int) -> some View {
        HStack {
            step("chevron.left", tr("Nuit précédente"), to: index - 1)
            Spacer(minLength: 4)
            Text(center.nights[index].title).font(.headline).foregroundStyle(IWTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityIdentifier("sleep-night-title")
            Spacer(minLength: 4)
            step("chevron.right", tr("Nuit suivante"), to: index + 1)
        }
    }

    private func step(_ symbol: String, _ name: String, to target: Int) -> some View {
        Button { chosen = target == center.nights.indices.last ? nil : center.nights[target].end } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: IWTheme.touchTarget, height: IWTheme.touchTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(IWTheme.accent)
        .disabled(!center.nights.indices.contains(target)).opacity(center.nights.indices.contains(target) ? 1 : 0.25)
        .accessibilityLabel(name)
    }

    // MARK: Sections d'une nuit

    @ViewBuilder private func content(_ report: SleepReport) -> some View {
        if let score = report.score { scoring(score) }
        HypnogramChart(segments: report.detail.segments, episodeStart: report.night.start, episodeEnd: report.night.end)
            .padding(16).iw_card()
        schedule(report)
        phases(report.figures)
        continuity(report.figures)
        heart(report)
        let past = habits(before: report.night)
        SleepMeasureCard(title: tr("Respiration"), symbol: "lungs.fill", tint: IWTheme.metricCadence, unit: "/min", decimals: 1, samples: report.detail.respiratoryRateSamples,
                         usual: median(past, \.respiratoryRate), unlock: tr("porter la montre la nuit, avec le suivi du sommeil activé."))
        breathing(report)
        SleepMeasureCard(title: tr("Variabilité cardiaque"), symbol: "waveform.path.ecg", tint: IWTheme.metricPower, unit: "ms", decimals: 0, samples: report.detail.hrvSdnnSamples,
                         guide: .variability, usual: median(past, \.hrv), night: report.night.end, unlock: tr("porter la montre la nuit."))
        SleepMeasureCard(title: tr("Oxygène dans le sang"), symbol: "drop.fill", tint: IWTheme.metricRain, unit: "%", decimals: 0, samples: report.detail.oxygenSamples,
                         usual: nil, unlock: tr("une montre compatible, avec « Mesures d’oxygène dans le sang » activé pendant le sommeil."))
        SleepMeasureCard(title: tr("Température du poignet"), symbol: "thermometer.medium", tint: IWTheme.metricPace, unit: "°C", decimals: 1, samples: report.detail.wristTemperatureCelsiusSamples,
                         usual: median(past, \.wristTemperature), showsGap: true, unlock: tr("une Apple Watch Series 8 ou plus récente, portée environ cinq nuits."))
        balance(report)
    }

    /// Nuits mesurées des 60 jours d'avant.
    private func habits(before night: SleepRecoveryMath.Episode) -> [WellnessDay] {
        let day = Calendar.current.startOfDay(for: night.end)
        return wellness.filter { $0.sleepSeconds != nil && $0.day < day && day.timeIntervalSince($0.day) < 60 * 86_400 }
    }

    private func median(_ days: [WellnessDay], _ value: (WellnessDay) -> Double?) -> SleepUsual? {
        let known = days.compactMap(value)
        return known.count >= 5 ? RunningMath.median(known).map { SleepUsual(value: $0, nights: known.count) } : nil
    }

    private func scoring(_ score: SleepNight) -> some View {
        SectionCard(title: tr("Score de la nuit"), systemImage: "gauge.with.dots.needle.67percent") {
            SleepScoreLine(score: score)
            ForEach(score.criteria ?? []) { part in
                HStack(spacing: 10) {
                    Text(part.label).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).frame(width: 140, alignment: .leading)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(IWTheme.separator)
                            Capsule().fill(IWTheme.accent).frame(width: max(5, proxy.size.width * part.value))
                        }
                    }
                    .frame(height: 5)
                    Text("\(Int((part.weight * part.value).rounded()))/\(Int(part.weight))").font(IWTheme.labelMedium()).monospacedDigit()
                        .foregroundStyle(IWTheme.textPrimary).fixedSize().frame(minWidth: 48, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            PlainHint(tr("Estimation d’iWorkout, sans valeur médicale. Un critère non mesuré est écarté, et une nuit trop courte plafonne le score."))
        }
    }

    private func schedule(_ report: SleepReport) -> some View {
        let figures = report.figures
        func gap(_ date: Date, _ usual: TimeInterval?) -> String? {
            usual.map { usual in
                let late = SleepFigures.clock(date, wakingDay: report.night.end) - usual, minutes = Int((abs(late) / 60).rounded())
                let base = SleepFormat.hour(Calendar.current.startOfDay(for: report.night.end).addingTimeInterval(usual))
                return minutes < 5 ? tr("\(base) · à l’heure") : tr("\(base) · \(SleepFormat.span(abs(late))) plus \(late > 0 ? tr("tard") : tr("tôt"))")
            }
        }
        return SectionCard(title: tr("Horaires"), systemImage: "clock") {
            VStack(spacing: 6) {
                DetailRow(title: tr("Coucher"), value: SleepFormat.hour(figures.bedtime))
                if let usual = gap(figures.bedtime, report.usualBedtime) { DetailRow(title: tr("Coucher habituel"), value: usual) }
                DetailRow(title: tr("Endormissement"), value: SleepFormat.hour(figures.fellAsleep))
                if let latency = figures.latency { DetailRow(title: tr("Temps pour s’endormir"), value: SleepFormat.span(latency)) }
                DetailRow(title: tr("Milieu de la nuit"), value: SleepFormat.hour(figures.middle))
                DetailRow(title: tr("Réveil"), value: SleepFormat.hour(figures.wokeUp))
                DetailRow(title: tr("Lever"), value: SleepFormat.hour(figures.rise))
                if let usual = gap(figures.rise, report.usualRise) { DetailRow(title: tr("Lever habituel"), value: usual) }
                Divider()
                DetailRow(title: tr("Temps de sommeil"), value: SleepFormat.span(figures.asleep))
                DetailRow(title: tr("Temps au lit"), value: SleepFormat.span(figures.inBed))
                DetailRow(title: tr("Efficacité"), value: number(figures.efficiency * 100, "%"))
                ForEach(report.naps, id: \.start) { nap in
                    DetailRow(title: tr("Autre sommeil, \(SleepFormat.hour(nap.start)) – \(SleepFormat.hour(nap.end))"), value: SleepFormat.span(nap.totalSleepSeconds))
                }
            }
            if !figures.hasBedRecord { PlainHint(tr("Santé n’a pas de temps « au lit » pour cette nuit : le coucher et le lever sont le début et la fin de la mesure.")) }
        }
        .accessibilityIdentifier("sleep-schedule")
    }

    private func phases(_ figures: SleepFigures) -> some View {
        SectionCard(title: tr("Phases"), systemImage: "chart.bar.fill") {
            if figures.stages.contains(where: { $0.stage != .awake }) {
                ForEach(figures.stages) { item in
                    let look = SleepStage(rawValue: item.stage.rawValue) ?? .core
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Circle().fill(look.color).frame(width: 9, height: 9).accessibilityHidden(true)
                            Text(look.label).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(SleepFormat.span(item.seconds) + (item.share.map { " · \(Int(($0 * 100).rounded())) %" } ?? "")).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        .foregroundStyle(IWTheme.textPrimary)
                        Text(tr(grouped: "\(item.count) période\(item.count > 1 ? "s" : "") · la plus longue \(SleepFormat.span(item.longest))") + (item.heart.map { tr(" · FC \(number($0, "bpm"))") } ?? ""))
                            .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Divider()
                VStack(spacing: 6) {
                    if let delay = figures.firstDeep { DetailRow(title: tr("Premier sommeil profond"), value: tr("après \(SleepFormat.span(delay))")) }
                    if let delay = figures.firstREM { DetailRow(title: tr("Premier sommeil paradoxal"), value: tr("après \(SleepFormat.span(delay))")) }
                    if let cycles = figures.cycles { DetailRow(title: tr("Cycles, estimation"), value: "\(cycles)") }
                }
            } else {
                UnavailableNote(message: tr("Santé ne donne que la durée de cette nuit, pas ses phases."), systemImage: "moon.zzz", unlock: tr("porter l’Apple Watch la nuit, avec le suivi du sommeil activé."))
            }
        }
    }

    private func continuity(_ figures: SleepFigures) -> some View {
        SectionCard(title: tr("Réveils"), systemImage: "eye") {
            VStack(spacing: 6) {
                DetailRow(title: tr("Réveils pendant la nuit"), value: "\(figures.wakes.count)")
                if !figures.wakes.isEmpty {
                    DetailRow(title: tr("De plus de 5 minutes"), value: "\(figures.wakes.filter { $0.duration > 300 }.count)")
                    DetailRow(title: tr("Temps éveillé après l’endormissement"), value: SleepFormat.span(figures.awakeAfterSleep))
                    DetailRow(title: tr("Réveil le plus long"), value: SleepFormat.span(figures.wakes.map(\.duration).max() ?? 0))
                }
                DetailRow(title: tr("Plus longue période sans réveil"), value: SleepFormat.span(figures.longestStretch))
            }
            if !figures.wakes.isEmpty {
                DisclosureGroup(tr("Heure de chaque réveil")) {
                    VStack(spacing: 6) {
                        ForEach(figures.wakes, id: \.start) { DetailRow(title: "\(SleepFormat.hour($0.start)) – \(SleepFormat.hour($0.end))", value: SleepFormat.span($0.duration)) }
                    }
                    .padding(.top, 8)
                }
                .font(IWTheme.labelMedium()).tint(IWTheme.accent)
            }
        }
    }

    private func heart(_ report: SleepReport) -> some View {
        let others = center.nights.filter { $0.end < report.night.start }.compactMap { center.hearts[$0.end] }
        let resting = wellness.first { Calendar.current.isDate($0.day, inSameDayAs: report.night.end) }?.restingHeart
        let samples = report.detail.heartRateSamples, middle = report.figures.middle
        let halves = [samples.filter { $0.timestamp < middle }, samples.filter { $0.timestamp >= middle }].map { SleepRange($0)?.mean }
        return SleepMeasureCard(title: tr("Fréquence cardiaque"), symbol: "heart.fill", tint: IWTheme.metricHeartRate, unit: "bpm", decimals: 0, samples: samples, guide: .sleepHeart, usual: nil,
                                rows: [(tr("Première moitié de la nuit"), halves[0].map { number($0, "bpm") }), (tr("Seconde moitié de la nuit"), halves[1].map { number($0, "bpm") }),
                                       (tr("FC au repos du jour"), resting.map { number($0, "bpm") }),
                                       (tr("FC min habituelle"), others.count >= 5 ? RunningMath.median(others.map(\.low)).map { tr("\(number($0, "bpm")) · \(others.count) nuits") } : nil),
                                       (tr("FC moyenne habituelle"), others.count >= 5 ? RunningMath.median(others.map(\.mean)).map { tr("\(number($0, "bpm")) · \(others.count) nuits") } : nil)],
                                unlock: tr("porter la montre la nuit."))
    }

    private func breathing(_ report: SleepReport) -> some View {
        SectionCard(title: tr("Troubles respiratoires"), systemImage: "wind", tint: IWTheme.metricCadence) {
            if let breathing = report.breathing {
                VStack(spacing: 6) {
                    if let value = breathing.disturbances { DetailRow(title: tr("Perturbations"), value: Formatters.number_string(value, decimals: 1)) }
                    if let elevated = breathing.isElevated { DetailRow(title: tr("Niveau selon Apple"), value: elevated ? tr("élevé") : tr("non élevé")) }
                    if breathing.alerts > 0 { DetailRow(title: tr("Signalements d’apnée possible, 30 jours"), value: "\(breathing.alerts)") }
                }
                PlainHint(tr("Mesure d’Apple. En cas de niveau souvent élevé ou de signalement, parles-en à un médecin."))
            } else {
                UnavailableNote(message: tr("Non mesurés pendant cette nuit."), systemImage: "wind",
                                unlock: tr("une Apple Watch Series 9 ou plus récente, et l’accès « Troubles respiratoires » d’iWorkout dans Santé."))
            }
        }
    }

    @ViewBuilder private func balance(_ report: SleepReport) -> some View {
        SectionCard(title: tr("Besoin et dette"), systemImage: "scalemass", guide: .sleep) {
            if let balance = SleepBalance(wellness.filter { $0.day <= report.night.end }, now: report.night.end) {
                let gap = report.figures.asleep - balance.need
                VStack(spacing: 6) {
                    DetailRow(title: tr("Besoin estimé"), value: SleepFormat.span(balance.need))
                    DetailRow(title: tr("Cette nuit-là"), value: "\(gap >= 0 ? "+" : "−")\(SleepFormat.span(abs(gap)))")
                    DetailRow(title: tr("Dette sur 14 nuits"), value: SleepFormat.span(balance.debt))
                    DetailRow(title: tr("Durée habituelle"), value: SleepFormat.span(balance.median))
                }
            } else { UnavailableNote(message: tr("Pas encore assez de nuits."), systemImage: "moon.zzz", unlock: tr("au moins 7 nuits mesurées, dont 5 sur deux semaines.")) }
        }
    }
}

/// Valeur habituelle et nombre de nuits qui la fondent.
struct SleepUsual {
    let value: Double
    let nights: Int
}

/// Une mesure nocturne : minimum, moyenne, maximum, heures des extrêmes et courbe.
private struct SleepMeasureCard: View {
    let title: String
    let symbol: String
    let tint: Color
    let unit: String
    let decimals: Int
    let samples: [MetricSample]
    var guide: MetricGuide? = nil
    let usual: SleepUsual?
    /// Écart à l'habitude, pour une mesure unique par nuit.
    var showsGap = false
    var rows: [(String, String?)] = []
    /// Date de la nuit, pour situer la VFC dans la plage habituelle.
    var night: Date? = nil
    let unlock: String

    private func text(_ value: Double) -> String { number(value, unit, decimals) }

    var body: some View {
        SectionCard(title: title, systemImage: symbol, tint: tint, guide: guide) {
            if let range = SleepRange(samples) {
                if range.count > 1 {
                    StatChipsRow(stats: [(tr("Min"), text(range.low.value)), (tr("Moyenne"), text(range.mean)), (tr("Max"), text(range.high.value))])
                } else { Text(text(range.mean)).font(IWTheme.cardValue()).foregroundStyle(IWTheme.textPrimary) }
                if let reading = reading(range) { VariabilityRange(reading: reading).padding(.vertical, 4) }
                if range.count > 2 { chart(range) }
                VStack(spacing: 6) {
                    if range.count > 1 {
                        DetailRow(title: tr("La plus basse"), value: tr("à \(SleepFormat.hour(range.low.timestamp))"))
                        DetailRow(title: tr("La plus haute"), value: tr("à \(SleepFormat.hour(range.high.timestamp))"))
                    }
                    ForEach(rows.filter { $0.1 != nil }, id: \.0) { DetailRow(title: $0.0, value: $0.1 ?? "") }
                    if let usual {
                        DetailRow(title: tr("Ton habitude, \(usual.nights) nuits"), value: text(usual.value))
                        if showsGap {
                            let gap = range.mean - usual.value
                            DetailRow(title: tr("Écart"), value: "\(gap >= 0 ? "+" : "−")\(text(abs(gap)))")
                        }
                    }
                    if range.count > 1 { DetailRow(title: tr("Relevés"), value: "\(range.count)") }
                }
            } else { UnavailableNote(message: tr("Non mesurée pendant cette nuit."), systemImage: symbol, unlock: unlock) }
        }
        .environment(\.variabilityReading, SleepRange(samples).flatMap(reading))
    }

    /// Médiane de la nuit, comme pour la plage habituelle.
    private func reading(_ range: SleepRange) -> VariabilityReading? {
        night.flatMap { night in RunningMath.median(samples.map(\.value)).map { VariabilityReading(value: $0, date: night) } }
    }

    private func chart(_ range: SleepRange) -> some View {
        let margin = max((range.high.value - range.low.value) * 0.12, 0.5)
        return Chart(samples, id: \.timestamp) { sample in
            LineMark(x: .value(tr("Heure"), sample.timestamp), y: .value(unit, sample.value)).foregroundStyle(tint).interpolationMethod(.monotone)
            if samples.count < 25 { PointMark(x: .value(tr("Heure"), sample.timestamp), y: .value(unit, sample.value)).foregroundStyle(tint).symbolSize(18) }
        }
        .selectable_date_metric_chart(samples) { text($0) }
        .chartYScale(domain: (range.low.value - margin)...(range.high.value + margin))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel(format: .dateTime.locale(.app).hour().minute()).font(.caption2)
            }
        }
        .frame(height: 120)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(grouped: "\(title), de \(text(range.low.value)) à \(text(range.high.value))"))
    }
}

// MARK: - Tendances

private struct SleepTrends: View {
    let nights: [SleepRecoveryMath.Episode]
    let hearts: [Date: SleepHeart]
    let wellness: [WellnessDay]
    @State private var kind: Kind = .duration

    private enum Kind: String, CaseIterable, Identifiable {
        case duration = "Durée", schedule = "Horaires", heart = "FC moyenne", lowest = "FC min", variability = "VFC", breath = "Respiration", wrist = "T° poignet"
        var id: String { rawValue }
    }

    var body: some View {
        SectionCard(title: tr("Tes dernières nuits"), systemImage: "chart.xyaxis.line") {
            Picker(tr("Mesure"), selection: $kind) { ForEach(Kind.allCases) { Text(tr(stored: $0.rawValue)).tag($0) } }
                .pickerStyle(.menu).tint(IWTheme.accent).padding(.leading, -12)
                .accessibilityIdentifier("sleep-trend-kind")
            switch kind {
            case .duration:
                PeriodBarChart(bars: nights.map { PeriodBar(date: Calendar.current.startOfDay(for: $0.end), value: $0.totalSleepSeconds / 3_600) }, unit: .day, tint: IWTheme.accent,
                               format: { SleepFormat.span($0 * 3_600) }, identifier: "sleep-trend-duration", isDuration: true)
            case .schedule: SleepScheduleChart(nights: nights)
            case .heart: curve(nights.compactMap { night in hearts[night.end].map { (night.end, $0.mean) } }, IWTheme.metricHeartRate, "bpm")
            case .lowest: curve(nights.compactMap { night in hearts[night.end].map { (night.end, $0.low) } }, IWTheme.metricHeartRate, "bpm")
            case .variability: curve(days(\.hrv), IWTheme.metricPower, "ms")
            case .breath: curve(days(\.respiratoryRate), IWTheme.metricCadence, "/min", 1)
            case .wrist: curve(days(\.wristTemperature), IWTheme.metricPace, "°C", 1)
            }
        }
    }

    private func days(_ value: (WellnessDay) -> Double?) -> [(Date, Double)] {
        wellness.suffix(30).filter { $0.sleepSeconds != nil }.compactMap { day in value(day).map { (day.day, $0) } }
    }

    @ViewBuilder private func curve(_ points: [(Date, Double)], _ tint: Color, _ unit: String, _ decimals: Int = 0) -> some View {
        if points.count >= 2 {
            NightTrend(values: points.map { DatedValue(date: $0.0, value: $0.1) }, tint: tint) { number($0, unit, decimals) }
        } else { UnavailableNote(message: tr("Moins de deux nuits avec cette mesure."), systemImage: "moon.zzz", unlock: tr("porter la montre la nuit.")) }
    }
}

/// Une barre par nuit, du début à la fin du sommeil mesuré.
private struct SleepScheduleChart: View {
    let nights: [SleepRecoveryMath.Episode]

    private func hour(_ value: Double) -> String { AppLanguage.hourText((Int(value.rounded()) % 24 + 24) % 24) }

    var body: some View {
        let bars = nights.map { (day: Calendar.current.startOfDay(for: $0.end), from: SleepFigures.clock($0.start, wakingDay: $0.end) / 3_600, to: SleepFigures.clock($0.end, wakingDay: $0.end) / 3_600) }
        // Bornes entières : l'axe porte des heures rondes.
        let top = (bars.map(\.from).min() ?? -2).rounded(.down), bottom = max(top + 1, (bars.map(\.to).max() ?? 8).rounded(.up))
        Chart(bars, id: \.day) { bar in
            BarMark(x: .value(tr("Nuit"), bar.day, unit: .day), yStart: .value(tr("Coucher"), bar.from), yEnd: .value(tr("Lever"), bar.to), width: .ratio(0.6))
                .foregroundStyle(IWTheme.accent).cornerRadius(3)
        }
        .chartYScale(domain: [bottom, top])
        .chartYAxis {
            AxisMarks(position: .trailing, values: Array(stride(from: top, through: bottom, by: max(1, ((bottom - top) / 5).rounded())))) { value in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel { if let raw = value.as(Double.self) { Text(hour(raw)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
            }
        }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.locale(.app).day().month(.defaultDigits)).font(.caption2) } }
        .frame(height: 180)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(grouped: "Heures de coucher et de lever sur \(nights.count) nuits"))
        PlainHint(tr("Chaque barre va du début à la fin de la nuit mesurée."))
    }
}
