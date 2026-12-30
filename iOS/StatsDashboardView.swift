import SwiftUI
import Charts
import iWorkoutShared

/// Thèmes de l'onglet Statistiques. Chaque carte n'existe que dans un seul thème.
enum StatsTheme: String, CaseIterable, Identifiable {
    case summary = "Bilan", form = "Forme", run = "Course", records = "Records"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .summary: "chart.bar.fill"
        case .form: "heart.text.square.fill"
        case .run: "figure.run"
        case .records: "trophy.fill"
        }
    }
    /// Ce que le thème contient, en une ligne.
    var hint: String {
        switch self {
        case .summary: tr("Ce que tu as couru, sur la période choisie.")
        case .form: tr("Où tu en es, et ce que l’entraînement demande à ton corps.")
        case .run: tr("Ta façon de courir, ton terrain et tes parcours, sur un an.")
        case .records: tr("Tes meilleurs temps, tes projections et tes plus grandes sorties.")
        }
    }
}

/// Tout l'historique en un seul onglet, rangé par thème.
struct StatsDashboardView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var theme: StatsTheme

    init(theme: StatsTheme = .summary) {
        _theme = State(initialValue: LaunchArguments.value("--demo-theme").flatMap(StatsTheme.init) ?? theme)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    VStack(alignment: .leading, spacing: 10) {
                        StatsThemePicker(selection: $theme)
                        PlainHint(theme.hint)
                    }
                    if model.statistics_catalog_failed {
                        LoadFailureNote(message: tr("Santé est indisponible : seules les dernières séances lues sont comptées.")) {
                            Task { await model.refresh_statistics_catalog() }
                        }
                    }
                    if model.digests.isPreparing, theme == .form || theme == .run { IndexingNote(done: model.digests.done, total: model.digests.total) }
                    switch theme {
                    case .summary: SummaryTheme()
                    case .form: FormTheme()
                    case .run: RunTheme()
                    case .records: RecordsTheme()
                    }
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle(tr("Statistiques"))
            .refreshable {
                await model.refresh_statistics_catalog()
                await model.refresh_wellness(after: 0)
            }
            .task { await model.refresh_statistics_catalog() }
        }
    }
}

