import SwiftUI
import iWorkoutShared

/// Écran activités (IW-UI-01) : cartes compactes avec miniature du parcours
/// réel, groupement par mois et filtres temporels. Conserve l'import Santé
/// et la comparaison de deux séances.
struct ActivitiesView: View {
    @Environment(PhoneAppModel.self) private var model
    /// Ouvre la première séance au lancement (mode vérification simulateur).
    let autoOpenFirstSession: Bool

    /// Filtre temporel appliqué à la liste.
    enum TimeFilter: String, CaseIterable, Identifiable {
        case week = "Semaine"
        case month = "Mois"
        case year = "Année"
        case all = "Tout"

        var id: String { rawValue }
    }

    @State private var filter: TimeFilter = .all
    @State private var path: [HistoryEntry] = []
    @State private var syncMessage: String?

    init(autoOpenFirstSession: Bool = false) {
        self.autoOpenFirstSession = autoOpenFirstSession
    }

    /// Seuil d'anticipation : la page suivante est demandée dès qu'la
    /// dernière entrée affichées est révélée.
    private static let prefetchThreshold = 1

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    filter_bar
                    ForEach(month_groups, id: \.month) { group in
                        month_header(group.month)
                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { offset, entry in
                            activity_card(entry)
                                .onAppear {
                                    reveal_activity_card(globalIndex: group.startIndex + offset)
                                }
                        }
                    }
                    if model.activities_is_loading {
                        loading_footer
                    } else if model.activities_load_failed {
                        Button("Réessayer le chargement") {
                            Task { await model.retry_activity_page() }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, IWTheme.cardPadding)
                    }
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle("Activités")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { syncMessage = await model.force_sync() }
                    } label: {
                        if model.force_sync_running { ProgressView() }
                        else { Label("Forcer la synchronisation", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .disabled(model.force_sync_running)
                    .help("Actualiser Santé et demander les séances de la montre")
                }
                comparison_toolbar
            }
            .alert("Synchronisation", isPresented: Binding(get: { syncMessage != nil }, set: { if !$0 { syncMessage = nil } })) {
                Button("OK", role: .cancel) { syncMessage = nil }
            } message: {
                Text(syncMessage ?? "")
            }
            .navigationDestination(for: HistoryEntry.self) { entry in
                entry_detail(entry)
            }
            .onAppear {
                open_first_session_if_requested()
            }
            .task {
                await model.ensure_activities_first_page()
            }
            // Un changement de filtre repart des 30 activités les plus récentes
            // (l'état chargé est conservé si l'accès Santé est indisponible).
            .onChange(of: filter) { _, _ in
                Task {
                    await model.reset_activity_pagination()
                }
            }
        }
    }

    /// Demande la page suivante quand la carte révélée fait partie des
    /// `prefetchThreshold` dernières entrées de la liste filtrée affichée.
    /// L'ajout s'effectue en fin de liste sans toucher au défilement.
    private func reveal_activity_card(globalIndex: Int) {
        let total = filtered_entries.count
        if globalIndex >= total - Self.prefetchThreshold {
            if model.has_more_activity_entries(since: filter_start) {
                Task {
                    await model.load_next_activity_page()
                }
            }
        }
    }

    /// Indicateur de chargement discret en pied de liste (visible uniquement
    /// pendant la lecture d'une page).
    private var loading_footer: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Chargement des activités…")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, IWTheme.cardPadding)
    }

    private func open_first_session_if_requested() {
        if autoOpenFirstSession {
            if let first = model.history_entries.first {
                path.append(first)
            }
        }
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

    // MARK: - Filtres temporels

    /// Filtre temporel en tête de liste (défile avec le contenu).
    private var filter_bar: some View {
        Picker("Période", selection: $filter) {
            ForEach(TimeFilter.allCases) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.segmented)
    }

    /// Import des activités Santé et comparaison de deux séances.
    @ToolbarContentBuilder
    private var comparison_toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                // Import asynchrone : les détails complets sont lus avant conversion.
                Task {
                    await model.import_health_workouts()
                }
            } label: {
                Label("Importer Santé", systemImage: "square.and.arrow.down")
            }
            .disabled(model.healthWorkouts.isEmpty)
        }
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink {
                SessionComparisonView(sessions: model.sessions)
            } label: {
                Label("Comparer", systemImage: "arrow.left.arrow.right")
            }
            .disabled(model.sessions.count < 2)
        }
    }

    // MARK: - Groupement par mois

    private struct MonthGroup: Identifiable {
        let month: Date
        var entries: [HistoryEntry]
        /// Position de la première entrée du groupe dans la liste filtrée.
        let startIndex: Int
        var id: Date { month }
    }

    /// Entrées filtrées puis regroupées par mois civil (plus récents d'abord).
    private var month_groups: [MonthGroup] {
        let filtered = filtered_entries
        var groups: [MonthGroup] = []
        let calendar = Calendar.current
        var index = 0
        for entry in filtered {
            if let last = groups.last, calendar.isDate(last.month, equalTo: entry.startDate, toGranularity: .month) {
                groups[groups.count - 1].entries.append(entry)
            } else {
                let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: entry.startDate)) ?? entry.startDate
                groups.append(MonthGroup(month: monthStart, entries: [entry], startIndex: index))
            }
            index += 1
        }
        return groups
    }

    private var filter_start: Date? {
        let calendar = Calendar.current
        let now = Date()
        switch filter {
        case .all: return nil
        case .week:
            let today = calendar.startOfDay(for: now)
            let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
            return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today)
        case .month: return calendar.dateInterval(of: .month, for: now)?.start
        case .year: return calendar.date(from: calendar.dateComponents([.year], from: now))
        }
    }

    private var filtered_entries: [HistoryEntry] {
        let entries = model.history_entries
        guard let start = filter_start else { return entries }
        return entries.filter { $0.startDate >= start }
    }

    private static let monthHeaderFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private func month_header(_ month: Date) -> some View {
        Text(Self.monthHeaderFormatter.string(from: month))
            .font(IWTheme.sectionTitle())
            .foregroundStyle(IWTheme.textPrimary)
            .padding(.top, IWTheme.cardSpacing)
    }

    // MARK: - Carte activité (IW-UI-01-C01)

    /// Composition imposée : miniature à gauche, distance en valeur de carte
    /// (IWTheme.cardValue, 20 pt semibold depuis C02), nom et date en texte
    /// secondaire, métriques lisibles, source discrète ; aucun texte tronqué
    /// (pas de lineLimit sur les libellés).
    private func activity_card(_ entry: HistoryEntry) -> some View {
        NavigationLink(value: entry) {
            VStack(alignment: .leading, spacing: 6) {
                    Text(Self.rowDateFormatter.string(from: entry.startDate))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IWTheme.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(distance_hero_string(entry))
                            .font(IWTheme.cardValue())
                            .foregroundStyle(IWTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if is_interrupted_session(entry) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 11))
                                .foregroundStyle(IWTheme.metricPace)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                    metrics_line(entry)
                    Text(source_label(entry))
                        .font(.caption)
                        .foregroundStyle(IWTheme.textSecondary)
                    ActivityRoutePreview(entry: entry, points: gps_points(entry) ?? [], activityTypeName: entry_activity_type(entry))
                }
            .padding(IWTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        }
        .buttonStyle(IWCardPressStyle())
        // Identifiant sur le lien lui-même : le bouton XCUITest porte alors
        // exactement cet identifiant (les enfants ne le concatènent pas).
        .accessibilityIdentifier("activity-card")
    }

    /// Distance en tête de carte (valeur réelle uniquement, tirets sinon).
    private func distance_hero_string(_ entry: HistoryEntry) -> String {
        var result = "—"
        if let distance = entry_distance(entry) {
            result = distance_label(distance)
        }
        return result
    }

    /// Source de l'activité, affichée discrètement en pied de carte.
    private func source_label(_ entry: HistoryEntry) -> String {
        var result = ""
        switch entry {
        case .session(let session):
            if session.sourceDevice == "watch" {
                result = "Enregistrée sur Apple Watch"
            } else if session.sourceDevice == "phone" {
                result = "Enregistrée sur iPhone"
            } else {
                result = "Enregistrée sur \(session.sourceDevice)"
            }
        case .healthWorkout(let workout):
            result = "Activité Santé · \(workout.sourceName)"
        }
        return result
    }

    /// Miniature carrée du parcours réel ; pastille d'icône sans tracé GPS.
    private func route_thumbnail(_ entry: HistoryEntry) -> some View {
        Group {
            if let points = gps_points(entry), points.count >= 2 {
                RouteThumbnail(points: points, size: 64, tint: IWTheme.metricDistance)
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(IWTheme.background)
                    .overlay {
                        Image(systemName: entry_icon(entry))
                            .font(.title3)
                            .foregroundStyle(IWTheme.textSecondary)
                    }
            }
        }
        .frame(width: 64, height: 64)
    }

    private func entry_activity_type(_ entry: HistoryEntry) -> String {
        switch entry {
        case .session(let session): return session.activityTypeName
        case .healthWorkout(let workout): return workout.activityTypeName
        }
    }

    private func gps_points(_ entry: HistoryEntry) -> [GPSSample]? {
        switch entry {
        case .session(let session):
            return session.gpsPoints
        case .healthWorkout(let workout):
            return workout.routePoints
        }
    }

    /// Ligne de métriques lisibles : durée, allure moyenne et FC moyenne
    /// (seules les valeurs réellement disponibles ; la distance est en tête
    /// de carte). Icônes teintées, valeurs en texte principal 13 pt.
    private func metrics_line(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 6) {
            Text(Formatters.duration_string(seconds: entry_duration(entry)))
            if let pace = entry_pace(entry) {
                Text("·")
                Text(Formatters.pace_string(sec_per_km: pace, unitSystem: model.settings.unitSystem))
            }
            if let heartRate = entry_heart_rate(entry) {
                Text("·")
                Text("\(Int(heartRate.rounded())) bpm")
            }
        }
        .font(.system(size: 13, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(IWTheme.textPrimary)
    }

    private func entry_heart_rate(_ entry: HistoryEntry) -> Double? {
        var result: Double?
        switch entry {
        case .session(let session):
            result = session.avgHeartRate
        case .healthWorkout(let workout):
            result = workout.avgHeartRate
        }
        return result
    }

    private func entry_distance(_ entry: HistoryEntry) -> Double? {
        var result: Double?
        switch entry {
        case .session(let session):
            if session.distanceMeters > 0 {
                result = session.distanceMeters
            }
        case .healthWorkout(let workout):
            result = workout.distanceMeters
        }
        return result
    }

    private func entry_duration(_ entry: HistoryEntry) -> TimeInterval {
        switch entry {
        case .session(let session):
            return session.activeDuration
        case .healthWorkout(let workout):
            return workout.duration
        }
    }

    private func entry_pace(_ entry: HistoryEntry) -> Double? {
        switch entry {
        case .session(let session):
            return session.avgPaceSecPerKm
        case .healthWorkout(let workout):
            return workout.avgPaceSecPerKm
        }
    }

    private func distance_label(_ meters: Double) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: meters)
        }
        return Formatters.distance_string(meters: meters)
    }

    // MARK: - Libellés

    private static let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()

    private func entry_title(_ entry: HistoryEntry) -> String {
        var title = "Activité"
        switch entry {
        case .session(let session):
            if let name = session.name {
                title = name
            } else {
                title = "Séance iWorkout"
            }
        case .healthWorkout(let workout):
            title = workout.activityTypeName
        }
        return title
    }

    private func entry_icon(_ entry: HistoryEntry) -> String {
        var icon = "figure.mixed.cardio"
        switch entry {
        case .session:
            icon = "figure.run"
        case .healthWorkout(let workout):
            icon = ActivityTypePresentation.icon(for: workout.activityTypeName)
        }
        return icon
    }

    private func is_interrupted_session(_ entry: HistoryEntry) -> Bool {
        var interrupted = false
        if case .session(let session) = entry {
            interrupted = session.isInterrupted
        }
        return interrupted
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return ActivitiesView().environment(model)
}
#endif

/// Charge le parcours Santé à la demande lorsque le résumé ne le contient pas.
private struct ActivityRoutePreview: View {
    @Environment(PhoneAppModel.self) private var model
    let entry: HistoryEntry
    let points: [GPSSample]
    let activityTypeName: String
    @State private var fetched: [GPSSample] = []

    private var healthID: String? {
        switch entry {
        case .healthWorkout(let workout): return workout.id
        case .session(let session):
            return session.sourceDevice == HealthWorkoutImporter.sourceDevice ? session.id.uuidString : nil
        }
    }

    var body: some View {
        let route = points.count >= 2 ? points : fetched
        Group {
            if route.count >= 2 {
                CompactRouteImage(points: route, splits: [], mode: .none, activityTypeName: activityTypeName)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .task(id: entry.id) {
            if points.count < 2, let healthID {
                fetched = await model.route_preview(uuid: healthID)
            }
        }
    }
}
