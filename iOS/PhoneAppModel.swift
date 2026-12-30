import Foundation
import Observation
import UIKit
import iWorkoutShared

/// État de l'application compagnon : séances synchronisées, paramètres
/// (source de vérité sur l'iPhone) et dernier VO2max HealthKit.
///
/// Les séances y sont des RÉSUMÉS (totaux et silhouette du parcours). Leurs séries ne
/// sont lues qu'à l'ouverture d'une fiche ou pour en calculer l'empreinte.
@MainActor
@Observable
public final class PhoneAppModel: Observable {

    private(set) var sessions: [RunningSession] = []
    /// Faux tant que l'historique enregistré n'a pas été lu une première fois.
    private(set) var sessions_loaded = false
    /// Première préparation de l'index : séances décodées / séances à décoder.
    private(set) var indexing: (done: Int, total: Int)?
    /// Empreintes des séances : records, charge, tendances et observations.
    let digests: DigestCenter
    private(set) var statistics_sessions: [RunningSession] = []
    private(set) var statistics_revision = 0
    private(set) var statistics_catalog_loaded = false
    private(set) var statistics_catalog_failed = false
    private var runningSummaries: [HealthWorkout] = []
    private var otherSummaries: [HealthWorkout] = []
    private var lastStatisticsRefresh: Date?
    private var statistics_loading = false
    private(set) var settings: AppSettings
    /// Dernière mesure réelle de VO2max en mL/(kg·min) (nil = non disponible).
    private(set) var vo2maxMlPerKgMin: Double?
    /// Âge déclaré dans l'app Santé (nil = indisponible), base du calcul des zones.
    private(set) var healthAgeYears: Int?
    /// Sexe lu dans Santé ; nil s'il n'y est pas ou si l'accès est refusé.
    private(set) var healthSex: TrimpCalculator.Gender?
    private(set) var zoneRecalculationMessage: String?
    /// Activités importées de l'app Santé (sources autres que cette application),
    /// accumulées page par page par la pagination de l'onglet Activités.
    private(set) var healthWorkouts: [HealthWorkout] = []
    /// Vrai s'il peut exister des activités Santé plus anciennes au-delà des pages chargées.
    private(set) var activities_has_more: Bool = false
    /// Vrai pendant la lecture d'une page (les requêtes concurrentes sont ignorées).
    private(set) var activities_is_loading: Bool = false
    private(set) var activities_load_failed: Bool = false
    /// Instantané live de la séance en cours sur la montre (~5 s ; nil si aucune séance).
    private(set) var liveSnapshot: LiveSessionSnapshot?
    /// Positions reçues pendant la séance suivie. Une coupure ouvre un nouveau morceau : rien n'est relié au hasard.
    private(set) var liveTrail: [[LiveSessionSnapshot]] = []

    /// Taille d'une page d'activités Santé (30 par requête HealthKit).
    private static let activityPageLimit = 30
    private var activities_visible_limit = 30
    /// Première page appliquée (ou fixture démo injectée).
    private var activities_initialized = false
    /// Borne de la page suivante : activité la plus ancienne déjà chargée.
    private var activities_cursor: Date?
    /// Identifiants (UUID HealthKit) des activités déjà chargées : dédoublonnage entre pages.
    private var activities_loaded_ids: Set<String> = []
    /// Génération de la pagination : une réinitialisation invalide les lectures en vol.
    private var activities_generation = 0
    @ObservationIgnored private let workoutCache = WorkoutDetailCache()
    @ObservationIgnored private let routeShapes = RouteShapeStore()
    @ObservationIgnored private var routeTasks: [String: Task<RouteShape?, Never>] = [:]
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var reloadRequested = false
    @ObservationIgnored private var maintenanceTask: Task<Void, Never>?

    /// Silhouette du parcours d'une activité Santé, lue une seule fois puis conservée.
    /// Vide si l'activité n'a pas de parcours, nil si la lecture a échoué.
    func route_shape(uuid: String) async -> RouteShape? {
        if let known = await routeShapes.shape(id: uuid) { return known }
        if let task = routeTasks[uuid] { return await task.value }
        let task = Task { [activityReader, routeShapes] in
            guard let shape = await activityReader.fetch_route_shape(uuid: uuid) else { return RouteShape?.none }
            await routeShapes.set(shape, id: uuid)
            return shape
        }
        routeTasks[uuid] = task
        let shape = await task.value
        routeTasks[uuid] = nil
        return shape
    }

    /// Entrées unifiées de l'historique (séances iWorkout + activités Santé), plus
    /// récentes d'abord. Recalculées quand leurs sources changent, pas à chaque affichage.
    @ObservationIgnored private var eligible_history_entries: [HistoryEntry] = []
    private(set) var history_entries: [HistoryEntry] = []
    /// Tout l'historique, sans pagination : recherche et conditions.
    private(set) var all_entries: [HistoryEntry] = []

    private func rebuild_history() {
        eligible_history_entries = ActivityPagination.eligible_entries(
            HistoryEntry.merge_and_sort(sessions: sessions, workouts: merges.visible(healthWorkouts).filter { !deleted.contains(health: $0) }),
            cursor: activities_cursor, hasRemoteMore: activities_has_more
        )
        let visible = Array(eligible_history_entries.prefix(activities_visible_limit))
        if visible != history_entries { history_entries = visible }
    }

    // MARK: - Favoris

    private(set) var favorites = FavoriteList()
    @ObservationIgnored private let favoriteStore = FavoriteStore()
    var favorite_entries: [HistoryEntry] { favorites.entries(in: all_entries.isEmpty ? history_entries : all_entries)
        .filter { entry in entry.sessionID.map { !removed.contains($0) } ?? true } }

    func is_favorite(_ entry: HistoryEntry) -> Bool { favorites.contains(entry) }

    func toggle_favorite(_ entry: HistoryEntry) {
        var list = favorites
        list.toggle(entry)
        // La liste affichée ne change que si elle est bien enregistrée.
        guard (try? favoriteStore.save(list)) != nil else { return }
        favorites = list
    }

    // MARK: - Séances supprimées de Santé

    /// Séances masquées parce que leur original n'est plus dans Santé. Leurs fichiers sont conservés.
    private(set) var removed: Set<UUID> = []
    /// Contenu de Santé à la dernière lecture réussie ; nil tant qu'elle n'a pas eu lieu.
    @ObservationIgnored private var healthContent: (ids: Set<UUID>, isReadable: Bool)?
    private static let removedKey = "sessionsRemovedFromHealth"

    // MARK: - Suppression d'une séance

    /// Séances effacées par l'utilisateur, avec l'identifiant de leur copie dans Santé.
    private(set) var deleted: Set<UUID> = []

