import Foundation
import Observation
import UIKit
import iWorkoutShared

/// État de l'application compagnon : séances synchronisées, paramètres
/// (source de vérité sur l'iPhone) et dernier VO2max HealthKit.
@MainActor
@Observable
public final class PhoneAppModel: Observable {

    private(set) var sessions: [RunningSession] = []
    private(set) var statistics_sessions: [RunningSession] = []
    private(set) var statistics_revision = 0
    private(set) var statistics_catalog_loaded = false
    private(set) var statistics_catalog_failed = false
    private var runningSummaries: [HealthWorkout] = []
    private var lastStatisticsRefresh: Date?
    private var statistics_loading = false
    private(set) var settings: AppSettings
    /// Dernière mesure réelle de VO2max en mL/(kg·min) (nil = non disponible).
    private(set) var vo2maxMlPerKgMin: Double?
    /// Âge déclaré dans l'app Santé (nil = indisponible), base du calcul des zones.
    private(set) var healthAgeYears: Int?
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
    /// Détails complets des activités lus pour leur fiche (cache mémoire par identifiant).
    private var enrichedWorkouts: [String: HealthWorkout] = [:]
    private var routePreviews: [String: [GPSSample]] = [:]
    private var routePreviewTasks: [String: Task<[GPSSample], Never>] = [:]

    public func route_preview(uuid: String) async -> [GPSSample] {
        if let cached = routePreviews[uuid] { return cached }
        if let task = routePreviewTasks[uuid] { return await task.value }
        let task = Task { await activityReader.fetch_route(uuid: uuid) }
        routePreviewTasks[uuid] = task
        let points = await task.value
        routePreviews[uuid] = points
        routePreviewTasks[uuid] = nil
        return points
    }

    /// Entrées unifiées de l'historique (séances iWorkout + activités Santé),
    /// plus récentes d'abord.
    private var eligible_history_entries: [HistoryEntry] {
        ActivityPagination.eligible_entries(
            HistoryEntry.merge_and_sort(sessions: sessions, workouts: healthWorkouts),
            cursor: activities_cursor, hasRemoteMore: activities_has_more
        )
    }

    public var history_entries: [HistoryEntry] {
        Array(eligible_history_entries.prefix(activities_visible_limit))
    }

    public func has_more_activity_entries(since: Date?) -> Bool {
        let eligible = eligible_history_entries
        let matchingCount = eligible.filter { entry in since.map { entry.startDate >= $0 } ?? true }.count
        if matchingCount > activities_visible_limit { return true }
        if !activities_has_more || activities_load_failed { return false }
        if let since, let cursor = activities_cursor, cursor < since { return false }
        return true
    }

    private var mapPrewarmTask: Task<Void, Never>?
    private let store: SessionStore
    private let sync: SyncCoordinator
    private let healthKitReader: HealthKitReader
    private let activityReader: HealthKitActivityReader
    private let analysisService: SessionAnalysisService
    private let recoveryService: RecoveryService

    public init() {
        self.store = SessionStore()
        self.settings = Self.load_settings() ?? AppSettings()
        self.healthKitReader = HealthKitReader()
        self.activityReader = HealthKitActivityReader()
        self.sync = SyncCoordinator(store: store)
        let analysis = SessionAnalysisService()
        self.analysisService = analysis
        self.recoveryService = RecoveryService(analysisService: analysis)
        // Objectif entièrement initialisé : les fournisseurs capturent désormais `self` légalement.
        wire_sync()
        analysis.set_settings_provider { [weak self] in
            self?.settings ?? AppSettings()
        }
        sync.set_settings_provider { [weak self] in
            self?.settings ?? AppSettings()
        }
        // Mode vérification : semis du jeu de séances de test (jamais en
        // production ; le code des fixtures n'existe que dans les builds Debug).
        #if DEBUG
        DemoSessionSeeder.seed_if_requested(
            demoMode: LaunchArguments.is_demo_mode,
            sessionsSeed: LaunchArguments.demo_sessions_seed(),
            store: store
        )
        #endif
        refresh_sessions()
    }

    /// Active la synchronisation, charge le VO2max, les activités Santé et applique
    /// les zones calculées depuis l'âge Santé si les zones sont encore par défaut.
    /// Les activités Santé sont ensuite importées comme séances iWorkout complètes
    /// (idempotent) : c'est ce qui alimente les statistiques et le détail d'analyse
    /// des courses enregistrées par d'autres sources.
    public func start_sync() {
        sync.start()
        Task {
            await refresh_vo2max()
            await refresh_health_workouts()
            await refresh_statistics_catalog()
            if !UserDefaults.standard.bool(forKey: "appleHeartRateZonesAppliedV1") {
                await recalculate_zones_from_health()
            }
            await import_health_workouts()
            await backfill_imported_sessions()
            await backfill_recovery()
            await backfill_vo2max()
        }
    }

