import SwiftUI
import Charts
import iWorkoutShared

/// Tableau de bord statistiques (IW-UI-01) : sélecteur de période
/// (semaine/mois/année/tout), graphiques distance et durée, évolution des
/// allures et de la FC, VO2max HealthKit, records et charge/régularité.
/// Seules les métriques réellement calculées sont affichées.
struct StatsDashboardView: View {
    @Environment(PhoneAppModel.self) private var model

    /// Période analysée par les agrégats et graphiques.
    enum Period: String, CaseIterable, Identifiable {
        case week = "Semaine"
        case month = "Mois"
        case year = "Année"
        case all = "Tout"

        var id: String { rawValue }
    }

    @State private var period: Period = .week
    /// Calculées hors du rendu initial (splits + TRIMP de toutes les séances).
    @State private var extendedStats: FleetExtendedStats?
    @State private var trainingLoadTrend: TrainingLoadTrend?

    private struct CalculationKey: Hashable {
        let revision: Int
        let settings: AppSettings
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Ordre imposé (IW-UI-01-C01) : période, synthèse, graphiques de
                // progression, records, charge, puis indicateurs physiologiques.
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    period_picker
                    if !model.statistics_catalog_loaded || model.statistics_catalog_failed {
                        Text(model.statistics_catalog_failed ? "Santé indisponible : résultats partiels ou dernière lecture." : "Chargement de l’historique Santé…")
                            .font(IWTheme.label())
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                    summary_card
                    distance_duration_cards
                    trend_card
                    records_card
                    load_card
                    physiology_card
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle("Statistiques")
            .task { await model.refresh_statistics_catalog() }
            .task(id: CalculationKey(revision: model.statistics_revision, settings: model.settings)) {
                await compute_extended_stats()
            }
        }
    }

    // MARK: - Sélecteur de période

    /// Sélecteur de période en tête d'écran (défile avec le contenu).
    private var period_picker: some View {
        Picker("Période", selection: $period) {
            ForEach(Period.allCases) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.segmented)
    }

    private func compute_extended_stats() async {
        let sessions = model.statistics_sessions
        let settings = model.settings
        let now = Date()
        let task = Task.detached(priority: .userInitiated) {
            let fleet = FleetExtendedStatsCalculator.compute(sessions: sessions, settings: settings, now: now)
            let load = TrainingLoadTrend.compute(sessions: sessions, settings: settings, endingAt: now)
            return (fleet, load)
        }
        let computed = await task.value
        if !Task.isCancelled {
            extendedStats = computed.0
            trainingLoadTrend = computed.1
        }
    }

    // MARK: - Filtre de période