    /// Une séance créée par iWorkout : ni une activité lue dans Santé, ni une réunion (qui se sépare).
    func can_delete(_ session: RunningSession) -> Bool {
        session.sourceDevice != HealthWorkoutImporter.sourceDevice && merges.item(session.id) == nil && store.contains(id: session.id)
    }

    /// Efface la séance de l'iPhone, de la montre et de Santé, donc de Forme.
    /// Faux si sa copie dans Santé n'a pas encore pu être effacée : l'app réessaie ensuite toute seule.
    @discardableResult
    func delete_session(_ session: RunningSession) async throws -> Bool {
        let store = self.store
        try await Task.detached(priority: .userInitiated) { try store.erase(session) }.value
        deleted = store.deleted_ids()
        let entry = HistoryEntry.session(session)
        if is_favorite(entry) { toggle_favorite(entry) }
        SessionAnalysisStore().delete(sessionID: session.id)
        try? await strength.save(nil, for: session)
        for photo in await SessionPhotoStore.shared.photos(SessionJournal.key(session)) { try? await SessionPhotoStore.shared.remove(photo) }
        var erased = true
        if let copy = session.healthKitUUID.flatMap(UUID.init(uuidString:)), !LaunchArguments.is_demo_mode {
            erased = await HealthSessionDeleter.shared.erase([copy])[copy] == .erased
        }
        sync.request_deletion([session.id])
        await reload_sessions()
        return erased
    }

    /// Copies de séances déjà supprimées d'iWorkout, mais encore dans Santé.
    private(set) var health_leftovers: [UUID] = []

    func find_health_leftovers() async {
        guard !LaunchArguments.is_demo_mode else { return }
        health_leftovers = await HealthSessionDeleter.shared.present(deleted)
    }

    func erase_health_leftovers() async {
        await HealthSessionDeleter.shared.erase(health_leftovers)
        sync.request_deletion([])
        await find_health_leftovers()
    }

    // MARK: - Fusion d'activités

    private(set) var merges = MergedActivities()
    @ObservationIgnored private let mergeStore = MergedActivityStore()

    /// Prépare la réunion d'activités du même sport, sans rien enregistrer.
    func prepare_merge(_ entries: [HistoryEntry], preserveGaps: Bool) async throws -> ActivityEdit {
        var sources: [RunningSession] = []
        for entry in entries.sorted(by: { $0.startDate < $1.startDate }) {
            switch entry {
            case .session(let summary):
                guard let full = await full_session(summary) else { throw MergeFailure.unreadable }
                sources.append(full)
            case .healthWorkout(let workout):
                guard let reading = try? await read_health_workout(workout.id), reading.failed.isEmpty, reading.isComplete else { throw MergeFailure.unreadable }
                let zones = settings.heartRateZones
                let session = await Task.detached(priority: .userInitiated) { HealthWorkoutImporter.session(from: reading.workout, zones: zones) }.value
                guard let session else { throw MergeFailure.unreadable }
                sources.append(session)
            }
            try Task.checkCancellation()
        }
        guard sources.count >= 2 else { throw ActivityEditor.Failure.empty }
        // « Course » de Santé et « Course à pied » d'iWorkout sont le même sport.
        for index in sources.indices where SportVolume.family(sources[index].activityTypeName) == SportVolume.family(sources[0].activityTypeName) {
            sources[index].activityTypeName = sources[0].activityTypeName
        }
        let all = sources
        return try await Task.detached(priority: .userInitiated) {
            guard var edit = try ActivityEditor.apply(.merge(Array(all.dropFirst()), preserveGaps: preserveGaps), to: all[0]).first else { throw ActivityEditor.Failure.empty }
            edit.session.dataSource = MergedActivities.dataSource
            return edit
        }.value
    }

    enum MergeFailure: LocalizedError {
        case unreadable
        var errorDescription: String? { tr("Une des activités n’a pas pu être lue en entier. Déverrouille l’iPhone puis réessaie.") }
    }

    /// Enregistre la séance réunie, puis masque les originales. Elles restent intactes.
    func save_merge(_ edit: ActivityEdit, entries: [HistoryEntry]) async throws {
        let store = self.store, session = edit.session
        try await Task.detached(priority: .userInitiated) { try store.save(session) }.value
        var list = merges
        list.add(MergedActivity(id: session.id, entries: entries))
        do { try mergeStore.save(list) } catch {
            store.delete(id: session.id)
            throw error
        }
        merges = list
        await reload_sessions()
    }

    /// Sépare à nouveau : les originales réapparaissent, la version réunie disparaît.
    func undo_merge(_ id: UUID) async throws {
        var list = merges
        list.remove(id)
        try mergeStore.save(list)
        merges = list
        store.delete(id: id)
        await reload_sessions()
    }

    public func has_more_activity_entries(since: Date?) -> Bool {
        let eligible = eligible_history_entries
        let matchingCount = eligible.filter { entry in since.map { entry.startDate >= $0 } ?? true }.count
        if matchingCount > activities_visible_limit { return true }
        if !activities_has_more || activities_load_failed { return false }
        if let since, let cursor = activities_cursor, cursor < since { return false }
        return true
    }

    private let store: SessionStore
    private let sync: SyncCoordinator

    func selectCourse(_ course: CoursePlan?) throws -> Bool {
        let state = ActiveCourse(course)
        try CourseStorage.setActive(state)
        NotificationCenter.default.post(name: Notification.Name(ActiveCourse.key), object: nil)
        return try sync.queueCourse(state)
    }
    private let healthKitReader: HealthKitReader
    private let activityReader: HealthKitActivityReader
    private let analysisService: SessionAnalysisService
    private let recoveryService: RecoveryService
    @ObservationIgnored private let wellnessService = WellnessService()
    @ObservationIgnored private var wellnessRead: Date?
    @ObservationIgnored private var wellnessTurn = 0
    /// Dernier poids lu dans Santé, pour les W/kg.
    private(set) var bodyMassKg: Double?