    /// Backfill des séances importées (IW-UI-01-C04 §7/§8/§10/§12) : relit
    /// l'activité HealthKit des séances importées avant la v2 de l'importateur et
    /// enrichit la donnée persistée (dénivelé, puissance, cadence fenêtrée,
    /// humidité). L'analyse est invalidée (recalcul au premier accès). Renvoie le
    /// nombre de séances enrichies ; aucune requête si tout est déjà à la v2.
    @discardableResult
    public func backfill_imported_sessions() async -> Int {
        var enriched = 0
        do {
            try await HealthKitAuthorization.request_access()
            for session in sessions {
                if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
                    let version = session.importerVersion ?? 0
                    if version < HealthWorkoutImporter.importerVersion {
                        if let workout = await activityReader.fetch_workout(uuid: session.id.uuidString, near: session.startDate) {
                            var updated = session
                            HealthWorkoutImporter.apply_enrichment(workout: workout, to: &updated)
                            do {
                                try store.save(updated)
                                enriched += 1
                            } catch {
                                // Échec de persistance : cette séance sera retentée au prochain démarrage.
                            }
                        }
                        // L'analyse v3 est invalidée par le passage en v4 (recalcul
                        // au premier accès, rapport de récupération conservé).
                    }
                }
            }
            if enriched > 0 {
                refresh_sessions()
            }
        } catch {
            // Refus ou indisponible : le backfill se représentera au prochain démarrage.
        }
        return enriched
    }

    /// Les cinq séances récentes : nuit précédente immédiatement, nuit
    /// suivante à compléter après fermeture de sa fenêtre de recherche.
    private func backfill_recovery() async {
        let candidates = Array(sessions.prefix(5))
        for session in candidates {
            let current = analysisService.load_analysis(for: session.id)?.recovery
            let windowEnd = session.endDate.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset)
            let needsPrevious = current?.previousNightDetail == nil
            let needsNext = Date() >= windowEnd && (current?.computedAt ?? .distantPast) < windowEnd
            if needsPrevious || needsNext {
                await recoveryService.refresh_recovery(for: session)
            }
        }
    }

    /// Remplit `vo2maxAtDate` des 10 séances récentes qui ne l'ont pas encore :
    /// dernière mesure réelle HealthKit antérieure ou égale à la fin de séance
    /// (jamais une estimation). Aucune requête si le refus d'accès est levé plus tard.
    private func backfill_vo2max() async {
        do {
            try await HealthKitAuthorization.request_access()
            let candidates = Array(sessions.prefix(10))
            var didUpdate = false
            for session in candidates {
                if session.vo2maxAtDate == nil {
                    if let sample = await healthKitReader.fetch_vo2max_sample(on: session.endDate) {
                        var updated = session
                        updated.vo2maxAtDate = VO2maxInfo(
                            valueMlPerKgMin: sample.valueMlPerKgMin,
                            sampleDate: sample.sampleDate,
                            source: "healthkit"
                        )
                        do {
                            try store.save(updated)
                            didUpdate = true
                        } catch {
                            // Échec de persistance : cette séance garde sa valeur absente.
                        }
                    }
                }
            }
            if didUpdate {
                refresh_sessions()
            }
        } catch {
            // Refus ou indisponible : les séances conservent « VO2max non disponible ».
        }
    }

    private(set) var force_sync_running = false

    public func force_sync() async -> String {
        guard !force_sync_running else { return "Synchronisation déjà en cours." }
        force_sync_running = true
        defer { force_sync_running = false }
        let watchRequested = sync.force_sync()
        await reset_activity_pagination()
        lastStatisticsRefresh = nil
        await refresh_statistics_catalog()
        await refresh_vo2max()
        return watchRequested
            ? "Actualisation Santé effectuée. Demande envoyée à la montre."
            : "Actualisation Santé demandée. La liaison avec la montre sera réessayée à son activation."
    }

    /// Charge la première page des activités de l'app Santé (pagination,
    /// onglet Activités ; sources autres que iWorkout).
    public func refresh_health_workouts() async {
        await ensure_activities_first_page()
    }

    /// Charge l’historique Santé complet pour alimenter les comparaisons longues des tendances.
    public func load_all_activity_history() async {
        await ensure_activities_first_page()
        while activities_has_more && !activities_load_failed {
            let before = activities_cursor
            activities_visible_limit += Self.activityPageLimit
            await load_activity_page(loadAll: true)
            if before == activities_cursor { break }
        }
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
            if eligible_history_entries.count > activities_visible_limit { activities_visible_limit += Self.activityPageLimit }
            return
        }
        if !activities_initialized {
            await ensure_activities_first_page()
            return
        }
        activities_visible_limit += Self.activityPageLimit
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
    }

    /// Détails complets d'une activité pour son ouverture de fiche : cache
    /// mémoire sinon relecture ciblée de l'activité HealthKit (fenêtre ±1 j).
    /// Si l'activité n'est plus lisible, le résumé est retourné tel quel.
    public func load_full_workout(_ workout: HealthWorkout) async -> HealthWorkout {
        var result = workout
        if let cached = enrichedWorkouts[workout.id] {
            result = cached
        } else {
            if let full = await activityReader.fetch_workout(uuid: workout.id, near: workout.startDate) {
                enrichedWorkouts[workout.id] = full
                result = full
            }
        }
        return result
    }

    /// Relit les séries des imports existants sans modifier les séances enregistrées.
    public func imported_detail_preview(_ session: RunningSession) async -> RunningSession {
        guard let full = await activityReader.fetch_workout(uuid: session.id.uuidString, near: session.startDate) else { return session }
        return HealthWorkoutImporter.detailed_preview(session, workout: full)
    }

    /// Importe les activités chargées de l'app Santé comme séances iWorkout
    /// complètes (tracé GPS, courbe FC, distance : données réelles HealthKit).
    /// Les détails complets sont lus avant import (la liste ne porte que des
    /// résumés). Idempotent par identifiant HealthKit. Renvoie le nombre de
    /// séances nouvellement importées.
    @discardableResult
    public func import_health_workouts() async -> Int {
        var imported = 0
        for workout in healthWorkouts {
            if let id = UUID(uuidString: workout.id) {
                if store.load(id: id) == nil {
                    let full: HealthWorkout?
                    if let cached = enrichedWorkouts[workout.id] {
                        full = cached
                    } else {
                        full = await activityReader.fetch_workout(uuid: workout.id, near: workout.startDate)
                        if let full { enrichedWorkouts[workout.id] = full }
                    }
                    if let full, let session = HealthWorkoutImporter.session(from: full, zones: settings.heartRateZones) {
                        do {
                            try store.save(session)
                            imported += 1
                        } catch {
                            // Échec de persistance : cette activité ne sera pas importée.
                        }
                    }
                }
            }
        }
        if imported > 0 {
            refresh_sessions()
        }
        return imported
    }

    /// Recharge toutes les séances persistées, plus récentes d'abord.
    public func refresh_sessions() {
        sessions = store.load_all()
        rebuild_statistics_sessions()
        warm_recent_map_previews()
    }

    /// Prépare les fonds des miniatures récentes sans bloquer la synchronisation.
    private func warm_recent_map_previews() {
        mapPrewarmTask?.cancel()
        let recent = Array(sessions.filter { $0.gpsPoints.count >= 2 }.prefix(3))
        guard !recent.isEmpty else { return }
        let size = CGSize(width: UIScreen.main.bounds.width - 2 * (IWTheme.marginH + IWTheme.cardPadding), height: 110)
        let scale = UIScreen.main.scale
        mapPrewarmTask = Task { @MainActor in
            for session in recent {
                guard !Task.isCancelled else { break }
                let tracks = GPSMath.display_segments(session.gpsPoints, maxSpeed: GPSMath.display_speed_limit(activityTypeName: session.activityTypeName))
                if let region = GPSMath.bounding_region(points: tracks.flatMap({ $0 })) {
                    _ = await RouteSnapshot.shared.capture(region: region, pixelSize: size, scale: scale)
                }
            }
        }
    }

    private func rebuild_statistics_sessions() {
        statistics_sessions = HealthWorkoutImporter.statistics_sessions(local: sessions, summaries: runningSummaries)
        statistics_revision += 1
    }

    /// La liste des activités reste paginée. Seuls les résumés des courses
    /// sont chargés en dehors de cette liste pour les statistiques globales.
    public func refresh_statistics_catalog() async {
        #if DEBUG
        if LaunchArguments.is_demo_mode { return }
        #endif
        guard !statistics_loading else { return }
        if let lastStatisticsRefresh, Date().timeIntervalSince(lastStatisticsRefresh) < 60 { return }
        statistics_loading = true
        statistics_catalog_failed = false
        defer { statistics_loading = false }
        do {
            try await HealthKitAuthorization.request_access()
            runningSummaries = try await activityReader.fetch_running_summaries()
            statistics_catalog_loaded = true
            lastStatisticsRefresh = Date()
            rebuild_statistics_sessions()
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
                zoneRecalculationMessage = "Zones Apple indisponibles. Vérifiez la version de watchOS et les autorisations Santé."
                return
            }
            var newSettings = settings
            newSettings.heartRateZones = zones
            save_settings(newSettings)
            var failures = 0
            for var session in sessions {
                session.heartRateZones = zones
                session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
                    heart_rate_samples: session.heartRateSamples, zones: zones,
                    end: session.endDate, start: session.startDate, pauses: session.pauses)
                session.revision += 1
                do { try store.save(session) } catch { failures += 1 }
            }
            refresh_sessions()
            if failures == 0 {
                UserDefaults.standard.set(true, forKey: "appleHeartRateZonesAppliedV1")
            }
            zoneRecalculationMessage = failures == 0
                ? "Zones de Santé appliquées aux séances."
                : "Certaines séances n’ont pas pu être enregistrées."
        } catch {
            zoneRecalculationMessage = "Accès à Santé indisponible."
        }
    }

    /// Âge en années complètes à partir d'une date de naissance.
    static func age_in_years(from birthDate: Date) -> Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
    }

    /// Persiste les nouveaux paramètres et les pousse immédiatement vers la montre.
    public func save_settings(_ newSettings: AppSettings) {
        settings = newSettings
        Self.persist_settings(newSettings)
        sync.push_settings(newSettings)
    }

    /// Les séances reçues de la montre rafraîchissent la liste affichée ;
    /// les instantanés live alimentent l'onglet Course (état + métriques).
    private func wire_sync() {
        sync.on_session_received = { [weak self] _ in
            Task { @MainActor in
                self?.refresh_sessions()
            }
        }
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
        for id in ids {
            var base64: String?
            if let session = store.load(id: id) {
                let analysis = analysis(for: session)
                if let data = try? JSONEncoder().encode(analysis) {
                    base64 = data.base64EncodedString()
                }
            }
            sync.respond_to_analysis_request(id: id, base64: base64)
        }
    }

    /// Met à jour l'instantané live ; la fin de séance déclenche le rechargement de l'historique.
    private func handle_live_snapshot(_ snapshot: LiveSessionSnapshot) {
        liveSnapshot = snapshot
        if snapshot.state == "ended" {
            refresh_sessions()
        }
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
        liveSnapshot = snapshot
    }

    /// Mode vérification : activité Santé factice (source « Apple Watch ») pour
    /// capturer la liste des activités et le détail importé sans données réelles.
    /// Injectée uniquement en mode démonstration dans les builds Debug.
    public func inject_demo_health_workout() {
        let workout = DemoSessionSeeder.make_health_workout()
        healthWorkouts = [workout]
        runningSummaries = [workout]
        statistics_catalog_loaded = true
        rebuild_statistics_sessions()
        // Fixture démo : la pagination est considérée complète (aucune
        // requête HealthKit en mode démonstration).
        activities_initialized = true
        activities_has_more = false
        activities_cursor = workout.startDate
        activities_loaded_ids = [workout.id]
    }
    #endif

    // MARK: - Analyse post-séance

    /// Analyse de la séance : charge le sidecar persisté, ou le calcule au premier accès.
    /// Un sidecar dont l'empreinte ne correspond plus à la séance (re-seed démo,
    /// enrichissement d'une séance importée) est recalculé : les séries du sidecar
    /// doivent rester alignées sur les horodatages de la séance courante.
    /// Analyse temporaire des activités Santé non importées, sans sidecar.
    public func preview_analysis(for session: RunningSession) -> SessionAnalysis {
        let parameters = SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            trimpGender: settings.trimpGender
        )
        return SessionAnalysisCalculator.compute(session: session, parameters: parameters)
    }

    public func analysis_for_display(for session: RunningSession, readOnly: Bool) async -> SessionAnalysis {
        await analysisService.analysis_for_display(for: session, readOnly: readOnly)
    }

    public func preview_recovery(for session: RunningSession) async -> RecoveryReport? {
        await recoveryService.preview_report(for: session)
    }

    public func post_workout_heart_rate(for session: RunningSession, readOnly: Bool) async -> [MetricSample] {
        await analysisService.post_workout_heart_rate(for: session, readOnly: readOnly)
    }

    /// Un sidecar dont l'empreinte ne correspond plus à la séance courante est recalculé.
    public func analysis(for session: RunningSession) -> SessionAnalysis {
        var result = analysisService.load_analysis(for: session.id)
        if let candidate = result {
            if candidate.is_current(for: session) {
                // Sidecar cohérent avec la séance courante : conservé.
            } else {
                result = nil
            }
        }
        if result == nil {
            result = analysisService.compute_and_save(for: session)
        }
        return result ?? SessionAnalysis(sessionId: session.id)
    }

    /// Recalcul manuel de l'analyse (demande explicite de l'utilisateur).
    public func recalculate_analysis(for session: RunningSession) -> SessionAnalysis {
        analysisService.compute_and_save(for: session)
    }

    // MARK: - Météo archivée (IW-UI-01-C02)

    /// Météo historique Open-Meteo (IW-UI-01-C04 §12) :
    /// 1) séance SANS observation → observation complète horaire ;
    /// 2) observation PARTIELLE jamais complétée → complétion CHAMP PAR CHAMP
    ///    (seuls les champs manquants sont remplis, jamais une valeur écrasée).
    /// Le résultat est persisté avec la séance et daté (aucune re-requête à
    /// chaque ouverture). Renvoie la séance mise à jour, ou nil si rien à faire.
    public func load_archived_weather(for session: RunningSession, persist: Bool = true) async -> RunningSession? {
        var current = session
        let cached = store.load_weather(for: session.id)
        if !cached.isEmpty {
            current.weather = cached
            return current
        }
        let needsFullFetch = current.weather.isEmpty
        guard needsFullFetch || weather_needs_completion(current),
              let firstPoint = current.gpsPoints.first,
              let observation = await ArchiveWeatherService.fetch_hourly(
                latitude: firstPoint.latitude, longitude: firstPoint.longitude,
                referenceDate: current.startDate
              ) else { return nil }
        if needsFullFetch {
            if let snapshot = ArchiveWeatherService.make_snapshot_from_observation(observation, latitude: firstPoint.latitude, longitude: firstPoint.longitude) {
                current.weather = [snapshot]
            }
        } else {
            current.weather = complete_weather_fields(current.weather, with: observation)
        }
        guard !current.weather.isEmpty else { return nil }
        do {
            try store.save_weather(current.weather, for: current.id)
            if persist, var latest = store.load(id: current.id) {
                latest.weather = current.weather
                try store.save(latest)
                refresh_sessions()
            }
        } catch {
            // Le résultat reste consultable pour cette ouverture.
        }
        return current
    }

    /// Vrai si au moins une observation porte des champs manquants et n'a jamais
    /// été complétée (justifie une requête de complétion champ par champ).
    private func weather_needs_completion(_ session: RunningSession) -> Bool {
        var result = false
        for snapshot in session.weather {
            if ArchiveWeatherService.has_missing_fields(snapshot) {
                result = true
            }
        }
        return result
    }

    /// Complète les champs manquants de chaque observation (les valeurs existantes
    /// ne sont jamais écrasées) ; les observations déjà complètes sont inchangées.
    private func complete_weather_fields(_ snapshots: [WeatherSnapshot], with observation: ArchiveWeatherService.HourlyObservation) -> [WeatherSnapshot] {
        var result: [WeatherSnapshot] = []
        for snapshot in snapshots {
            if ArchiveWeatherService.has_missing_fields(snapshot) {
                result.append(ArchiveWeatherService.merge_missing_fields(existing: snapshot, incoming: observation))
            } else {
                result.append(snapshot)
            }
        }
        return result
    }

    // MARK: - Récupération

    /// Rapport de récupération persisté pour la séance (nil si jamais calculé).
    public func recovery(for sessionID: UUID) -> RecoveryReport? {
        analysisService.load_analysis(for: sessionID)?.recovery
    }

    /// Recalcule la récupération d'une séance depuis HealthKit (nuit suivante + baselines 7/28 j).
    public func refresh_recovery(for session: RunningSession) async {
        await recoveryService.refresh_recovery(for: session)
    }

    // Persistance des paramètres (iPhone source de vérité, UserDefaults + JSON).

    private static let settingsDefaultsKey = "iworkout.settings"

    private static func load_settings() -> AppSettings? {
        var result: AppSettings?
        if let data = UserDefaults.standard.data(forKey: settingsDefaultsKey) {
            result = try? JSONDecoder().decode(AppSettings.self, from: data)
        }
        return result
    }

    private static func persist_settings(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsDefaultsKey)
        }
    }
}
