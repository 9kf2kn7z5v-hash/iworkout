import SwiftUI
import iWorkoutShared

/// Écran activités (IW-UI-01) : cartes compactes avec miniature du parcours
/// réel, groupement par mois, période et recherche par critères.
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
    /// Critères de recherche ; ils portent sur tout l'historique, pas seulement sur les pages chargées.
    @State private var search = ActivityFilter()
    @State private var editsSearch = false
    /// Séances avec des notes ou des photos, par clé de journal.
    @State private var noted: Set<UUID> = []
    @State private var pictured: Set<UUID> = []
    @State private var path: [HistoryEntry] = []
    @State private var syncMessage: String?
    @State private var compares = false
    /// Nombre et durée des activités de chaque mois, sur tout l'historique.
    @State private var months: [Date: MonthTotal] = [:]

    private struct MonthTotal: Sendable {
        var count = 0
        var seconds: TimeInterval = 0
        mutating func add(_ entry: HistoryEntry) { count += 1; seconds += entry.activeSeconds }
    }
    /// Sélection multiple, ouverte par un appui long. Nil hors sélection.
    @State private var selection: [String: HistoryEntry]?
    /// L'appui long vient de sélectionner cette carte : le relâcher ne doit pas la désélectionner.
    @State private var heldEntry: String?
    @State private var merging: MergeRequest?

    private struct MergeRequest: Identifiable {
        let id = UUID()
        let entries: [HistoryEntry]
    }

    init(autoOpenFirstSession: Bool = false) {
        self.autoOpenFirstSession = autoOpenFirstSession
    }

    /// Seuil d'anticipation : la page suivante est demandée dès qu'la
    /// dernière entrée affichées est révélée.
    private static let prefetchThreshold = 1

    var body: some View {
        let entries = filtered_entries, groups = Self.month_groups(entries)
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    filter_bar
                    if search.isActive { search_summary(entries.count) }
                    ForEach(groups, id: \.month) { group in
                        month_header(group)
                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { offset, entry in
                            activity_card(entry)
                                .onAppear {
                                    reveal_activity_card(globalIndex: group.startIndex + offset, total: entries.count)
                                }
                        }
                    }
                    if let indexing = model.indexing {
                        IndexingNote(done: indexing.done, total: indexing.total)
                    }
                    if groups.isEmpty {
                        empty_state
                    }
                    if search.isActive {
                        EmptyView()
                    } else if model.activities_is_loading, !groups.isEmpty {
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
            .refreshable { _ = await model.force_sync() }
            .screen_background()
            .navigationTitle(selection == nil ? "Activités" : "Sélection")
            .safeAreaInset(edge: .bottom) { if let selection { selection_bar(selection) } }
            .sensoryFeedback(.selection, trigger: selection?.count)
            .sheet(item: $merging) { request in
                MergeActivitiesView(entries: request.entries) { selection = nil }
            }
            .sheet(isPresented: $editsSearch) { ActivityFilterSheet(filter: $search, facts: in_period(model.all_entries).map(facts)) }
            .task(id: editsSearch) { await load_additions() }
            .task(id: model.all_entries.count) { months = await Self.totals(model.all_entries) }
            .toolbar {
                if selection != nil {
                    ToolbarItem(placement: .topBarTrailing) { Button("Annuler") { selection = nil }.accessibilityIdentifier("selection-cancel") }
                } else {
                    ToolbarItem(placement: .topBarTrailing) { options }
                }
            }
            .alert("Synchronisation", isPresented: Binding(get: { syncMessage != nil }, set: { if !$0 { syncMessage = nil } })) {
                Button("OK", role: .cancel) { syncMessage = nil }
            } message: {
                Text(syncMessage ?? "")
            }
            .navigationDestination(for: HistoryEntry.self) { HistoryEntryDetail(entry: $0) }
            .navigationDestination(isPresented: $compares) { SessionComparisonView() }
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

    /// Liste vide : la lecture est en cours, le filtre exclut tout, ou rien n'existe encore.
    @ViewBuilder private var empty_state: some View {
        if search.isActive {
            UnavailableNote(message: "Aucune activité ne remplit ces critères.", systemImage: "line.3.horizontal.decrease.circle", unlock: "retirer un critère ou élargir la période.")
        } else if !model.sessions_loaded || model.activities_is_loading {
            ForEach(0..<4, id: \.self) { _ in
                RowsSkeleton(rows: 3, label: "Lecture de l’historique en cours")
                    .padding(IWTheme.cardPadding)
                    .iw_card()
            }
        } else if filter != .all, !model.history_entries.isEmpty {
            UnavailableNote(message: "Aucune activité sur cette période.", systemImage: "calendar", unlock: "choisir « Tout » pour revoir les plus anciennes.")
        } else if !model.activities_load_failed {
            UnavailableNote(message: "Aucune activité pour le moment.", systemImage: "figure.run",
                            unlock: "enregistrer une séance avec la montre, ou autoriser iWorkout à lire tes entraînements dans l’app Santé.")
        }
    }

    /// Demande la page suivante quand la carte révélée fait partie des
    /// `prefetchThreshold` dernières entrées de la liste filtrée affichée.
    /// L'ajout s'effectue en fin de liste sans toucher au défilement.
    private func reveal_activity_card(globalIndex: Int, total: Int) {
        guard !search.isActive else { return }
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

    // MARK: - Filtres temporels

    /// Période et recherche, en tête de liste (défilent avec le contenu).
    private var filter_bar: some View {
        HStack(spacing: 10) {
            Picker("Période", selection: $filter) {
                ForEach(TimeFilter.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            Button { editsSearch = true } label: {
                Label(search.isActive ? "\(search.count)" : "Filtrer", systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(search.isActive ? IWTheme.onAccent : IWTheme.accent)
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(search.isActive ? AnyShapeStyle(IWTheme.accent) : AnyShapeStyle(IWTheme.surface), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(search.isActive ? "Filtrer, \(search.count) critères actifs" : "Filtrer")
            .accessibilityIdentifier("activity-filter")
        }
    }

    private func search_summary(_ count: Int) -> some View {
        HStack {
            Text("\(count) activité\(count > 1 ? "s" : "") · \(search.count) critère\(search.count > 1 ? "s" : "")")
                .font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                .accessibilityIdentifier("activity-filter-count")
            Spacer()
            Button("Effacer") { search = ActivityFilter() }.font(.subheadline.weight(.semibold)).tint(IWTheme.accent)
        }
    }

    private func facts(_ entry: HistoryEntry) -> ActivityFacts {
        var value = ActivityFacts(entry, conditions: model.conditions.conditions(entry), place: model.conditions.place(entry))
        value.isFavorite = model.is_favorite(entry)
        value.shoes = model.gear.locker.gear(.shoes, key: entry.journalKey, activity: entry.activityTypeName, on: entry.startDate)?.id
        if let key = entry.journalKey {
            value.hasNotes = noted.contains(key)
            value.hasPhoto = pictured.contains(key)
        }
        return value
    }

    private func load_additions() async {
        pictured = await SessionPhotoStore.shared.sessions()
        if let journal = try? await SessionJournalStore.shared.load() {
            noted = Set(journal.entries.filter { !$0.value.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys)
        }
    }

    /// Actions sur la liste, en toutes lettres.
    private var options: some View {
        Menu {
            Button("Comparer des séances", systemImage: "arrow.left.arrow.right") { compares = true }
                .disabled(model.digests.digests.count < 2)
            Button("Fusionner des activités", systemImage: "arrow.triangle.merge") { selection = [:] }
                .disabled(model.history_entries.count < 2)
            Divider()
            Button("Synchroniser avec Santé et la montre", systemImage: "arrow.triangle.2.circlepath") {
                Task { syncMessage = await model.force_sync() }
            }
            .disabled(model.force_sync_running)
        } label: {
            if model.force_sync_running { ProgressView() } else { Label("Plus d’actions", systemImage: "ellipsis.circle") }
        }
        .accessibilityIdentifier("activity-options")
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
    private static func month_groups(_ filtered: [HistoryEntry]) -> [MonthGroup] {
        var groups: [MonthGroup] = []
        let calendar = Calendar.current
        var index = 0, month: DateInterval?
        for entry in filtered {
            // Le calendrier n'est consulté qu'au changement de mois, pas pour chaque activité.
            if let month, entry.startDate >= month.start, entry.startDate < month.end {
                groups[groups.count - 1].entries.append(entry)
            } else {
                month = calendar.dateInterval(of: .month, for: entry.startDate)
                let monthStart = month?.start ?? entry.startDate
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
        guard search.isActive else { return in_period(model.history_entries) }
        return in_period(model.all_entries).filter { search.matches(facts($0)) }
    }

    /// Le début de la période est calculé une fois, pas pour chaque activité.
    private func in_period(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        guard let start = filter_start else { return entries }
        return entries.filter { $0.startDate >= start }
    }

    private static let monthHeaderFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private func month_header(_ group: MonthGroup) -> some View {
        let name = Self.monthHeaderFormatter.string(from: group.month)
        // Une semaine ou une recherche ne montre qu'une partie du mois : on compte ce qui est affiché.
        let partial = search.isActive || filter == .week
        let total = partial ? group.entries.reduce(into: MonthTotal()) { $0.add($1) } : months[group.month]
        return VStack(alignment: .leading, spacing: 2) {
            Text(name.prefix(1).uppercased() + name.dropFirst())
                .font(IWTheme.sectionTitle())
                .foregroundStyle(IWTheme.textPrimary)
            if let total {
                Text("\(total.count) activité\(total.count > 1 ? "s" : "") · \(Formatters.short_hours(total.seconds / 3_600))")
                    .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private static func totals(_ entries: [HistoryEntry]) async -> [Date: MonthTotal] {
        await Task.detached(priority: .utility) {
            let calendar = Calendar.current
            var result: [Date: MonthTotal] = [:]
            for entry in entries {
                let month = calendar.date(from: calendar.dateComponents([.year, .month], from: entry.startDate)) ?? entry.startDate
                result[month, default: MonthTotal()].add(entry)
            }
            return result
        }.value
    }

    // MARK: - Carte activité (IW-UI-01-C01)

    /// Sport, distance, mesures, parcours et conditions.
    private func activity_card(_ entry: HistoryEntry) -> some View {
        let chosen = selection?[entry.id] != nil
        return Button { tap(entry) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text(Formatters.session_date(entry.startDate)).foregroundStyle(IWTheme.textSecondary)
                } icon: {
                    Image(systemName: ActivityTypePresentation.icon(for: entry.activityTypeName)).foregroundStyle(IWTheme.accent)
                        .accessibilityLabel(entry.activityTypeName)
                }
                .font(.footnote.weight(.medium))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(distance_hero_string(entry)).font(IWTheme.cardValue()).foregroundStyle(IWTheme.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if entry.distanceMeters != nil, !SessionDigest.is_run(entry.activityTypeName) {
                        Text(entry.activityTypeName).font(.subheadline).foregroundStyle(IWTheme.textSecondary).lineLimit(1)
                    }
                    if is_interrupted_session(entry) {
                        Image(systemName: "exclamationmark.triangle").font(.caption2).foregroundStyle(IWTheme.metricPace)
                            .accessibilityLabel("Séance récupérée après une interruption")
                    }
                }
                metrics_line(entry)
                ActivityRoutePreview(entry: entry)
            }
            .padding(IWTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .iw_card()
            .overlay { if chosen { RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius).strokeBorder(IWTheme.accent, lineWidth: 3) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(IWCardPressStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in hold(entry) })
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityAction(named: "Sélectionner pour fusionner") { hold(entry) }
        // Identifiant sur le lien lui-même : le bouton XCUITest porte alors
        // exactement cet identifiant (les enfants ne le concatènent pas).
        .accessibilityIdentifier("activity-card")
        .overlay(alignment: .topTrailing) {
            if selection == nil { FavoriteButton(entry: entry).padding(4) }
            else {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(chosen ? IWTheme.accent : IWTheme.textSecondary)
                    .padding(12).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    // MARK: - Sélection et fusion

    private func tap(_ entry: HistoryEntry) {
        if heldEntry == entry.id { heldEntry = nil; return }
        heldEntry = nil
        guard selection != nil else { path.append(entry); return }
        if selection?[entry.id] == nil { selection?[entry.id] = entry } else { selection?[entry.id] = nil }
    }

    private func hold(_ entry: HistoryEntry) {
        guard selection?[entry.id] == nil else { return }
        heldEntry = entry.id
        if selection == nil { selection = [entry.id: entry] } else { selection?[entry.id] = entry }
        // Un doigt qui glisse avant de se lever n'envoie pas de toucher : la carte ne reste pas bloquée.
        Task {
            try? await Task.sleep(for: .seconds(1))
            if heldEntry == entry.id { heldEntry = nil }
        }
    }

    private func selection_bar(_ chosen: [String: HistoryEntry]) -> some View {
        let sports = Set(chosen.values.map { SportVolume.family($0.activityTypeName) })
        let hint = chosen.isEmpty ? "Touche les activités à réunir." : chosen.count < 2 ? "Touche les autres activités à réunir." : sports.count > 1 ? "Choisis des activités du même sport." : nil
        return VStack(spacing: 8) {
            Text(hint ?? "\(chosen.count) activités sélectionnées").font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            Button { merging = MergeRequest(entries: chosen.values.sorted { $0.startDate < $1.startDate }) } label: {
                Label("Fusionner", systemImage: "arrow.triangle.merge").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .iw_prominent().disabled(hint != nil).accessibilityIdentifier("selection-merge")
        }
        .padding(.horizontal, IWTheme.marginH).padding(.vertical, 12)
        .background(.bar)
    }

    /// Distance en tête de carte ; le type d'activité quand il n'y en a pas.
    private func distance_hero_string(_ entry: HistoryEntry) -> String {
        entry.distanceMeters.map { Formatters.distance_string(meters: $0, unitSystem: model.settings.unitSystem) } ?? entry.activityTypeName
    }

    /// Ligne de métriques lisibles : durée, allure moyenne et FC moyenne
    /// (seules les valeurs réellement disponibles ; la distance est en tête
    /// de carte). Icônes teintées, valeurs en texte principal 13 pt.
    private func metrics_line(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 6) {
            Text(Formatters.duration_string(seconds: entry.activeSeconds))
            if let pace = entry.paceSecPerKm {
                Text("·")
                Text(Formatters.pace_string(sec_per_km: pace, unitSystem: model.settings.unitSystem))
            }
            if let heartRate = entry.meanHeartRate {
                Text("·")
                Text("\(Int(heartRate.rounded())) bpm")
            }
        }
        .font(IWTheme.labelMedium())
        .monospacedDigit()
        .foregroundStyle(IWTheme.textPrimary)
    }

    // MARK: - Libellés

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

/// Étoile d'une séance, sur une carte ou dans la barre de la fiche.
struct FavoriteButton: View {
    @Environment(PhoneAppModel.self) private var model
    let entry: HistoryEntry

    var body: some View {
        let active = model.is_favorite(entry)
        Button { model.toggle_favorite(entry) } label: {
            Image(systemName: active ? "star.fill" : "star")
                .font(.callout)
                .foregroundStyle(active ? Color.yellow : IWTheme.textSecondary)
                .frame(minWidth: IWTheme.touchTarget, minHeight: IWTheme.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: active)
        .accessibilityLabel(active ? "Retirer des favoris" : "Ajouter aux favoris")
        .accessibilityIdentifier("favorite-toggle")
    }
}

/// Carte du parcours et météo. Le cadre existe dès le départ : c'est lui qui porte la lecture,
/// une vue vide ne la déclencherait pas.
private struct ActivityRoutePreview: View {
    private enum Route { case loading, none, ready(RouteGeometry) }

    @Environment(PhoneAppModel.self) private var model
    let entry: HistoryEntry
    @State private var route: Route = .loading

    private var may_have_route: Bool {
        if entry.routeShape != nil { return true }
        return entry.healthID != nil && entry.distanceMeters != nil
    }

    var body: some View {
        let conditions = model.conditions.conditions(entry)
        VStack(alignment: .leading, spacing: 8) {
            switch route {
            case .ready(let geometry):
                RouteImage(geometry: geometry)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if let conditions { ConditionBadges(conditions: conditions).padding(8) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Carte du parcours")
            case .loading where may_have_route:
                RoundedRectangle(cornerRadius: 12).fill(IWTheme.separator.opacity(0.4)).frame(height: 150).accessibilityHidden(true)
            default:
                if let conditions { ConditionBadges(conditions: conditions) } else { Color.clear.frame(height: 0) }
            }
        }
        .task(id: entry.id) {
            var shape = entry.routeShape
            if shape == nil, let id = entry.healthID { shape = await model.route_shape(uuid: id) }
            guard !Task.isCancelled else { return }
            guard let geometry = RouteGeometry(shape: shape) else { route = .none; return }
            route = .ready(geometry)
            // Une carte qui ne fait que passer pendant le défilement ne demande rien.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !LaunchArguments.is_demo_mode else { return }
            await model.conditions.complete_visible(entry, shape: shape)
        }
    }
}

/// Fiche d'une entrée de l'historique, quelle que soit son origine.
struct HistoryEntryDetail: View {
    @Environment(PhoneAppModel.self) private var model
    let entry: HistoryEntry

    var body: some View {
        switch entry {
        case .session(let session):
            SessionDetailIOSView(session: session)
        case .healthWorkout(let workout):
            SessionDetailIOSView(workout: workout, zones: model.settings.heartRateZones)
        }
    }
}