    public init() {
        let store = SessionStore()
        self.store = store
        var settings = Self.load_settings() ?? AppSettings()
        // Choix fait avant que la montre n'affiche le mannequin : il lui est transmis avec les réglages.
        if settings.mannequin == nil { settings.mannequin = UserDefaults.standard.string(forKey: Mannequin.key) }
        self.settings = settings
        AppLanguage.apply(LaunchArguments.language ?? settings.language, persists: !LaunchArguments.is_demo_mode)
        DayWidgetFeed.use(language: settings.language)
        self.healthKitReader = HealthKitReader()
        let reader = HealthKitActivityReader()
        self.activityReader = reader
        self.favorites = favoriteStore.load()
        self.merges = mergeStore.load()
        self.deleted = store.deleted_ids()
        self.digests = DigestCenter(sessions: store, reader: reader)
        self.conditions = ConditionsCenter(store: store)
        self.removed = Set((UserDefaults.standard.stringArray(forKey: Self.removedKey) ?? []).compactMap(UUID.init(uuidString:)))
        self.sync = SyncCoordinator(store: store)
        let analysis = SessionAnalysisService()
        self.analysisService = analysis
        self.recoveryService = RecoveryService(analyses: analysis)
        // Objectif entièrement initialisé : les fournisseurs capturent désormais `self` légalement.
        digests.use(settings)
        digests.onHeartProfile = { [weak self] in self?.apply($0) }
        wire_sync()
        sync.set_settings_provider { [weak self] in
            self?.settings ?? AppSettings()
        }
        schedule_reload(seedingDemo: true)
        journalObserver = NotificationCenter.default.addObserver(forName: Notification.Name("iWorkoutJournalUpdated"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh_sessions() }
        }
    }

    @ObservationIgnored private var journalObserver: (any NSObjectProtocol)?

    /// Ouvre la liaison dès le lancement, même en arrière-plan : une séance envoyée par la montre
    /// est alors enregistrée sans attendre l'ouverture de l'app.
    func connect_watch() { sync.start() }

    /// Active la synchronisation, charge le VO2max, les activités Santé et applique
    /// les zones calculées depuis l'âge Santé si les zones sont encore par défaut.
    /// Les activités Santé sont ensuite importées comme séances iWorkout complètes
    /// (idempotent) : c'est ce qui alimente les statistiques et le détail d'analyse
    /// des courses enregistrées par d'autres sources.
    public func start_sync() {
        sync.start()
        guard maintenanceTask == nil else { return }
        // La nuit et la forme du jour n'attendent pas la lecture de l'historique.
        Task { await SleepCenter.shared.refresh() }
        Task { await refresh_wellness() }
        maintenanceTask = Task(priority: .utility) {
            await reload_sessions()
            await name_listens()
            if !LaunchArguments.is_demo_mode { await HealthSessionDeleter.shared.flush() }
            await refresh_vo2max()
            await refresh_health_workouts()
            await refresh_statistics_catalog()
            // Premier lancement : l'accès à Santé vient seulement d'être accordé.
            await refresh_wellness()
            await SleepCenter.shared.refresh()
            HealthUpdates.shared.start(self)
            if !UserDefaults.standard.bool(forKey: "appleHeartRateZonesAppliedV1") {
                await recalculate_zones_from_health()
            }
            await import_health_workouts()
            await backfill_imported_sessions()
            await backfill_recovery()
            await backfill_vo2max()
        }
    }

    /// Santé vient de recevoir des mesures. App fermée, elles seront relues à l'ouverture.
    func health_changed(workouts: Bool, rest: Bool, visible: Bool) async {
        if rest { wellnessRead = .distantPast; SleepCenter.shared.expire() }
        if workouts { lastStatisticsRefresh = nil }
        guard visible else { return }
        if rest {
            async let night: Void = SleepCenter.shared.refresh(force: true)
            await refresh_wellness(after: 0)
            await night
        }
        if workouts { await refresh_statistics_catalog() }
    }

    /// Nuits et mesures de repos : dernière lecture aussitôt, puis relecture si elle date de plus de `age` secondes.
    func refresh_wellness(after age: TimeInterval = 1_200) async {
        if wellnessRead == nil {
            let stored = await wellnessService.stored()
            if !stored.isEmpty { digests.use(stored) }
        }
        if let wellnessRead, Date().timeIntervalSince(wellnessRead) < age { return }
        wellnessRead = Date()
        wellnessTurn += 1
        let turn = wellnessTurn, days = await wellnessService.read()
        // Une lecture plus récente est partie entre-temps : elle seule compte.
        guard turn == wellnessTurn else { return }
        if let days { digests.use(days) } else { wellnessRead = .distantPast }
        await refresh_profile()
        if !LaunchArguments.is_demo_mode { bodyMassKg = await HealthKitRecoveryReader().latest_body_mass_kg() ?? bodyMassKg }
    }

    /// Âge de Santé, sinon celui de l'année saisie dans l'app.
    var ageYears: Int? {
        healthAgeYears ?? settings.birthYear.map { max(0, Calendar(identifier: .gregorian).component(.year, from: Date()) - $0) }
    }

    /// Sexe et âge de Santé. Le sexe rejoint les réglages : la charge et la montre s'en servent.
    func refresh_profile(asking: Bool = false) async {
        if !LaunchArguments.is_demo_mode {
            if asking { try? await HealthKitAuthorization.request_access() }
            if let birthDate = await healthKitReader.fetch_date_of_birth() {
                let years = Self.age_in_years(from: birthDate)
                if healthAgeYears != years { healthAgeYears = years }
            }
            let sex = await healthKitReader.fetch_sex()
            if healthSex != sex { healthSex = sex }
            if let sex, settings.trimpGender != sex {
                var updated = settings
                updated.trimpGender = sex
                save_settings(updated)
            }
        }
        if let ageYears { digests.use(ageYears: ageYears) }
    }

    /// Retour au premier plan : reprend l'analyse de l'historique si elle a été interrompue
    /// et relit le catalogue Santé (au plus toutes les 15 secondes) : une activité supprimée dans Forme disparaît aussitôt.
    func resume() {
        digests.resume()
        guard maintenanceTask != nil, !LaunchArguments.is_demo_mode else { return }
        HealthUpdates.shared.start(self)
        sync.refresh()
        Task { await refresh_wellness(after: 60) }
        Task(priority: .utility) {
            await HealthSessionDeleter.shared.flush()
            await refresh_statistics_catalog()
            await name_listens()
        }
        Task { await SleepCenter.shared.refresh() }
    }

    // MARK: - Lecture des séances enregistrées

    /// Relit l'index des séances hors de l'interface. Plusieurs demandes rapprochées
    /// n'entraînent qu'une lecture.
    public func refresh_sessions() { schedule_reload() }

    /// Même lecture, en attendant qu'elle soit appliquée.
    func reload_sessions() async { await schedule_reload().value }

