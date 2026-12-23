import SwiftUI
import Charts
import iWorkoutShared

/// Écran d'accueil (IW-UI-01) : synthèse de la semaine, dernière course,
/// progression (7 j / 28 j / annuelle), séances récentes et bandeau live
/// quand une séance est en cours sur la montre.
struct HomeView: View {
    @Environment(PhoneAppModel.self) private var model
    /// Onglet sélectionné dans le TabView parent (« Voir tout l'historique »).
    @Binding var selectedTab: Int

    @State private var path: [HistoryEntry] = []
    @State private var progressionPeriod: ProgressionPeriod = .week
    @State private var selectedBucket: String?

    private enum ProgressionPeriod: String, CaseIterable {
        case week = "Semaine", month = "Mois", year = "Année"
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    build_identity
                    if let snapshot = model.liveSnapshot, snapshot.state != "ended" {
                        live_banner(snapshot)
                    }
                    progression_card
                    recent_sessions_card
                    if let last = model.sessions.first {
                        last_session_card(last)
                    }
                    week_summary_card
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle("Accueil")
            .navigationDestination(for: HistoryEntry.self) { entry in
                entry_detail(entry)
            }
        }
    }

    private var build_identity: some View {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let revision = info["IWorkoutGitRevision"] as? String
        let suffix = revision.flatMap { $0 == "unknown" ? nil : $0 }.map { " · \($0)" } ?? ""
        return Text("iWorkout \(version) (build \(build))\(suffix)")
            .font(.caption.monospaced())
            .foregroundStyle(IWTheme.textSecondary)
            .accessibilityIdentifier("home-build-identity")
    }

    /// Détail selon le type d'entrée (séance iWorkout ou activité Santé).
    @ViewBuilder
    private func entry_detail(_ entry: HistoryEntry) -> some View {
        switch entry {
        case .session(let session):
            if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
                ImportedSessionDetailIOSView(session: session)
            } else {
                SessionDetailIOSView(session: session)
            }
        case .healthWorkout(let workout):
            HealthWorkoutDetailIOSView(workout: workout)
        }
    }

    // MARK: - Bandeau live (séance en cours sur la montre)

    private func live_banner(_ snapshot: LiveSessionSnapshot) -> some View {
        let title = banner_title(snapshot)
        let icon = banner_icon(snapshot)
        let tint = banner_tint(snapshot)
        return NavigationLink {
            LiveSessionView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(IWTheme.labelMedium())
                        .foregroundStyle(IWTheme.textPrimary)
                    Text("\(Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds)) · \(distance_string(snapshot.distanceMeters)) · suivi depuis l'Apple Watch")
                        .font(IWTheme.label())
                        .monospacedDigit()
                        .foregroundStyle(IWTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IWTheme.textSecondary)
            }
            .padding(IWTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        }
        .buttonStyle(IWCardPressStyle())
        // Identifiant sur le lien lui-même : le bouton XCUITest porte alors
        // exactement cet identifiant (les enfants ne le concatènent pas).
        .accessibilityIdentifier("live-banner")
    }

    private func banner_title(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "Séance en pause"
        }
        return "Séance en cours"
    }

    private func banner_icon(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "pause.circle.fill"
        }
        return "record.circle.fill"
    }

    private func banner_tint(_ snapshot: LiveSessionSnapshot) -> Color {
        if snapshot.isPaused {
            return IWTheme.metricPace
        }
        return IWTheme.metricHeartRate
    }

    // MARK: - Synthèse de la semaine (7 derniers jours)

    private var week_summary_card: some View {
        SectionCard(title: "Cette semaine", systemImage: "calendar", tint: IWTheme.metricDistance) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(week_distance_string)
                        .font(IWTheme.heroValue())
                        .foregroundStyle(IWTheme.metricDistance)
                    Text("de distance")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                    MetricCard(title: "Courses", value: "\(week_session_count)", systemImage: "figure.run", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: "Temps actif", value: Formatters.duration_string(seconds: week_active_seconds), systemImage: "timer", tint: IWTheme.accent, size: .secondary)
                }
                daily_distance_chart
            }
        }
    }

    /// Distance parcourue chaque jour sur les 7 derniers jours (jours complets).
    private var week_days: [(date: Date, meters: Double)] {
        let calendar = Calendar.current
        let today = week_start
        var result: [(date: Date, meters: Double)] = []
        for offset in 0..<7 {
            let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            var meters = 0.0
            for session in model.statistics_sessions {
                if session.startDate >= day && session.startDate < nextDay {
                    meters += session.distanceMeters
                }
            }
            result.append((day, meters))
        }
        return result
    }

    private var week_total_meters: Double {
        week_days.reduce(0.0) { total, entry in
            total + entry.meters
        }
    }

    private var week_distance_string: String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: week_total_meters)
        }
        return Formatters.distance_string(meters: week_total_meters)
    }

    private var week_start: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
    }

    private var week_session_count: Int {
        var count = 0
        for session in model.statistics_sessions {
            if session.startDate >= week_start && session.startDate <= Date() {
                count += 1
            }
        }
        return count
    }

    private var week_active_seconds: TimeInterval {
        var total: TimeInterval = 0
        for session in model.statistics_sessions {
            if session.startDate >= week_start && session.startDate <= Date() {
                total += session.activeDuration
            }
        }
        return total
    }

    /// Barres de distance par jour (7 derniers jours), jour courant en accent.
    private var daily_distance_chart: some View {
        Chart(week_days, id: \.date) { entry in
            BarMark(
                x: .value("Jour", Self.dayLabelFormatter.string(from: entry.date)),
                y: .value("Distance", entry.meters / 1000.0)
            )
            .foregroundStyle(bar_color(for: entry.date))
            .cornerRadius(4)
        }
        .selectable_category_metric_chart(week_days.map {
            ChartCategoryValue(label: Self.dayLabelFormatter.string(from: $0.date), value: $0.meters / 1000)
        }) { Formatters.number_string($0, decimals: 2) + " km" }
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
        .frame(height: 110)
    }

    private static let dayLabelFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEE"
        return formatter
    }()

    /// Couleur de la barre : jour courant en accent, autres jours estompés.
    private func bar_color(for date: Date) -> Color {
        if Calendar.current.isDateInToday(date) {
            return IWTheme.metricDistance
        }
        return IWTheme.metricDistance.opacity(0.35)
    }

    // MARK: - Dernière course

    private func last_session_card(_ session: RunningSession) -> some View {
        NavigationLink(value: HistoryEntry.session(session)) {
            VStack(alignment: .leading, spacing: IWTheme.cardPadding) {
                HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                    route_preview_or_placeholder(session)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(last_session_title(session))
                            .font(IWTheme.labelMedium())
                            .foregroundStyle(IWTheme.textPrimary)
                            .lineLimit(1)
                        Text(Self.sessionDateFormatter.string(from: session.startDate))
                            .font(IWTheme.label())
                            .foregroundStyle(IWTheme.textSecondary)
                        if session.isInterrupted {
                            Label("Séance récupérée", systemImage: "exclamationmark.triangle")
                                .font(.system(size: 11))
                                .foregroundStyle(IWTheme.metricPace)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(IWTheme.textSecondary)
                }
                // Grille équilibrée 2 × 2 (IW-UI-01-C01) : distance | durée /
                // allure | FC moyenne, en cellules plates sans fond arrondi imbriqué.
                LazyVGrid(columns: [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
                    last_session_cell("Distance", value: session_distance_string(session), systemImage: "map", tint: IWTheme.metricDistance)
                    last_session_cell("Durée", value: Formatters.duration_string(seconds: session.activeDuration), systemImage: "timer", tint: IWTheme.accent)
                    last_session_cell("Allure moy.", value: Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: model.settings.unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace)
                    last_session_cell("FC moyenne", value: bpm_string(session.avgHeartRate), systemImage: "heart.fill", tint: IWTheme.metricHeartRate)
                }
            }
            .padding(IWTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        }
        .buttonStyle(IWCardPressStyle())
    }

    /// Cellule plate du résumé (distance, durée, allure, FC) : icône teintée,
    /// libellé secondaire et valeur 22 pt — sans carte imbriquée.
    private func last_session_cell(_ title: String, value: String, systemImage: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                Text(value)
                    .font(IWTheme.secondaryValue())
                    .foregroundStyle(IWTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Titre de la dernière course : nom donné, sinon libellé générique.
    private func last_session_title(_ session: RunningSession) -> String {
        var title = "Dernière course"
        if let name = session.name {
            title = name
        }
        return title
    }

    private func session_distance_string(_ session: RunningSession) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: session.distanceMeters)
        }
        return Formatters.distance_string(meters: session.distanceMeters)
    }

    /// Miniature du tracé réel ; pastille d'icône si aucun point GPS.
    private func route_preview_or_placeholder(_ session: RunningSession) -> some View {
        Group {
            if session.gpsPoints.count >= 2 {
                RouteThumbnail(points: session.gpsPoints, size: 64, tint: IWTheme.metricDistance)
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(IWTheme.background)
                    .overlay {
                        Image(systemName: "figure.run")
                            .font(.title3)
                            .foregroundStyle(IWTheme.textSecondary)
                    }
            }
        }
        .frame(width: 64, height: 64)
    }

    private static let sessionDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()

    // MARK: - Progression (7 j / 28 j / annuelle)

    private struct ProgressBucket: Identifiable {
        let date: Date
        let label: String
        let meters: Double
        var id: Date { date }
    }

    private var progressionStart: Date {
        let calendar = Calendar.current
        switch progressionPeriod {
        case .week: return week_start
        case .month: return calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        case .year: return calendar.dateInterval(of: .year, for: Date())?.start ?? Date()
        }
    }

    private var progressionBuckets: [ProgressBucket] {
        let calendar = Calendar.current
        let component: Calendar.Component = progressionPeriod == .year ? .month : .day
        let format = DateFormatter()
        format.locale = Locale(identifier: "fr_FR")
        format.dateFormat = progressionPeriod == .year ? "MMM" : progressionPeriod == .week ? "EEE" : "d"
        var result: [ProgressBucket] = []
        var date = progressionStart
        let now = Date()
        while date <= now, let next = calendar.date(byAdding: component, value: 1, to: date) {
            let meters = model.statistics_sessions.filter { $0.startDate >= date && $0.startDate < next && $0.startDate <= now }
                .reduce(0.0) { $0 + $1.distanceMeters }
            result.append(ProgressBucket(date: date, label: format.string(from: date), meters: meters))
            date = next
        }
        return result
    }

    private var progression_card: some View {
        let buckets = progressionBuckets
        let vo2 = model.statistics_sessions.filter { $0.startDate >= progressionStart && $0.startDate <= Date() }
            .compactMap { $0.vo2maxAtDate?.valueMlPerKgMin }.filter { $0.isFinite && $0 > 0 }
        let average = vo2.isEmpty ? nil : vo2.reduce(0, +) / Double(vo2.count)
        let selected = buckets.first { $0.label == selectedBucket }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("Progression", systemImage: "chart.line.uptrend.xyaxis")
                    .font(IWTheme.sectionTitle()).foregroundStyle(IWTheme.textPrimary)
                Spacer()
                if let average {
                    Text("VO₂ moy. \(Formatters.number_string(average, decimals: 1))")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.teal)
                }
            }
            Picker("Période", selection: $progressionPeriod) {
                ForEach(ProgressionPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if let selected {
                Text("\(selected.label) · \(distance_label(selected.meters))")
                    .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IWTheme.metricDistance)
            }
            Chart {
                ForEach(buckets) { bucket in
                    BarMark(x: .value("Période", bucket.label), y: .value("Distance", bucket.meters / 1000))
                        .foregroundStyle(selectedBucket == bucket.label ? IWTheme.accent : IWTheme.metricDistance)
                        .cornerRadius(3)
                }
                if let selectedBucket {
                    RuleMark(x: .value("Sélection", selectedBucket))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartXScale(domain: buckets.map(\.label))
            .chartXSelection(value: $selectedBucket)
            .chartYAxis { AxisMarks(position: .trailing) }
            .frame(height: 145)
        }
        .padding(IWTheme.cardPadding)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        .onChange(of: progressionPeriod) { _, _ in selectedBucket = nil }
    }

    private func window_start(days: Int) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private func window_start(year: Bool) -> Date {
        let calendar = Calendar.current
        let now = Date()
        return calendar.date(from: calendar.dateComponents([.year], from: now)) ?? now
    }

    private func progression_row(_ title: String, since: Date) -> some View {
        let meters = total_meters(since: since)
        let count = session_count(since: since)
        var sessionsLabel = "\(count) séance"
        if count > 1 {
            sessionsLabel = "\(count) séances"
        }
        return HStack(spacing: IWTheme.cardSpacing) {
            Text(title)
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textPrimary)
                .frame(width: 110, alignment: .leading)
            Text(distance_label(meters))
                .font(IWTheme.secondaryValue())
                .monospacedDigit()
                .foregroundStyle(IWTheme.metricDistance)
            Spacer()
            Text(sessionsLabel)
                .font(IWTheme.label())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textSecondary)
        }
        .padding(.vertical, 8)
    }

    private func total_meters(since: Date) -> Double {
        var total = 0.0
        for session in model.statistics_sessions {
            if session.startDate >= since && session.startDate <= Date() {
                total += session.distanceMeters
            }
        }
        return total
    }

    private func session_count(since: Date) -> Int {
        var count = 0
        for session in model.statistics_sessions {
            if session.startDate >= since && session.startDate <= Date() {
                count += 1
            }
        }
        return count
    }

    private func distance_label(_ meters: Double) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: meters)
        }
        return Formatters.distance_string(meters: meters)
    }

    // MARK: - Séances récentes

    private var recent_sessions_card: some View {
        SectionCard(title: "Séances récentes", systemImage: "clock.arrow.circlepath", tint: IWTheme.accent) {
            VStack(spacing: 0) {
                ForEach(recent_sessions) { session in
                    NavigationLink(value: HistoryEntry.session(session)) {
                        recent_session_row(session)
                    }
                    .buttonStyle(IWCardPressStyle())
                    if session.id != recent_sessions.last?.id {
                        Divider()
                    }
                }
            }
            Button {
                selectedTab = 1
            } label: {
                Label("Voir tout l'historique", systemImage: "chevron.up.chevron.down")
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.accent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: IWTheme.touchTarget)
            }
            .padding(.top, IWTheme.cardSpacing)
        }
    }

    private var recent_sessions: [RunningSession] {
        Array(model.sessions.prefix(3))
    }

    private func recent_session_row(_ session: RunningSession) -> some View {
        HStack(spacing: IWTheme.cardSpacing) {
            route_preview_or_placeholder(session)
            VStack(alignment: .leading, spacing: 2) {
                Text(recent_row_title(session))
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
                    .lineLimit(1)
                Text(Self.sessionDateFormatter.string(from: session.startDate))
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(session_distance_string(session))
                    .font(IWTheme.labelMedium())
                    .monospacedDigit()
                    .foregroundStyle(IWTheme.textPrimary)
                Text(Formatters.duration_string(seconds: session.activeDuration))
                    .font(IWTheme.label())
                    .monospacedDigit()
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func recent_row_title(_ session: RunningSession) -> String {
        var title = "Séance iWorkout"
        if let name = session.name {
            title = name
        }
        return title
    }

    // MARK: - Formats locaux

    private func bpm_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) bpm"
        }
        return result
    }

    private func distance_string(_ meters: Double) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: meters)
        }
        return Formatters.distance_string(meters: meters)
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return HomeView(selectedTab: .constant(0)).environment(model)
}
#endif