/// Quatre thèmes de même largeur, distincts du choix de période placé dessous. La pastille glisse de l'un à l'autre.
private struct StatsThemePicker: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selection: StatsTheme
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(StatsTheme.allCases) { theme in
                let chosen = theme == selection
                Button { withAnimation(reduceMotion ? nil : Motion.change) { selection = theme } } label: {
                    VStack(spacing: 5) {
                        Image(systemName: theme.symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                            .symbolEffect(.bounce, value: chosen && !reduceMotion).accessibilityHidden(true)
                        Text(tr(stored: theme.rawValue)).font(IWTheme.labelMedium()).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(chosen ? IWTheme.onAccent : IWTheme.textSecondary)
                    .background {
                        if chosen {
                            RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius - 5, style: .continuous).fill(IWTheme.accent)
                                .matchedGeometryEffect(id: "theme", in: pill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(IWCardPressStyle())
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("theme-\(theme.rawValue)")
            }
        }
        .padding(5)
        .iw_card()
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Bilan : tout ce qui dépend de la période choisie, et rien d'autre.
struct SummaryTheme: View {
    private enum Measure { case distance, duration }

    @Environment(PhoneAppModel.self) private var model
    @State private var period = LaunchArguments.value("--demo-period").flatMap(StatsPeriod.init) ?? .lastDays
    @State private var measure = Measure.distance

    /// Valeurs de la période, calculées une seule fois par affichage.
    private struct Figures {
        let stats: FleetStats
        let distance: [PeriodBar]
        let hours: [PeriodBar]
        let pace: [DatedValue]
        /// Courses trop courtes ou à l'allure impossible : écartées du graphique d'allure.
        let unusualPaces: Int
        let heart: [DatedValue]
        let range: ClosedRange<Date>

        init(_ sessions: [RunningSession], period: StatsPeriod, units: UnitText, now: Date = Date(), calendar: Calendar = .current) {
            let start = period.start(now, calendar)
            let used = sessions.filter { $0.startDate <= now && $0.startDate >= start }
            stats = FleetStatsCalculator.compute(sessions: used)
            range = min(start, now)...now
            let buckets = used.isEmpty ? [] : RunVolume.buckets(used, from: start, until: now, daily: period.daily)
            distance = buckets.map { PeriodBar(date: $0.id, value: units.length($0.meters)) }
            hours = buckets.map { PeriodBar(date: $0.id, value: $0.seconds / 3_600) }
            let ordered = used.sorted { $0.startDate < $1.startDate }
            // Une seule séance arrêtée après 50 m, à 90 min/km, écrasait toutes les autres.
            let paces = ordered.compactMap { run in run.avgPaceSecPerKm.flatMap { $0.isFinite && $0 > 0 ? (run, $0) : nil } }
            let usual = paces.filter { $0.0.distanceMeters >= 400 && (120...1_200).contains($0.1) }
            pace = usual.map { DatedValue(id: $0.0.id, date: $0.0.startDate, value: units.pace($0.1)) }
            unusualPaces = paces.count - usual.count
            heart = ordered.compactMap { run in run.avgHeartRate.map { DatedValue(id: run.id, date: run.startDate, value: $0) } }
        }
    }

    var body: some View {
        Picker(tr("Période"), selection: $period) {
            ForEach(StatsPeriod.allCases) { Text(tr(stored: $0.rawValue)).tag($0) }
        }
        .pickerStyle(.segmented)
        let figures = Figures(model.statistics_sessions, period: period, units: model.units)
        summary(figures)
        volume(figures)
        trends(figures)
        MoreLinks { EmptyView() }
    }

    private var isReading: Bool { !model.statistics_catalog_loaded && !model.statistics_catalog_failed }

    // MARK: - Synthèse

    private func summary(_ figures: Figures) -> some View {
        let stats = figures.stats, units = model.units
        return SectionCard(title: period.title, systemImage: "gauge.with.dots.needle.50percent", tint: IWTheme.accent) {
            if stats.sessionCount == 0 {
                if isReading { RowsSkeleton(rows: 3, label: tr("Lecture de l’historique")) }
                else { UnavailableNote(message: tr("Aucune course sur cette période."), systemImage: "figure.run", unlock: tr("choisir une période plus longue, ou enregistrer une sortie.")) }
            } else {
                LazyVGrid(columns: guidedColumns, spacing: IWTheme.cardSpacing) {
                    MetricCard(title: tr("Distance"), value: units.distance(stats.totalDistanceMeters), systemImage: "map")
                    MetricCard(title: tr("Temps actif"), value: Formatters.duration_string(seconds: stats.totalActiveSeconds), systemImage: "timer")
                    MetricCard(title: tr("Courses"), value: "\(stats.sessionCount)", systemImage: "figure.run")
                    if let pace = stats.overallAvgPaceSecPerKm {
                        MetricCard(title: tr("Allure moyenne"), value: units.paceText(units.pace(pace)), systemImage: "speedometer")
                    }
                    MetricCard(title: tr("Plus longue course"), value: units.distance(stats.longestDistanceMeters), systemImage: "ruler")
                    if let heart = stats.avgHeartRateBpm {
                        MetricCard(title: tr("FC moyenne"), value: "\(Int(heart.rounded())) bpm", systemImage: "heart.fill")
                    }
                    if let energy = stats.totalCaloriesKcal {
                        MetricCard(title: tr("Calories actives"), value: "\(units.number(energy)) kcal", systemImage: "flame.fill")
                    }
                }
                let missing = [stats.avgHeartRateBpm == nil ? tr("fréquence cardiaque") : nil, stats.totalCaloriesKcal == nil ? tr("calories") : nil].compactMap { $0 }
                if !missing.isEmpty {
                    Text(tr(grouped: "Sans \(missing.joined(separator: " ni ")) sur cette période.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - Volume

    private var sports: SportVolume.Period {
        switch period {
        case .lastDays, .week: .week
        case .month: .month
        case .year: .year
        case .rolling: .rolling
        }
    }

    private func volume(_ figures: Figures) -> some View {
        let unit: Calendar.Component = period.daily ? .day : .month, isDistance = measure == .distance, units = model.units
        let bars = isDistance ? figures.distance : figures.hours
        let format: (Double) -> String = { isDistance ? "\(units.number($0, 1)) \(units.lengthUnit)" : Formatters.duration_string(seconds: $0 * 3_600) }
        return AthleteCard(title: tr("Volume par \(period.daily ? tr("jour") : tr("mois"))"), systemImage: "chart.bar.fill", tint: IWTheme.metricDistance, identifier: "volume-card") {
            SportVolumeView(period: sports)
        } content: {
            Picker(tr("Mesure"), selection: $measure) {
                Text(tr("Distance")).tag(Measure.distance)
                Text(tr("Durée")).tag(Measure.duration)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("volume-measure")
            if !period.daily, let last = bars.last { PlainHint(tr("Dont \(format(last.value)) ce mois-ci.")) }
            ChartStateView(phase: isReading && bars.isEmpty ? .loading : .ready, isEmpty: !bars.contains { $0.value > 0 }, height: 180,
                           emptyMessage: isDistance ? tr("Aucune distance mesurée sur cette période.") : tr("Aucune course sur cette période."), systemImage: "chart.bar.xaxis") {
                PeriodBarChart(bars: bars, unit: unit, tint: isDistance ? IWTheme.metricDistance : IWTheme.accent, format: format,
                               identifier: isDistance ? "stats-distance" : "stats-duration", currentIsPartial: !period.daily, isDuration: !isDistance)
                    .id(measure)
            }
            NavigationLink { SportVolumeView() } label: {
                Label(tr("Marche et autres sports, comparés à l’an dernier"), systemImage: "figure.walk").font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    .frame(minHeight: IWTheme.touchTarget)
            }
            .accessibilityIdentifier("sport-volumes")
        }
    }

    // MARK: - Évolution

    @ViewBuilder private func trends(_ figures: Figures) -> some View {
        SectionCard(title: tr("Allure moyenne par course"), systemImage: "speedometer", tint: IWTheme.metricPace) {
            ChartStateView(phase: isReading && figures.pace.isEmpty ? .loading : .ready, isEmpty: figures.pace.count < 2, height: 170,
                           emptyMessage: tr("Moins de deux courses avec allure sur cette période."), unlock: tr("choisir une période plus longue."), systemImage: "speedometer") {
                TrendPlot(values: figures.pace, average: TrendPlot.average(figures.pace), tint: IWTheme.metricPace, format: model.units.paceText,
                          tick: model.units.paceText, reversed: true, period: figures.range, identifier: "pace-trend-chart")
            }
            if figures.unusualPaces > 0 {
                Text(tr(grouped: "\(figures.unusualPaces == 1 ? tr("1 course n’est pas montrée") : tr("\(figures.unusualPaces) courses ne sont pas montrées")) : moins de 400 m, ou allure hors de 2 à 20 min/km."))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
        }
        SectionCard(title: tr("FC moyenne par course"), systemImage: "heart.fill", tint: IWTheme.metricHeartRate) {
            ChartStateView(phase: isReading && figures.heart.isEmpty ? .loading : .ready, isEmpty: figures.heart.count < 2, height: 170,
                           emptyMessage: tr("Moins de deux courses avec fréquence cardiaque sur cette période."), unlock: tr("choisir une période plus longue, ou courir avec la montre au poignet."), systemImage: "heart.slash") {
                TrendPlot(values: figures.heart, average: TrendPlot.average(figures.heart), tint: IWTheme.metricHeartRate, format: { "\(Int($0.rounded())) bpm" },
                          period: figures.range, identifier: "heart-trend-chart")
            }
        }
    }
}

/// Records : les meilleurs temps, les projections, puis les sorties hors norme.
struct RecordsTheme: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        RunningRecordsDashboard()
        longest
        MoreLinks { EmptyView() }
    }

    private var isReading: Bool { !model.statistics_catalog_loaded && !model.statistics_catalog_failed }

    // MARK: - Sorties remarquables

    private struct Highlight: Identifiable {
        let id: String
        let value: String
        let session: RunningSession
    }

    private var highlights: [Highlight] {
        let runs = model.statistics_sessions, units = model.units
        var result: [Highlight] = []
        if let run = runs.max(by: { $0.distanceMeters < $1.distanceMeters }) {
            result.append(Highlight(id: tr("Plus longue distance"), value: units.distance(run.distanceMeters), session: run))
        }
        if let run = runs.max(by: { $0.activeDuration < $1.activeDuration }) {
            result.append(Highlight(id: tr("Plus longue durée"), value: Formatters.duration_string(seconds: run.activeDuration), session: run))
        }
        if let run = model.digests.runs.max(by: { ($0.ascent ?? 0) < ($1.ascent ?? 0) }), let ascent = run.ascent, ascent > 0,
           let session = runs.first(where: { $0.id == run.id }) {
            result.append(Highlight(id: tr("Plus fort dénivelé"), value: units.height(ascent), session: session))
        }
        return result
    }

    private var longest: some View {
        let rows = highlights
        return SectionCard(title: tr("Sorties remarquables"), systemImage: "rosette", tint: IWTheme.metricPace) {
            if rows.isEmpty {
                if isReading { RowsSkeleton(rows: 2, label: tr("Lecture de l’historique")) }
                else { UnavailableNote(message: tr("Aucune course enregistrée."), systemImage: "figure.run") }
            }
            ForEach(rows) { row in
                NavigationLink { SessionDetailIOSView(session: row.session) } label: {
                    RunningResultRow(title: row.id, value: row.value,
                                     caption: row.session.startDate.formatted(.dateTime.locale(.app).day().month(.wide).year()))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return StatsDashboardView().environment(model)
}
#endif