    @discardableResult
    private func schedule_reload(seedingDemo: Bool = false) -> Task<Void, Never> {
        reloadRequested = true
        if let reloadTask { return reloadTask }
        let task = Task { @MainActor [weak self] in
            #if DEBUG
            // Mode vérification : semis du jeu de séances de test (jamais en
            // production ; le code des fixtures n'existe que dans les builds Debug).
            if seedingDemo, LaunchArguments.is_demo_mode, let store = self?.store {
                let seed = LaunchArguments.demo_sessions_seed(), history = LaunchArguments.demo_sessions_history()
                await Task.detached(priority: .userInitiated) {
                    DemoSessionSeeder.seed_if_requested(demoMode: true, sessionsSeed: seed, history: history, store: store)
                }.value
            }
            #endif
            while let self, self.reloadRequested {
                self.reloadRequested = false
                await self.reload_once()
            }
            self?.reloadTask = nil
        }
        reloadTask = task
        return task
    }

    private func reload_once() async {
        Task { await conditions.load() }
        let store = self.store, merges = self.merges, deleted = self.deleted
        let summaries = merges.visible(runningSummaries).filter { !deleted.contains(health: $0) }, others = merges.visible(otherSummaries).filter { !deleted.contains(health: $0) }
        let content = healthContent, before = removed
        // Comparer des centaines de séances prend du temps : c'est fait hors du fil d'affichage.
        let shownSessions = self.sessions, shownStatistics = statistics_sessions, shownEntries = all_entries
        let loaded = await Task.detached(priority: .userInitiated) { [weak self] in
            let stored = store.load_summaries { done, total in
                guard total >= 8, done == total || done % 4 == 0 else { return }
                Task { @MainActor in self?.indexing = done == total ? nil : (done, total) }
            }
            let removed = content.flatMap { HealthDeletions.find(in: stored, present: $0.ids, isReadable: $0.isReadable) } ?? before
            let sessions = merges.visible(stored.filter { !removed.contains($0.id) })
            let statistics = HealthWorkoutImporter.statistics_sessions(local: sessions, summaries: summaries)
            let entries = HistoryEntry.merge_and_sort(sessions: sessions, workouts: summaries + others)
            return (sessions == shownSessions ? nil : sessions, statistics == shownStatistics ? nil : statistics, removed,
                    entries == shownEntries ? nil : entries)
        }.value
        indexing = nil
        let first = !sessions_loaded
        if let fresh = loaded.0 { sessions = fresh }
        sessions_loaded = true
        if removed != loaded.2 {
            removed = loaded.2
            UserDefaults.standard.set(removed.map(\.uuidString), forKey: Self.removedKey)
        }
        if let fresh = loaded.3 { all_entries = fresh }
        rebuild_history()
        if first || loaded.1 != nil {
            if let fresh = loaded.1 { statistics_sessions = fresh }
            statistics_revision += 1
        }
        rebuild_volumes()
        if LaunchArguments.is_demo_mode { complete_conditions() }
        digests.refresh(catalog: statistics_sessions + other_activities, complete: statistics_catalog_loaded || LaunchArguments.is_demo_mode)
    }

    /// Séance complète, séries comprises. Nil si elle a été supprimée.
    func load_session(_ id: UUID) async -> RunningSession? {
        let store = self.store
        return await Task.detached(priority: .userInitiated) { store.load(id: id) }.value
    }

    /// Modifie la version enregistrée la plus récente d'une séance, hors de l'interface.
    /// Renvoie vrai si quelque chose a changé.
    private func update_session(_ id: UUID, _ change: @escaping @Sendable (inout RunningSession) -> Void) async throws -> Bool {
        let store = self.store
        return try await Task.detached(priority: .utility) { try store.update(id: id, change) != nil }.value
    }

    /// Activités récentes autres que la course : elles comptent dans la charge, jamais
    /// dans les records ni les statistiques de course.
    var other_activities: [RunningSession] { other_activities(since: Date().addingTimeInterval(-180 * 86_400)) }

    private func other_activities(since: Date) -> [RunningSession] {
        HealthWorkoutImporter.other_activities(local: sessions, summaries: merges.visible(otherSummaries).filter { !deleted.contains(health: $0) }, since: since)
    }

    /// Tous les sports, sans limite de date ni pagination : volumes et comparaisons d'années.
    private(set) var volume_activities: [SportVolume.Activity] = []
    private(set) var volume_revision = 0

    /// Chaussures et vélos : l'usure suit les mêmes activités que les volumes.
    let gear = GearCenter()
    let strength = StrengthCenter()

    private func rebuild_volumes() {
        let activities = statistics_sessions + other_activities(since: .distantPast)
        gear.use(activities, units: settings.unitSystem)
        strength.use(activities)
        let all = activities.map {
            SportVolume.Activity(sport: $0.activityTypeName, date: $0.startDate, seconds: $0.activeDuration, meters: $0.distanceMeters > 0 ? $0.distanceMeters : nil)
        }
        if all != volume_activities { volume_activities = all; volume_revision += 1 }
    }

    /// Kilomètres à pied comptés par Santé toute la journée, mois par mois sur deux ans.
    private(set) var daily_walking: [HealthKitActivityReader.MonthlyDistance] = []

    func refresh_daily_walking() async {
        #if DEBUG
        if LaunchArguments.is_demo_mode, let year = Calendar.current.dateInterval(of: .year, for: Date())?.start {
            daily_walking = (-12..<12).compactMap { Calendar.current.date(byAdding: .month, value: $0, to: year) }.filter { $0 <= Date() }.enumerated()
                .map { .init(month: $0.element, meters: 90_000 + Double($0.offset * 37 % 11) * 14_000) }
        }
        #endif
        guard !LaunchArguments.is_demo_mode, (try? await HealthKitAuthorization.request_access()) != nil else { return }
        if let months = try? await activityReader.fetch_monthly_foot_distance(), !months.isEmpty { daily_walking = months }
    }

    /// Backfill des séances importées (IW-UI-01-C04 §7/§8/§10/§12) : relit
    /// l'activité HealthKit des séances importées avant la v2 de l'importateur et
    /// enrichit la donnée persistée (dénivelé, puissance, cadence fenêtrée,
    /// humidité). L'analyse est invalidée (recalcul au premier accès). Renvoie le
    /// nombre de séances enrichies ; aucune requête si tout est déjà à la v2.
    @discardableResult
    public func backfill_imported_sessions() async -> Int {
        guard (try? await HealthKitAuthorization.request_access()) != nil else { return 0 }
        var enriched = 0
        for session in sessions where session.sourceDevice == HealthWorkoutImporter.sourceDevice
            && (session.importerVersion ?? 0) < HealthWorkoutImporter.importerVersion {
            guard !Task.isCancelled else { break }
            guard let workout = await activityReader.fetch_workout(uuid: session.id.uuidString) else { continue }
            // L'analyse suit : son empreinte ne correspond plus, elle sera recalculée
            // au premier accès en conservant le rapport de récupération.
            if (try? await update_session(session.id, { HealthWorkoutImporter.apply_enrichment(workout: workout, to: &$0) })) == true {
                enriched += 1
            }
        }
        if enriched > 0 { await reload_sessions() }
        return enriched
    }

