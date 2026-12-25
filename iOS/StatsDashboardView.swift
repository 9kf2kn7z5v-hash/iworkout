import SwiftUI
import Charts
import iWorkoutShared

/// Statistiques : synthèse, volume et évolution sur la période choisie, records,
/// charge et repères. Une valeur absente est nommée, jamais remplacée par « -- ».
struct StatsDashboardView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var period = LaunchArguments.value("--demo-period").flatMap(Period.init) ?? .week

    enum Period: String, CaseIterable, Identifiable {
        case week = "Semaine", month = "Mois", year = "Année", all = "Tout"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .week: "7 derniers jours"
            case .month: "Un mois glissant"
            case .year: "Depuis le 1er janvier"
            case .all: "Tout l’historique"
            }
        }

        func start(_ now: Date, _ calendar: Calendar) -> Date? {
            let today = calendar.startOfDay(for: now)
            switch self {
            case .week: return calendar.date(byAdding: .day, value: -6, to: today)
            case .month: return calendar.date(byAdding: .month, value: -1, to: today)
            case .year: return calendar.dateInterval(of: .year, for: now)?.start
            case .all: return nil
            }
        }
        var daily: Bool { self == .week || self == .month }
    }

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

        init(_ sessions: [RunningSession], period: Period, units: UnitText, now: Date = Date(), calendar: Calendar = .current) {
            let start = period.start(now, calendar)
            let used = sessions.filter { $0.startDate <= now && $0.startDate >= start ?? .distantPast }
            stats = FleetStatsCalculator.compute(sessions: used)
            let first = start ?? used.map(\.startDate).min() ?? now
            range = min(first, now)...now
            let buckets = used.isEmpty ? [] : RunVolume.buckets(used, from: first, until: now, daily: period.daily)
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    Picker("Période", selection: $period) {
                        ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if model.statistics_catalog_failed {
                        LoadFailureNote(message: "Santé est indisponible : seules les dernières séances lues sont comptées.") {
                            Task { await model.refresh_statistics_catalog() }
                        }
                    }
                    let figures = Figures(model.statistics_sessions, period: period, units: model.units)
                    summary(figures)
                    volume(figures)
                    trends(figures)
                    RunningRecordsDashboard()
                    longest
                    load
                    physiology
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle("Statistiques")
            .refreshable { await model.refresh_statistics_catalog() }
            .task { await model.refresh_statistics_catalog() }
        }
    }

    private var isReading: Bool { !model.statistics_catalog_loaded && !model.statistics_catalog_failed }

    // MARK: - Synthèse

    private func summary(_ figures: Figures) -> some View {
        let stats = figures.stats, units = model.units
        return SectionCard(title: period.title, systemImage: "gauge.with.dots.needle.50percent", tint: IWTheme.accent) {
            if stats.sessionCount == 0 {
                if isReading { RowsSkeleton(rows: 3, label: "Lecture de l’historique") }
                else { UnavailableNote(message: "Aucune course sur cette période.", systemImage: "figure.run", unlock: "choisir une période plus longue, ou enregistrer une sortie.") }
            } else {
                LazyVGrid(columns: guidedColumns, spacing: IWTheme.cardSpacing) {
                    MetricCard(title: "Distance", value: units.distance(stats.totalDistanceMeters), systemImage: "map", tint: IWTheme.metricDistance)
                    MetricCard(title: "Temps actif", value: Formatters.duration_string(seconds: stats.totalActiveSeconds), systemImage: "timer", tint: IWTheme.accent)
                    MetricCard(title: "Courses", value: "\(stats.sessionCount)", systemImage: "figure.run", tint: IWTheme.accent)
                    if let pace = stats.overallAvgPaceSecPerKm {
                        MetricCard(title: "Allure moyenne", value: units.paceText(units.pace(pace)), systemImage: "speedometer", tint: IWTheme.metricPace)
                    }
                    MetricCard(title: "Plus longue course", value: units.distance(stats.longestDistanceMeters), systemImage: "ruler", tint: IWTheme.metricElevation)
                    if let heart = stats.avgHeartRateBpm {
                        MetricCard(title: "FC moyenne", value: "\(Int(heart.rounded())) bpm", systemImage: "heart.fill", tint: IWTheme.metricHeartRate)
                    }
                    if let energy = stats.totalCaloriesKcal {
                        MetricCard(title: "Calories actives", value: "\(units.number(energy)) kcal", systemImage: "flame.fill", tint: IWTheme.metricPace)
                    }
                }
                let missing = [stats.avgHeartRateBpm == nil ? "fréquence cardiaque" : nil, stats.totalCaloriesKcal == nil ? "calories" : nil].compactMap { $0 }
                if !missing.isEmpty {
                    Text("Sans \(missing.joined(separator: " ni ")) sur cette période.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - Volume

    @ViewBuilder private func volume(_ figures: Figures) -> some View {
        let unit: Calendar.Component = period.daily ? .day : .month, name = period.daily ? "jour" : "mois"
        SectionCard(title: "Distance par \(name)", systemImage: "map", tint: IWTheme.metricDistance) {
            ChartStateView(phase: isReading && figures.distance.isEmpty ? .loading : .ready, isEmpty: !figures.distance.contains { $0.value > 0 }, height: 180,
                           emptyMessage: "Aucune distance mesurée sur cette période.", systemImage: "chart.bar.xaxis") {
                PeriodBarChart(bars: figures.distance, unit: unit, tint: IWTheme.metricDistance, format: { "\(model.units.number($0, 1)) \(model.units.lengthUnit)" },
                               identifier: "stats-distance", currentIsPartial: !period.daily)
            }
        }
        SectionCard(title: "Durée par \(name)", systemImage: "timer", tint: IWTheme.accent) {
            ChartStateView(phase: isReading && figures.hours.isEmpty ? .loading : .ready, isEmpty: !figures.hours.contains { $0.value > 0 }, height: 180,
                           emptyMessage: "Aucune course sur cette période.", systemImage: "timer") {
                PeriodBarChart(bars: figures.hours, unit: unit, tint: IWTheme.accent, format: { Formatters.duration_string(seconds: $0 * 3_600) },
                               identifier: "stats-duration", currentIsPartial: !period.daily)
            }
        }
    }

    // MARK: - Évolution

    @ViewBuilder private func trends(_ figures: Figures) -> some View {
        SectionCard(title: "Allure moyenne par course", systemImage: "speedometer", tint: IWTheme.metricPace) {
            ChartStateView(phase: isReading && figures.pace.isEmpty ? .loading : .ready, isEmpty: figures.pace.count < 2, height: 170,
                           emptyMessage: "Moins de deux courses avec allure sur cette période.", unlock: "choisir une période plus longue.", systemImage: "speedometer") {
                TrendPlot(values: figures.pace, average: TrendPlot.average(figures.pace), tint: IWTheme.metricPace, format: model.units.paceText,
                          tick: model.units.paceText, reversed: true, period: figures.range, identifier: "pace-trend-chart")
            }
            if figures.unusualPaces > 0 {
                Text("\(figures.unusualPaces == 1 ? "1 course n’est pas montrée" : "\(figures.unusualPaces) courses ne sont pas montrées") : moins de 400 m, ou allure hors de 2 à 20 min/km.")
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
        }
        SectionCard(title: "FC moyenne par course", systemImage: "heart.fill", tint: IWTheme.metricHeartRate) {
            ChartStateView(phase: isReading && figures.heart.isEmpty ? .loading : .ready, isEmpty: figures.heart.count < 2, height: 170,
                           emptyMessage: "Moins de deux courses avec fréquence cardiaque sur cette période.", unlock: "choisir une période plus longue, ou courir avec la montre au poignet.", systemImage: "heart.slash") {
                TrendPlot(values: figures.heart, average: TrendPlot.average(figures.heart), tint: IWTheme.metricHeartRate, format: { "\(Int($0.rounded())) bpm" },
                          period: figures.range, identifier: "heart-trend-chart")
            }
        }
    }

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
            result.append(Highlight(id: "Plus longue distance", value: units.distance(run.distanceMeters), session: run))
        }
        if let run = runs.max(by: { $0.activeDuration < $1.activeDuration }) {
            result.append(Highlight(id: "Plus longue durée", value: Formatters.duration_string(seconds: run.activeDuration), session: run))
        }
        if let run = model.digests.runs.max(by: { ($0.ascent ?? 0) < ($1.ascent ?? 0) }), let ascent = run.ascent, ascent > 0,
           let session = runs.first(where: { $0.id == run.id }) {
            result.append(Highlight(id: "Plus fort dénivelé", value: units.height(ascent), session: session))
        }
        return result
    }

    private var longest: some View {
        let rows = highlights
        return SectionCard(title: "Sorties remarquables", systemImage: "rosette", tint: IWTheme.metricPace) {
            if rows.isEmpty {
                if isReading { RowsSkeleton(rows: 2, label: "Lecture de l’historique") }
                else { UnavailableNote(message: "Aucune course enregistrée.", systemImage: "figure.run") }
            }
            ForEach(rows) { row in
                NavigationLink { SessionDetailIOSView(session: row.session) } label: {
                    RunningResultRow(title: row.id, value: row.value,
                                     caption: row.session.startDate.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Charge et repères

    private var load: some View {
        AthleteCard(title: "Charge et régularité", systemImage: "scalemass", tint: IWTheme.metricPower, guide: .load, identifier: "stats-load") {
            LoadPage()
        } content: {
            AthleteState(rows: 4, label: "Calcul de la charge") { athlete in
                let load = athlete.runLoad, units = model.units
                if let week = load.window(7), let month = load.window(28), month.sessions > 0 {
                    row("7 jours", week)
                    Divider()
                    row("28 jours", month)
                    Divider()
                    if let ratio = load.ratio {
                        LabeledContent("Fatigue / fond", value: units.number(ratio, 2)).font(.subheadline)
                    }
                    LabeledContent("Semaines avec course, sur 8", value: "\(activeWeeks(load))").font(.subheadline)
                } else {
                    UnavailableNote(message: "Aucune course sur les 28 derniers jours.", systemImage: "calendar", unlock: "reprendre avec une sortie facile.")
                }
            }
        }
    }

    private func row(_ title: String, _ window: TrainingLoad.Window) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(window.load.map { "charge \(model.units.number($0))" } ?? "sans charge cardiaque").font(.subheadline).monospacedDigit()
            }
            .foregroundStyle(IWTheme.textPrimary)
            Text("\(window.sessions) course\(window.sessions > 1 ? "s" : "") · \(model.units.distance(window.meters)) · \(Formatters.duration_string(seconds: window.seconds))\(window.estimated > 0 ? " · en partie estimée" : "")")
                .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func activeWeeks(_ load: TrainingLoad) -> Int {
        let days = load.days.suffix(56).map(\.sessions)
        return stride(from: 0, to: days.count, by: 7).filter { index in days[index..<min(days.count, index + 7)].contains { $0 > 0 } }.count
    }

    private var physiology: some View {
        AthleteCard(title: "Indicateurs physiologiques", systemImage: "lungs.fill", tint: IWTheme.metricPower, identifier: "stats-physiology") {
            LevelPage()
        } content: {
            AthleteState(rows: 3, label: "Estimation du niveau") { athlete in
                LevelSummary(athlete: athlete, height: 110)
            }
            if let value = model.vo2maxMlPerKgMin {
                HStack {
                    Text("VO₂max Apple, dernière valeur de Santé").font(.subheadline)
                    Spacer()
                    Text(model.units.number(value, 1)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    GuideButton(guide: .appleVO2, value: model.units.number(value, 1))
                }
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
