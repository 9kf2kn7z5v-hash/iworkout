import SwiftUI
import Charts
import iWorkoutShared

/// Écran d'accueil : progression, séances récentes et bandeau live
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

        var summaryTitle: String {
            switch self {
            case .week: return "Cette semaine"
            case .month: return "Ce mois-ci"
            case .year: return "Cette année"
            }
        }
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
                    Text("\(Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds)) · \(distance_label(snapshot.distanceMeters)) · suivi depuis l'Apple Watch")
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

    private var week_start: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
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

    private static let progressionFormatters: [ProgressionPeriod: DateFormatter] = {
        var result: [ProgressionPeriod: DateFormatter] = [:]
        for period in ProgressionPeriod.allCases {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "fr_FR")
            formatter.dateFormat = period == .year ? "MMM" : period == .week ? "EEE" : "d"
            result[period] = formatter
        }
        return result
    }()

    private func progressionBuckets(sessions: [RunningSession], start: Date, now: Date) -> [ProgressBucket] {
        let calendar = Calendar.current
        let component: Calendar.Component = progressionPeriod == .year ? .month : .day
        let format = Self.progressionFormatters[progressionPeriod]
        var distanceByPeriod: [Date: Double] = [:]
        for session in sessions where session.startDate >= start && session.startDate <= now {
            if let date = calendar.dateInterval(of: component, for: session.startDate)?.start {
                distanceByPeriod[date, default: 0] += session.distanceMeters
            }
        }
        var result: [ProgressBucket] = []
        var date = start
        while date <= now, let next = calendar.date(byAdding: component, value: 1, to: date) {
            result.append(ProgressBucket(date: date, label: format?.string(from: date) ?? "", meters: distanceByPeriod[date] ?? 0))
            date = next
        }
        return result
    }

    private var progression_card: some View {
        let now = Date()
        let start = progressionStart
        let buckets = progressionBuckets(sessions: model.statistics_sessions, start: start, now: now)
        // statistics_sessions contient les courses dédupliquées de toutes les sources.
        let runs = model.statistics_sessions.filter { $0.startDate >= start && $0.startDate <= now }
        let distance = runs.reduce(0.0) { $0 + $1.distanceMeters }
        let duration = runs.reduce(0.0) { $0 + $1.activeDuration }
        let vo2 = runs.compactMap { $0.vo2maxAtDate?.valueMlPerKgMin }.filter { $0.isFinite && $0 > 0 }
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
            VStack(alignment: .leading, spacing: 8) {
                Text(progressionPeriod.summaryTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IWTheme.textSecondary)
                Text(distance_label(distance))
                    .font(IWTheme.heroValue())
                    .foregroundStyle(IWTheme.metricDistance)
                    .monospacedDigit()
                HStack(spacing: IWTheme.cardSpacing) {
                    MetricCard(title: "Courses", value: "\(runs.count)", systemImage: "figure.run", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: "Temps de course", value: Formatters.duration_string(seconds: duration), systemImage: "timer", tint: IWTheme.accent, size: .secondary)
                }
            }
            Picker("Période", selection: $progressionPeriod) {
                ForEach(ProgressionPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            ZStack(alignment: .leading) {
                Text("Sélection")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .hidden()
                    .accessibilityHidden(true)
                if let selected {
                    Text("\(selected.label) · \(distance_label(selected.meters))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(IWTheme.metricDistance)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                Text(distance_label(session.distanceMeters))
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

}