    /// Les cinq séances récentes : nuit précédente immédiatement, nuit
    /// suivante à compléter après fermeture de sa fenêtre de recherche.
    private func backfill_recovery() async {
        guard !LaunchArguments.is_demo_mode else { return }
        for session in sessions.prefix(5) {
            guard !Task.isCancelled else { return }
            _ = await recoveryService.report(for: session)
        }
    }

    /// Remplit `vo2maxAtDate` des 10 séances récentes qui ne l'ont pas encore :
    /// dernière mesure réelle HealthKit antérieure ou égale à la fin de séance
    /// (jamais une estimation).
    private func backfill_vo2max() async {
        guard (try? await HealthKitAuthorization.request_access()) != nil else { return }
        var changed = false
        for session in sessions.prefix(10) where session.vo2maxAtDate == nil {
            guard let sample = await healthKitReader.fetch_vo2max_sample(on: session.endDate) else { continue }
            let info = VO2maxInfo(valueMlPerKgMin: sample.valueMlPerKgMin, sampleDate: sample.sampleDate, source: "healthkit")
            if (try? await update_session(session.id, { if $0.vo2maxAtDate == nil { $0.vo2maxAtDate = info } })) == true { changed = true }
        }
        if changed { refresh_sessions() }
    }

    /// Donne leur titre aux sons sans nom, d'après la bibliothèque Musique et Spotify. Les séances des trois derniers jours
    /// sont relues à chaque ouverture, car les lectures de la montre arrivent en différé ; les autres une seule fois.
    func name_listens(again: Bool = false) async {
        guard !LaunchArguments.is_demo_mode, !namingListens else { return }
        namingListens = true
        defer { namingListens = false }
        let key = "listensNamedUntil", recent = Date().addingTimeInterval(-3 * 86_400)
        let done = again ? .distantPast : UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        let waiting = sessions.filter { $0.endDate > min(done, recent) && $0.mediaEvents.contains(where: MediaMatcher.isUnnamed) }
        var changed = false
        if let first = waiting.map(\.startDate).min(), let last = waiting.map(\.endDate).max() {
            let heard = await Task.detached(priority: .utility) { await MediaHistory.heard(in: DateInterval(start: first, end: last)) }.value
            for session in waiting where !heard.isEmpty {
                if (try? await update_session(session.id, { $0.mediaEvents = MediaMatcher.resolve($0.mediaEvents, with: heard, sessionEnd: $0.endDate) })) == true { changed = true }
            }
        }
        if sessions_loaded, PhoneNowPlaying.isAuthorized { UserDefaults.standard.set(Date(), forKey: key) }
        if changed { refresh_sessions() }
    }
    private var namingListens = false

    private(set) var force_sync_running = false

    public func force_sync() async -> String {
        guard !force_sync_running else { return tr("Synchronisation déjà en cours.") }
        force_sync_running = true
        defer { force_sync_running = false }
        let watchRequested = sync.force_sync()
        await reset_activity_pagination()
        lastStatisticsRefresh = nil
        await refresh_statistics_catalog()
        await refresh_vo2max()
        Task(priority: .utility) { await import_health_workouts() }
        return watchRequested
            ? tr("Actualisation Santé effectuée. Demande envoyée à la montre.")
            : tr("Actualisation Santé demandée. La liaison avec la montre sera réessayée à son activation.")
    }

    /// Charge la première page des activités de l'app Santé (pagination,
    /// onglet Activités ; sources autres que iWorkout).
    public func refresh_health_workouts() async {
        await ensure_activities_first_page()
    }

    // MARK: - Pagination des activités Santé (onglet Activités)

    /// Charge la première page (les 30 activités les plus récentes) si elle ne
    /// l'est pas déjà ; appelée à l'ouverture de l'onglet et au démarrage.
    /// Une première page déjà en cours de lecture n'est jamais relancée
    /// (deux applications de la même page faussent l'arrêt de la pagination).
    public func ensure_activities_first_page() async {
        if !activities_initialized && !activities_is_loading {
            await load_activity_page()
        }
    }

    /// Charge la page suivante (les 30 activités plus anciennes que celles
    /// chargées). Appels concurrents ignorés ; si la première page n'est pas
    /// encore chargée, c'est elle qui est chargée d'abord.
    public func load_next_activity_page() async {
        guard !activities_is_loading else { return }
        if activities_load_failed {
            if eligible_history_entries.count > activities_visible_limit {
                activities_visible_limit += Self.activityPageLimit
                rebuild_history()
            }
            return
        }
        if !activities_initialized {
            await ensure_activities_first_page()
            return
        }
        activities_visible_limit += Self.activityPageLimit
        rebuild_history()
        if activities_has_more && eligible_history_entries.count < activities_visible_limit {
            await load_activity_page()
        }
    }

    /// Réinitialise la pagination (changement de filtre) : efface les pages
    /// accumulées et recharge la première page depuis le début. Si l'accès
    /// Santé est refusé ou indisponible, l'état déjà chargé est conservé tel
    /// quel (la liste reste affichable, aucune perte de données).
    public func reset_activity_pagination() async {
        var accessGranted = false
        do {
            try await HealthKitAuthorization.request_access()
            accessGranted = true
        } catch {
            // Refus ou indisponible : les pages déjà chargées sont conservées.
        }
        activities_visible_limit = Self.activityPageLimit
        if accessGranted {
            activities_generation += 1
            activities_initialized = false
            activities_has_more = false
            activities_is_loading = false
            activities_load_failed = false
            activities_cursor = nil
            activities_loaded_ids = []
            healthWorkouts = []
            Task {
                await ensure_activities_first_page()
            }
        }
        rebuild_history()
    }

    /// Lit une page (première ou suivante selon le curseur) et l'applique à la
    /// liste accumulée. Une lecture en vol invalidée par une réinitialisation
    /// (génération changée) est jetée sans toucher à l'état.
    private func load_activity_page(loadAll: Bool = false) async {
        let generation = activities_generation
        activities_is_loading = true
        activities_load_failed = false
        defer {
            if generation == activities_generation {
                activities_is_loading = false
            }
        }
        do {
            try await HealthKitAuthorization.request_access()
            guard generation == activities_generation else { return }
            // Une page composée uniquement de séances iWorkout peut ne rien
            // ajouter à la liste ; poursuivre tant que la borne recule.
            while generation == activities_generation {
                let page = try await activityReader.fetch_activity_page(before: activities_cursor, limit: Self.activityPageLimit)
                guard generation == activities_generation else { return }
                apply_activity_page(page)
                if !activities_has_more || (!loadAll && eligible_history_entries.count >= activities_visible_limit) { break }
            }
        } catch {
            // Le curseur et les pages déjà reçues sont conservés pour une
            // nouvelle tentative ; une erreur n'est pas une fin d'historique.
            if generation == activities_generation {
                activities_load_failed = true
            }
        }
    }