    private var period_start: Date? {
        let calendar = Calendar.current
        switch period {
        case .all:
            return nil
        case .week:
            return calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date()))
        case .month:
            return calendar.date(byAdding: .month, value: -1, to: calendar.startOfDay(for: Date()))
        case .year:
            return calendar.date(from: calendar.dateComponents([.year], from: Date()))
        }
    }

    private var period_sessions: [RunningSession] {
        guard let start = period_start else {
            return model.statistics_sessions.filter { $0.startDate <= Date() }
        }
        var result: [RunningSession] = []
        for session in model.statistics_sessions {
            if session.startDate >= start && session.startDate <= Date() {
                result.append(session)
            }
        }
        return result
    }

    private var period_label: String {
        period.rawValue
    }

    // MARK: - Indicateurs physiologiques (mesures réelles uniquement)

    /// Dernier bloc de l'écran : le VO2max n'est jamais une grande carte en tête,
    /// et son indisponibilité (mesure HealthKit requise) reste compacte.
    private var physiology_card: some View {
        SectionCard(title: "Indicateurs physiologiques", systemImage: "lungs.fill", tint: IWTheme.metricPower) {
            if let value = model.vo2maxMlPerKgMin {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Formatters.number_string(value, decimals: 1))
                        .font(IWTheme.heroValue())
                        .foregroundStyle(IWTheme.metricPower)
                    Text("mL/min/kg")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                Text("Dernière mesure réelle de l'app Santé.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            } else {
                UnavailableNote(message: "Non disponible : une mesure HealthKit est nécessaire.", systemImage: "lungs")
            }
        }
    }

    // MARK: - Agrégats de la période

    private var summary_card: some View {
        let stats = FleetStatsCalculator.compute(sessions: period_sessions)
        return SectionCard(title: "Synthèse · \(period_label)", systemImage: "gauge.with.dots.needle.50percent", tint: IWTheme.accent) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                MetricCard(title: "Séances", value: "\(stats.sessionCount)", systemImage: "figure.run", tint: IWTheme.accent)
                MetricCard(title: "Distance totale", value: distance_label(stats.totalDistanceMeters), systemImage: "map", tint: IWTheme.metricDistance)
                MetricCard(title: "Temps actif total", value: Formatters.duration_string(seconds: stats.totalActiveSeconds), systemImage: "timer", tint: IWTheme.accent)
                MetricCard(title: "Allure globale", value: Formatters.pace_string(sec_per_km: stats.overallAvgPaceSecPerKm, unitSystem: model.settings.unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace)
                MetricCard(title: "Plus longue séance", value: distance_label(stats.longestDistanceMeters), systemImage: "ruler", tint: IWTheme.metricElevation)
                MetricCard(title: "FC moyenne", value: bpm_string(stats.avgHeartRateBpm), systemImage: "heart.fill", tint: IWTheme.metricHeartRate)
                MetricCard(title: "Calories actives", value: kcal_string(stats.totalCaloriesKcal), systemImage: "flame.fill", tint: IWTheme.metricPace)
            }
        }
    }

    // MARK: - Graphiques distance et durée

    private var distance_duration_cards: some View {
        VStack(spacing: IWTheme.cardSpacing) {
            SectionCard(title: "Distance par \(bucket_label)", systemImage: "map", tint: IWTheme.metricDistance) {
                distance_chart
            }
            SectionCard(title: "Durée par \(bucket_label)", systemImage: "timer", tint: IWTheme.accent) {
                duration_chart
            }
        }
    }

    /// Granularité des barres : jour pour semaine/mois, mois sinon.
    private var uses_day_buckets: Bool {
        if period == .week || period == .month {
            return true
        }
        return false
    }

    private var bucket_label: String {
        if uses_day_buckets {
            return "jour"
        }
        return "mois"
    }

    private struct Bucket: Identifiable {
        let id: Date
        let label: String
        let meters: Double
        let seconds: TimeInterval
    }

    private var buckets: [Bucket] {
        let calendar = Calendar.current
        var result: [Bucket] = []
        if uses_day_buckets {
            let today = calendar.startOfDay(for: Date())
            var daysBack = 30
            if period == .week {
                daysBack = 6
            }
            for offset in stride(from: daysBack, through: 0, by: 1) {
                let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
                let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                var meters = 0.0
                var seconds: TimeInterval = 0
                for session in period_sessions {
                    if session.startDate >= day && session.startDate < nextDay {
                        meters += session.distanceMeters
                        seconds += session.activeDuration
                    }
                }
                result.append(Bucket(id: day, label: Self.bucketDayFormatter.string(from: day), meters: meters, seconds: seconds))
            }
        } else {
            var monthsBack = 23
            if period == .year {
                monthsBack = 11
            } else if period == .all, let earliest = period_sessions.map(\.startDate).min() {
                let currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
                let earliestMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: earliest)) ?? earliest
                monthsBack = max(0, calendar.dateComponents([.month], from: earliestMonth, to: currentMonth).month ?? 0)
            }
            for offset in stride(from: monthsBack, through: 0, by: 1) {
                let month = calendar.date(byAdding: .month, value: -offset, to: calendar.startOfDay(for: Date())) ?? Date()
                let nextMonth = calendar.date(byAdding: .month, value: 1, to: month) ?? month
                var meters = 0.0
                var seconds: TimeInterval = 0
                for session in period_sessions {
                    if session.startDate >= month && session.startDate < nextMonth {
                        meters += session.distanceMeters
                        seconds += session.activeDuration
                    }
                }
                result.append(Bucket(id: month, label: Self.bucketMonthFormatter.string(from: month), meters: meters, seconds: seconds))
            }
        }
        return result
    }

    private static let bucketDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d/M"
        return formatter
    }()

    private static let bucketMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "MMM"
        return formatter
    }()

    /// Le message vide ne s'affiche que si la période n'a réellement aucune
    /// séance : même source (`period_sessions`) que la synthèse, donc plus
    /// jamais d'incohérence entre les deux.
    private var has_period_sessions: Bool {
        !period_sessions.isEmpty
    }

    private var distance_chart: some View {
        Group {
            if has_period_sessions {
                Chart(buckets) { bucket in
                    BarMark(
                        x: .value("Période", bucket.label),
                        y: .value("Distance", bucket.meters / 1000.0)
                    )
                    .foregroundStyle(IWTheme.metricDistance)
                    .cornerRadius(4)
                }
                .selectable_category_metric_chart(buckets.map { ChartCategoryValue(label: $0.label, value: $0.meters / 1000) }) { Formatters.number_string($0, decimals: 2) + " km" }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .chartYAxisLabel("km", position: .topTrailing)
                .frame(height: 160)
            } else {
                UnavailableNote(message: "Aucune séance sur cette période.", systemImage: "chart.bar.xaxis")
            }
        }
    }

    private var duration_chart: some View {
        Group {
            if has_period_sessions {
                Chart(buckets) { bucket in
                    BarMark(
                        x: .value("Période", bucket.label),
                        y: .value("Durée", bucket.seconds / 3600.0)
                    )
                    .foregroundStyle(IWTheme.accent)
                    .cornerRadius(4)
                }
                .selectable_category_metric_chart(buckets.map { ChartCategoryValue(label: $0.label, value: $0.seconds / 3600) }) { Formatters.number_string($0, decimals: 2) + " h" }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel()
                            .font(.system(size: 10))
                    }
                }
                .chartYAxisLabel("h", position: .topTrailing)
                .frame(height: 160)
            } else {
                UnavailableNote(message: "Aucune séance sur cette période.", systemImage: "timer")
            }
        }
    }

    // MARK: - Évolution allures et FC

    private var trend_card: some View {
        SectionCard(title: "Évolution (allure et FC moyennes)", systemImage: "chart.line.flattrend.xyaxis", tint: IWTheme.metricHeartRate) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                pace_trend_chart
                heart_rate_trend_chart
            }
        }
    }

    private struct TrendPoint: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
    }

    private var pace_trend_points: [TrendPoint] {
        var result: [TrendPoint] = []
        for session in period_sessions {
            if let pace = session.avgPaceSecPerKm, pace > 0 {
                result.append(TrendPoint(id: session.id, date: session.startDate, value: pace_displayed_value(pace)))
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    /// Allure tracée dans l'unité du système d'unités (s/km métrique, s/mi impérial).
    private func pace_displayed_value(_ secPerKm: Double) -> Double {
        var result = secPerKm
        if model.settings.unitSystem == .imperial {
            result = UnitConversion.sec_per_mile(from_sec_per_km: secPerKm)
        }
        return result
    }

    private var heart_rate_trend_points: [TrendPoint] {
        var result: [TrendPoint] = []
        for session in period_sessions {
            if let heartRate = session.avgHeartRate {
                result.append(TrendPoint(id: session.id, date: session.startDate, value: heartRate))
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    private var pace_trend_chart: some View {
        Group {
            if !pace_trend_points.isEmpty {
                Chart(pace_trend_points) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Allure", point.value)
                    )
                    .foregroundStyle(IWTheme.metricPace)
                    .interpolationMethod(.monotone)
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Allure", point.value)
                    )
                    .foregroundStyle(IWTheme.metricPace)
                    .symbolSize(7)
                }
                // Axe inversé (le plus rapide en haut), graduations en min:s/km (ou /mi).
                .selectable_date_metric_chart(pace_trend_points.map { MetricSample(timestamp: $0.date, value: $0.value) }) { Formatters.pace_string(sec_per_km: $0, unitSystem: model.settings.unitSystem) }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartXAxis {
                    AxisMarks(format: .dateTime.day().month())
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel {
                            if let raw = value.as(Double.self) {
                                Text(Formatters.pace_tick_string(secondsPerUnit: raw, unitSystem: model.settings.unitSystem))
                                    .font(.system(size: 10))
                            }
                        }
                    }
                }
                .frame(height: 140)
            } else {
                UnavailableNote(message: "Au moins deux séances avec allure sont nécessaires.", systemImage: "speedometer")
            }
        }
    }

    private var heart_rate_trend_chart: some View {
        Group {
            if !heart_rate_trend_points.isEmpty {
                Chart(heart_rate_trend_points) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("bpm", point.value)
                    )
                    .foregroundStyle(IWTheme.metricHeartRate)
                    .interpolationMethod(.monotone)
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("bpm", point.value)
                    )
                    .foregroundStyle(IWTheme.metricHeartRate)
                    .symbolSize(7)
                }
                // Domaine sans zéro forcé : les variations de FC restent lisibles.
                .selectable_date_metric_chart(heart_rate_trend_points.map { MetricSample(timestamp: $0.date, value: $0.value) }) { Formatters.number_string($0, decimals: 0) + " bpm" }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(format: .dateTime.day().month())
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel {
                            if let raw = value.as(Double.self) {
                                Text("\(Int(raw.rounded()))")
                                    .font(.system(size: 10))
                            }
                        }
                    }
                }
                .chartYAxisLabel("bpm", position: .topTrailing)
                .frame(height: 140)
            } else {
                UnavailableNote(message: "Au moins deux séances avec fréquence cardiaque sont nécessaires.", systemImage: "heart.fill")
            }
        }
    }

    // MARK: - Records (toutes périodes)

    private var records_card: some View {
        SectionCard(title: "Records", systemImage: "trophy.fill", tint: IWTheme.metricPace) {
            if let stats = extendedStats {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                    MetricCard(title: "Plus grande distance", value: distance_label(stats.longestDistanceMeters), systemImage: "map", tint: IWTheme.metricDistance, size: .secondary)
                    MetricCard(title: "Plus longue durée", value: Formatters.duration_string(seconds: stats.longestDurationSeconds), systemImage: "timer", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: "Vitesse moyenne max", value: Formatters.speed_string(kmh: stats.maxAvgSpeedKmh, unitSystem: model.settings.unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace, size: .secondary)
                    MetricCard(title: "Meilleur kilomètre", value: best_kilometer_string(stats), systemImage: "flag.checkered", tint: IWTheme.metricHeartRate, size: .secondary)
                    ForEach(stats.bestStandardTimes, id: \.distanceMeters) { time in
                        MetricCard(title: standard_time_title(time.distanceMeters), value: Formatters.duration_string(seconds: time.seconds), systemImage: "stopwatch", tint: IWTheme.accent, size: .secondary)
                    }
                }
                if !stats.bestStandardTimes.isEmpty {
                    Text("Temps standards interpolés (courses détaillées) sur la distance système : non homologués.")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                let predictions = RacePrediction.estimate(from: stats.bestStandardTimes)
                if !predictions.isEmpty {
                    Text("Projections de course · modèle de Riegel")
                        .font(IWTheme.labelMedium())
                        .foregroundStyle(IWTheme.textPrimary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                        ForEach(predictions) { prediction in
                            MetricCard(title: prediction_title(prediction),
                                       value: Formatters.duration_string(seconds: prediction.seconds),
                                       systemImage: "figure.run", tint: IWTheme.metricPace, size: .secondary)
                        }
                    }
                    Text("Estimation issue d’un record interpolé sur la distance de référence indiquée; le modèle ne tient pas compte de l’endurance spécifique, du parcours, de la météo ni de la préparation.")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
            } else {
                ProgressView()
            }
        }
    }

    private func best_kilometer_string(_ stats: FleetExtendedStats) -> String {
        if let pace = stats.bestKilometerPaceSecPerKm {
            return Formatters.pace_string(sec_per_km: pace, unitSystem: model.settings.unitSystem)
        }
        return "--"
    }

    private func standard_time_title(_ meters: Double) -> String {
        if meters >= 1000 {
            return "Meilleur temps \(Int((meters / 1000).rounded())) km"
        }
        return "Meilleur temps \(Int(meters.rounded())) m"
    }

    private func prediction_title(_ prediction: RacePrediction.Estimate) -> String {
        var result = "Projection"
        if prediction.targetMeters == 5000 { result = "Projection 5 km" }
        if prediction.targetMeters == 10000 { result = "Projection 10 km" }
        if prediction.targetMeters == 21097.5 { result = "Projection semi" }
        if prediction.targetMeters == 42195 { result = "Projection marathon" }
        result += " · réf. \(reference_distance_title(prediction.sourceMeters))"
        return result
    }

    private func reference_distance_title(_ meters: Double) -> String {
        var result = "\(Int((meters / 1000).rounded())) km"
        if abs(meters - 21097.5) < 1 { result = "semi" }
        return result
    }

    // MARK: - Charge et régularité (fenêtres 7/28 jours)

    private var load_card: some View {
        SectionCard(title: "Charge et régularité", systemImage: "scalemass", tint: IWTheme.metricPower) {
            if let stats = extendedStats {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                    MetricCard(title: "Séances 7 j", value: "\(stats.sessionCount7Days)", systemImage: "figure.run", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: "Distance 7 j", value: distance_label(stats.distance7DaysMeters), systemImage: "map", tint: IWTheme.metricDistance, size: .secondary)
                    MetricCard(title: "Allure moy. 7 j", value: Formatters.pace_string(sec_per_km: stats.avgPace7DaysSecPerKm, unitSystem: model.settings.unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace, size: .secondary)
                    MetricCard(title: "TRIMP 7 j", value: trimp_string(stats.trimp7Days), systemImage: "gauge.with.dots.needle.67percent", tint: IWTheme.metricPower, size: .secondary)
                    MetricCard(title: "Séances 28 j", value: "\(stats.sessionCount28Days)", systemImage: "figure.run", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: "Distance 28 j", value: distance_label(stats.distance28DaysMeters), systemImage: "map", tint: IWTheme.metricDistance, size: .secondary)
                    MetricCard(title: "Allure moy. 28 j", value: Formatters.pace_string(sec_per_km: stats.avgPace28DaysSecPerKm, unitSystem: model.settings.unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace, size: .secondary)
                    MetricCard(title: "TRIMP 28 j", value: trimp_string(stats.trimp28Days), systemImage: "gauge.with.dots.needle.50percent", tint: IWTheme.metricPower, size: .secondary)
                    MetricCard(title: "Ratio aigu/chronique", value: ratio_string(stats.acuteChronicRatio), systemImage: "divide", tint: IWTheme.metricCadence, size: .secondary)
                    MetricCard(title: "Semaines actives (8 sem.)", value: "\(stats.activeWeeksLast8Weeks)", systemImage: "calendar", tint: IWTheme.metricElevation, size: .secondary)
                }
                Text("TRIMP : estimation de charge (Banister). Ratio aigu/chronique = (TRIMP 7 j / 7) ÷ (TRIMP 28 j / 28) : indicateur d'interprétation, jamais un diagnostic de risque de blessure.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                if let trend = trainingLoadTrend, trend.points.count > 1 {
                    Chart {
                        ForEach(trend.points) { point in
                            LineMark(x: .value("Date", point.date), y: .value("EMA TRIMP 7 j", point.acute))
                                .foregroundStyle(IWTheme.metricPower)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                            LineMark(x: .value("Date", point.date), y: .value("EMA TRIMP 42 j", point.chronic))
                                .foregroundStyle(IWTheme.metricHeartRate)
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                        }
                    }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel().font(.system(size: 10)) } }
                    .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(IWTheme.separator); AxisValueLabel().font(.system(size: 10)) } }
                    .frame(height: 150)
                    HStack(spacing: 14) {
                        Label("EMA 7 j", systemImage: "line.diagonal").foregroundStyle(IWTheme.metricPower)
                        Label("EMA 42 j", systemImage: "line.diagonal").foregroundStyle(IWTheme.metricHeartRate)
                    }
                    .font(IWTheme.label())
                    if trend.completeDays < trend.totalDays {
                        UnavailableNote(message: "Historique partiel : TRIMP inexploitable pour certaines journées; la courbe sous-estime alors la charge observée.", systemImage: "exclamationmark.triangle")
                    } else {
                        Text("Lissage exponentiel du TRIMP quotidien, constantes 7 et 42 jours. Une journée sans course vaut zéro.")
                            .font(IWTheme.label())
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                }
            } else {
                ProgressView()
            }
        }
    }

    // MARK: - Formats locaux

    private func distance_label(_ meters: Double) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: meters)
        }
        return Formatters.distance_string(meters: meters)
    }

    private func bpm_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) bpm"
        }
        return result
    }

    private func kcal_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) kcal"
        }
        return result
    }

    private func trimp_string(_ value: Double?) -> String {
        Formatters.number_string(value, decimals: 0)
    }

    private func ratio_string(_ value: Double?) -> String {
        Formatters.number_string(value, decimals: 2)
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return StatsDashboardView().environment(model)
}
#endif