    public func retry_activity_page() async {
        if !activities_is_loading {
            await load_activity_page()
        }
    }

    /// Applique une page lue à la liste accumulée (dédoublonnage par UUID et
    /// règles d'arrêt dans iWorkoutShared, testées sur hôte).
    private func apply_activity_page(_ page: HealthKitActivityReader.ActivityPage) {
        let result = ActivityPagination.apply_page(
            loadedIDs: activities_loaded_ids,
            page: page.workouts,
            rawCount: page.rawCount,
            pageLimit: Self.activityPageLimit,
            cursor: page.nextCursor,
            previousCursor: activities_cursor
        )
        for workout in result.added {
            activities_loaded_ids.insert(workout.id)
            healthWorkouts.append(workout)
        }
        activities_has_more = result.hasMore
        activities_cursor = result.cursor
        activities_initialized = true
        rebuild_history()
    }

    /// Mesures complètes d'une activité Santé, section par section. Une activité déjà lue
    /// s'affiche immédiatement depuis le cache ; elle n'est relue que si sa première
    /// lecture avait suivi de peu la fin de la séance. Nil si elle n'existe plus dans Santé.
    func read_health_workout(_ id: String, progress: HealthKitActivityReader.Progress? = nil) async throws -> WorkoutReading? {
        let known = await workoutCache.reading(id: id)
        if let known {
            progress?(known.reading)
            if !known.isProvisional || LaunchArguments.is_demo_mode { return known.reading }
        }
        do {
            let fresh = try await activityReader.read_workout(uuid: id, progress: known == nil ? progress : nil)
            if let fresh { await workoutCache.store(fresh) }
            return fresh ?? known?.reading
        } catch {
            if let known { return known.reading }
            throw error
        }
    }

    /// Activité complète, sans suivi de progression (édition, comparaison).
    public func load_full_workout(_ workout: HealthWorkout) async -> HealthWorkout {
        (try? await read_health_workout(workout.id))??.workout ?? workout
    }

    /// Séance complète à partir d'un résumé : enregistrée dans l'app, sinon relue dans
    /// Santé. Les anciens imports sont complétés pour l'affichage, sans être réécrits.
    func full_session(_ summary: RunningSession) async -> RunningSession? {
        guard summary.isSummary || summary.dataSource == "healthkit-summary" else { return summary }
        if let stored = await load_session(summary.id) {
            return await imported_detail_preview(stored)
        }
        guard let reading = try? await read_health_workout(summary.id.uuidString) else { return nil }
        let zones = settings.heartRateZones
        return await Task.detached(priority: .userInitiated) { HealthWorkoutImporter.session(from: reading.workout, zones: zones) }.value
    }

    /// Relit les séries des imports incomplets sans modifier les séances enregistrées.
    public func imported_detail_preview(_ session: RunningSession) async -> RunningSession {
        guard HealthWorkoutImporter.is_incomplete(session), let reading = try? await read_health_workout(session.id.uuidString) else { return session }
        return await Task.detached(priority: .userInitiated) {
            HealthWorkoutImporter.detailed_preview(session, workout: reading.workout)
        }.value
    }

    /// Importe les activités chargées de l'app Santé comme séances iWorkout
    /// complètes (tracé GPS, courbe FC, distance : données réelles HealthKit).
    /// Les détails complets sont lus avant import (la liste ne porte que des
    /// résumés). Idempotent par identifiant HealthKit. Renvoie le nombre de
    /// séances nouvellement importées.
    @discardableResult
    public func import_health_workouts() async -> Int {
        var imported = 0
        let store = self.store, zones = settings.heartRateZones
        for workout in healthWorkouts {
            guard !Task.isCancelled else { break }
            guard let id = UUID(uuidString: workout.id), !deleted.contains(id), !store.contains(id: id) else { continue }
            // Une lecture partielle n'est jamais enregistrée : elle masquerait des mesures.
            guard let reading = try? await read_health_workout(workout.id), reading.failed.isEmpty, reading.isComplete else { continue }
            let saved = await Task.detached(priority: .utility) { () -> Bool in
                guard let session = HealthWorkoutImporter.session(from: reading.workout, zones: zones), !store.contains(id: id) else { return false }
                return (try? store.save(session)) != nil
            }.value
            if saved {
                imported += 1
                // Arrivée après la dernière lecture du catalogue : elle ne doit pas passer pour supprimée.
                healthContent?.ids.insert(id)
            }
        }
        if imported > 0 { await reload_sessions() }
        return imported
    }

    /// Aligne les pages déjà affichées sur Santé : activités supprimées retirées, nouvelles ajoutées.
    private func align_activity_pages(_ catalog: HealthKitActivityReader.Catalog) {
        guard activities_initialized, healthContent?.isReadable == true else { return }
        let all = catalog.running + catalog.others, current = Set(all.map(\.id))
        healthWorkouts.removeAll { !current.contains($0.id) }
        activities_loaded_ids.formIntersection(current)
        let since = activities_has_more ? activities_cursor : .distantPast
        for workout in all where since.map({ workout.startDate >= $0 }) ?? false && activities_loaded_ids.insert(workout.id).inserted {
            healthWorkouts.append(workout)
        }
    }

    /// La liste des activités reste paginée. Seuls les résumés des courses
    /// sont chargés en dehors de cette liste pour les statistiques globales.
    public func refresh_statistics_catalog() async {
        #if DEBUG
        if LaunchArguments.is_demo_mode { return }
        #endif
        guard !statistics_loading else { return }
        if let lastStatisticsRefresh, Date().timeIntervalSince(lastStatisticsRefresh) < 15 { return }
        statistics_loading = true
        statistics_catalog_failed = false
        defer { statistics_loading = false }
        do {
            try await HealthKitAuthorization.request_access()
            let catalog = try await activityReader.fetch_catalog()
            runningSummaries = catalog.running
            otherSummaries = catalog.others
            healthContent = (catalog.present, !(catalog.running.isEmpty && catalog.others.isEmpty))
            align_activity_pages(catalog)
            statistics_catalog_loaded = true
            lastStatisticsRefresh = Date()
            await reload_sessions()
            complete_conditions()
        } catch {
            // Une lecture échouée ne fait pas disparaître le dernier catalogue valable.
            statistics_catalog_failed = true
        }
    }

    /// Charge la dernière mesure réelle de VO2max (nil si refus ou absence).
    public func refresh_vo2max() async {
        var value: Double?
        do {
            try await HealthKitAuthorization.request_access()
            value = await healthKitReader.fetch_latest_vo2max()
        } catch {
            // Refus ou HealthKit indisponible : le VO2max reste « Non disponible ».
        }
        vo2maxMlPerKgMin = value
    }

    /// Lit l'âge dans l'app Santé, recalcule les cinq zones cardiaques (formule Apple)
    /// et persiste le résultat, poussé immédiatement vers la montre.
    public func recalculate_zones_from_health() async {
        do {
            try await HealthKitAuthorization.request_access()
            if let birthDate = await healthKitReader.fetch_date_of_birth() {
                healthAgeYears = Self.age_in_years(from: birthDate)
            }
            guard let zones = await healthKitReader.preferred_heart_rate_zones() else {
                zoneRecalculationMessage = tr("Zones Apple indisponibles. Vérifie la version de watchOS et les autorisations Santé.")
                return
            }
            var newSettings = settings
            newSettings.heartRateZones = zones
            save_settings(newSettings)
            var failures = 0
            for session in sessions {
                do {
                    _ = try await update_session(session.id) { stored in
                        guard stored.heartRateZones != zones else { return }
                        stored.heartRateZones = zones
                        stored.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
                            heart_rate_samples: stored.heartRateSamples, zones: zones,
                            end: stored.endDate, start: stored.startDate, pauses: stored.pauses)
                        stored.revision += 1
                    }
                } catch { failures += 1 }
            }
            await reload_sessions()
            if failures == 0 {
                UserDefaults.standard.set(true, forKey: "appleHeartRateZonesAppliedV1")
            }
            zoneRecalculationMessage = failures == 0
                ? tr("Zones de Santé appliquées aux séances.")
                : tr("Certaines séances n’ont pas pu être enregistrées.")
        } catch {
            zoneRecalculationMessage = tr("Accès à Santé indisponible.")
        }
    }

    /// Âge en années complètes à partir d'une date de naissance.
    static func age_in_years(from birthDate: Date) -> Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
    }

    /// FC de repos et maximale : elles suivent les mesures tant que l'utilisateur ne les règle pas lui-même.
    private func apply(_ profile: HeartProfile) {
        if let updated = profile.applied(to: settings) { save_settings(updated) }
    }

    /// Passe des valeurs mesurées aux valeurs réglées à la main, et inversement.
    func set_manual_heart_profile(_ manual: Bool) {
        var updated = settings
        updated.manualHeartProfile = manual ? true : nil
        save_settings(digests.heartProfile?.applied(to: updated) ?? updated)
    }

    /// Persiste les nouveaux paramètres et les pousse immédiatement vers la montre.
    public func save_settings(_ newSettings: AppSettings) {
        var previous = settings
        previous.watchLayouts = newSettings.watchLayouts
        let changesPrograms = previous != newSettings || settings == newSettings
        if previous.language != newSettings.language {
            // Avant tout calcul : les textes des analyses se font dans la nouvelle langue.
            AppLanguage.apply(newSettings.language, persists: !LaunchArguments.is_demo_mode)
            DayWidgetFeed.use(language: newSettings.language)
        }
        settings = newSettings
        digests.use(newSettings)
        if previous.birthYear != newSettings.birthYear, let ageYears { digests.use(ageYears: ageYears) }
        Self.persist_settings(newSettings)
        sync.push_settings(newSettings)
        // Seuls les écrans de la montre ont changé : les programmes déjà envoyés restent valables.
        if changesPrograms { share_programs() }
    }

    /// Envoie à la montre le calendrier et la bibliothèque. Faux si la montre n'est pas joignable.
    @discardableResult
    func share_programs() -> Bool {
        let library = TrainingLibrary.shared
        guard !library.unreadable else { return false }
        let programs = WatchPrograms(programs: library.programs, events: library.events, zones: settings.heartRateZones)
        return (try? sync.queuePrograms(programs)) ?? false
    }

    /// Les séances reçues de la montre rafraîchissent la liste affichée ;
    /// les instantanés live alimentent l'onglet Course (état + métriques).
    private func wire_sync() {
        sync.on_session_received = { [weak self] session in
            Task { @MainActor in
                self?.refresh_sessions()
                Task { await self?.reload_sessions(); await self?.name_listens() }
                // Une séance guidée venue du calendrier s'associe à sa sortie.
                if let eventID = session.guided?.eventID ?? session.strength?.program?.eventID { TrainingLibrary.shared.associate(eventID, with: session.id) }
            }
        }
        sync.on_link_activated = { [weak self] in _ = self?.share_programs() }
        TrainingLibrary.shared.on_change = { [weak self] in _ = self?.share_programs() }
        sync.media_provider = { PhoneNowPlaying.read() }
        sync.on_live_update_received = { [weak self] snapshot in
            Task { @MainActor in
                self?.handle_live_snapshot(snapshot)
            }
        }
        // IW-01-C03 : la montre demande les analyses de référence (sidecar iPhone,
        // calculateur partagé) pour enrichir son détail ; l'iPhone répond par séance.
        sync.on_analysis_requested = { [weak self] ids in
            Task { @MainActor in
                self?.respond_to_analysis_requests(ids)
            }
        }
    }

    /// Répond aux demandes d'analyse de la montre : sidecar chargé ou calculé
    /// (calculateurs partagés), codé en base64 ; séance inconnue → réponse vide.
    private func respond_to_analysis_requests(_ ids: [UUID]) {
        let settings = self.settings, service = analysisService
        Task(priority: .utility) {
            for id in ids {
                var base64: String?
                if let session = await load_session(id) {
                    let analysis = await service.analysis(for: session, settings: settings)
                    base64 = await Task.detached { try? JSONEncoder().encode(analysis).base64EncodedString() }.value
                }
                sync.respond_to_analysis_request(id: id, base64: base64)
            }
        }
    }

    /// Met à jour l'instantané live ; la fin de séance déclenche le rechargement de l'historique.
    private func handle_live_snapshot(_ snapshot: LiveSessionSnapshot) {
        if snapshot.supersedes(liveSnapshot) {
            extend_trail(snapshot)
            liveSnapshot = snapshot
        }
        if snapshot.state == "ended" {
            refresh_sessions()
        }
    }

    private func extend_trail(_ snapshot: LiveSessionSnapshot) {
        if snapshot.sessionID != liveSnapshot?.sessionID { liveTrail = [] }
        guard snapshot.latitude != nil, snapshot.longitude != nil else { return }
        if let last = liveTrail.last?.last, (0...30).contains(snapshot.timestamp.timeIntervalSince(last.timestamp)) {
            guard last.latitude != snapshot.latitude || last.longitude != snapshot.longitude else { return }
            liveTrail[liveTrail.count - 1].append(snapshot)
        } else { liveTrail.append([snapshot]) }
    }

    /// Envoie une commande de contrôle (pause/reprise/arrêt) à la séance en cours sur la montre.
    /// Sans instantané live (aucune séance suivie), la commande n'a pas de cible et est ignorée.
    public func send_command(_ action: SyncCommandAction) {
        if let sessionID = liveSnapshot?.sessionID {
            sync.send_command(action, sessionID: sessionID)
        }
    }

    #if DEBUG
    /// Mode vérification : instantané live factice pour capturer le bandeau et
    /// l'écran de suivi sans montre connectée (jamais appelé en production —
    /// uniquement au lancement avec --demo-screen live ; absent des builds
    /// Release par compilation conditionnelle).
    public func seed_demo_live_snapshot() {
        let now = Date()
        let snapshot = LiveSessionSnapshot(
            sessionID: UUID(),
            state: "running",
            timestamp: now,
            elapsedActiveSeconds: 2535,
            distanceMeters: 4876,
            currentPaceSecPerKm: 328,
            avgPaceSecPerKm: 334,
            heartRateBpm: 152,
            zoneIndex: 3,
            powerWatts: 212,
            isPaused: false,
            latitude: 48.8566,
            longitude: 2.3522,
            cadenceSpm: 172,
            totalSteps: 4780,
            watchBatteryPercent: 64,
            temperatureCelsius: 9.5
        )
        for step in 0..<40 {
            let i = Double(step)
            extend_trail(LiveSessionSnapshot(sessionID: snapshot.sessionID, state: "running", timestamp: now.addingTimeInterval((i - 40) * 5),
                elapsedActiveSeconds: 0, distanceMeters: 0, currentPaceSecPerKm: nil, avgPaceSecPerKm: nil, heartRateBpm: nil, zoneIndex: nil,
                powerWatts: nil, isPaused: false, latitude: 48.8566 - (40 - i) * 0.00006, longitude: 2.3522 - sin((40 - i) / 12) * 0.002))
            liveSnapshot = snapshot
        }
    }

    /// Mode vérification : activité Santé factice (source « Apple Watch ») pour
    /// capturer la liste des activités et le détail importé sans données réelles.
    /// Injectée uniquement en mode démonstration dans les builds Debug.
    public func inject_demo_health_workout() {
        let workout = DemoSessionSeeder.make_health_workout()
        healthWorkouts = [workout.summarized()]
        runningSummaries = [workout.summarized()]
        statistics_catalog_loaded = true
        Task {
            // La fiche suit exactement le chemin d'une activité Santé déjà consultée.
            await workoutCache.store(WorkoutReading(workout: workout, loaded: Set(WorkoutSection.allCases)))
            await routeShapes.set(RouteShape(points: workout.routePoints, activityTypeName: workout.activityTypeName), id: workout.id)
            refresh_sessions()
        }
        // Fixture démo : la pagination est considérée complète (aucune
        // requête HealthKit en mode démonstration).
        activities_initialized = true
        activities_has_more = false
        activities_cursor = workout.startDate
        activities_loaded_ids = [workout.id]
        rebuild_history()
    }
    #endif

    // MARK: - Analyse post-séance

    /// Analyse d'une séance COMPLÈTE : relue si elle correspond encore aux mesures et aux
    /// réglages, recalculée sinon. `temporary` désigne une séance consultée sans être
    /// enregistrée (activité Santé, version éditée) : son analyse n'est gardée qu'en cache.
    func analysis(for session: RunningSession, temporary: Bool = false, force: Bool = false) async -> SessionAnalysis {
        await analysisService.analysis(for: session, settings: settings, temporary: temporary, force: force)
    }

    func recovery(for session: RunningSession, temporary: Bool = false, force: Bool = false) async -> RecoveryReport? {
        await recoveryService.report(for: session, temporary: temporary, force: force)
    }

    func post_workout_heart_rate(for session: RunningSession, temporary: Bool = false) async -> [MetricSample] {
        await analysisService.post_workout_heart_rate(for: session, temporary: temporary)
    }
    // MARK: - Météo, air, pollens et lieux

    let conditions: ConditionsCenter
    /// Conditions du moment, là où se trouve l'iPhone.
    let local = LocalConditions()

    func refresh_local(force: Bool = false) async {
        await local.refresh(force: force) { [conditions] in await conditions.locality($0) }
    }

    /// watchOS et iOS au jour de chaque séance.
    let versions = SystemVersionsCenter()

    /// L'app passe en arrière-plan : ce qui attendait une pause est écrit une fois.
    func save_caches() {
        conditions.save_places()
        Task { [routeShapes] in await routeShapes.flush() }
    }

    /// Complète tout l'historique en arrière-plan, une fois le catalogue Santé connu.
    private func complete_conditions() {
        versions.complete(all_entries)
        #if DEBUG
        if LaunchArguments.is_demo_mode, LaunchArguments.value("--demo-network") == nil {
            conditions.use_demo(sessions)
            return
        }
        #endif
        conditions.complete(all_entries) { [weak self] entry in
            if let shape = entry.routeShape { return shape }
            guard let id = entry.healthID else { return nil }
            return await self?.route_shape(uuid: id)
        }
    }

    // Persistance des paramètres (iPhone source de vérité, UserDefaults + JSON).

    private static let settingsDefaultsKey = "iworkout.settings"
    /// Le mode vérification ne lit ni ne modifie les réglages réels.
    private static var settingsDefaults: UserDefaults {
        StorageLocation.isIsolated ? (UserDefaults(suiteName: "iWorkoutVerification") ?? .standard) : .standard
    }

    private static func load_settings() -> AppSettings? {
        var result: AppSettings?
        if let data = settingsDefaults.data(forKey: settingsDefaultsKey) {
            result = try? JSONDecoder().decode(AppSettings.self, from: data)
        }
        return result
    }

    private static func persist_settings(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            settingsDefaults.set(data, forKey: settingsDefaultsKey)
        }
    }
}

private extension Set<UUID> {
    /// Copie dans Santé d'une séance supprimée par l'utilisateur.
    func contains(health workout: HealthWorkout) -> Bool { !isEmpty && UUID(uuidString: workout.id).map(contains) == true }
}
