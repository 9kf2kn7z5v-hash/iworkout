import SwiftUI
import HealthKit
import iWorkoutShared

/// Historique de la montre (IW-01-C01) : les 20 courses à pied les plus récentes,
/// toutes applications confondues (HealthKit, sans filtre sur l'app source),
/// fusionnées avec les séances locales et dédoublonnées. Cache persistant
/// consultable hors ligne + date de dernière actualisation affichée.
@MainActor
@Observable
public final class WatchHistoryProvider {

    /// Entrées consultables (top 20, plus récentes d'abord).
    public private(set) var entries: [HistoryEntry] = []
    /// Date de la dernière actualisation réussie (nil = jamais actualisé).
    public private(set) var lastUpdated: Date?
    /// true quand les entrées affichées proviennent du cache (requête en échec).
    public private(set) var isFromCache: Bool = false
    public private(set) var isRefreshing: Bool = false

    private let store: SessionStore
    private let cacheStore: HistoryCacheStore
    private let healthStore: HKHealthStore
    private var observerQuery: HKObserverQuery?
    @ObservationIgnored private var cache: HistoryCache?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var refreshesAgain = false
    /// Courses demandées à HealthKit : au-delà du top 20 affiché, car la fusion
    /// avec les séances locales peut déplacer des entrées hors du premier écran.
    private let queryLimit = 40

    public init(store: SessionStore, cacheStore: HistoryCacheStore = HistoryCacheStore()) {
        self.store = store
        self.cacheStore = cacheStore
        self.healthStore = HKHealthStore()
    }

    /// Cache lu une seule fois, hors du fil d'affichage, puis gardé en mémoire.
    private func cached() async -> HistoryCache {
        if let cache { return cache }
        let cacheStore = self.cacheStore
        let stored = await Task.detached(priority: .userInitiated) { cacheStore.load() }.value
        // Une autre lecture a pu finir entre-temps : la sienne contient peut-être déjà un ajout.
        if let cache { return cache }
        let result = stored ?? HistoryCache(lastUpdated: .distantPast, localSessions: [], healthWorkouts: [])
        cache = result
        return result
    }

    /// Les écritures se suivent : la plus récente gagne toujours.
    private func persist() {
        guard let cache else { return }
        let cacheStore = self.cacheStore, previous = saving
        saving = Task.detached(priority: .utility) {
            await previous?.value
            cacheStore.save(cache)
        }
    }

    /// Affiche tout de suite le dernier historique connu, même hors ligne.
    private func show_cache() async {
        let cache = await cached()
        guard entries.isEmpty, cache.lastUpdated > .distantPast else { return }
        entries = HistoryEntry.merge_watch_history(sessions: cache.localSessions, workouts: cache.healthWorkouts, limit: 20)
        lastUpdated = cache.lastUpdated
        isFromCache = true
    }

    /// Actualise l'historique. Une demande reçue pendant une lecture en relance une à la fin.
    public func refresh() async {
        guard !isRefreshing else { refreshesAgain = true; return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshesAgain = false
            await fetch_and_publish()
        } while refreshesAgain
    }

    /// Séances locales et activités de Santé. Sans réponse de Santé, les dernières activités
    /// connues restent affichées, avec les nouvelles séances locales.
    private func fetch_and_publish() async {
        await show_cache()
        let store = self.store
        let sessions = await Task.detached(priority: .userInitiated) { store.load_summaries() }.value
        let known = await cached()
        guard (try? await HealthKitAuthorization.request_workout_read_access()) != nil,
              let workouts = try? await fetch_recent_running_workouts(limit: queryLimit) else {
            entries = HistoryEntry.merge_watch_history(sessions: sessions, workouts: known.healthWorkouts, limit: 20)
            isFromCache = true
            return
        }
        entries = HistoryEntry.merge_watch_history(sessions: sessions, workouts: workouts, limit: 20)
        lastUpdated = Date()
        isFromCache = false
        // Les détails déjà calculés restent consultables hors ligne tant que leur entrée existe.
        var next = await cached()
        let workoutIDs = Set(workouts.map(\.id)), sessionIDs = Set(sessions.map(\.id.uuidString))
        next.lastUpdated = lastUpdated ?? Date()
        next.localSessions = sessions
        next.healthWorkouts = workouts
        next.workoutEnrichments = next.workoutEnrichments.filter { workoutIDs.contains($0.key) }
        next.sessionAnalyses = next.sessionAnalyses.filter { sessionIDs.contains($0.key) }
        cache = next
        persist()
    }

    // MARK: - Détails gardés hors ligne

    public func cached_analysis(for sessionID: UUID) async -> SessionAnalysis? {
        await cached().sessionAnalyses[sessionID.uuidString]
    }

    public func save_analysis(sessionID: UUID, _ analysis: SessionAnalysis) async {
        _ = await cached()
        cache?.sessionAnalyses[sessionID.uuidString] = analysis
        persist()
    }

    public func cached_enrichment(for workoutID: String) async -> HealthWorkoutEnrichment? {
        await cached().workoutEnrichments[workoutID]
    }

    public func save_enrichment(_ enrichment: HealthWorkoutEnrichment) async {
        _ = await cached()
        cache?.workoutEnrichments[enrichment.workoutID] = enrichment
        persist()
    }

    /// Recherche des courses toutes sources : on augmente la profondeur tant
    /// que les autres sports masquent les 40 dernières courses. Une erreur
    /// remonte à fetch_and_publish pour préserver le cache.
    private func fetch_recent_running_workouts(limit: Int) async throws -> [HealthWorkout] {
        guard limit > 0 else { return [] }
        var queryDepth = limit * 3
        while true {
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [HKSamplePredicate.workout(nil)],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                limit: queryDepth
            )
            let workouts = try await descriptor.result(for: healthStore)
            let runs = workouts.filter { $0.workoutActivityType == .running }
            if runs.count >= limit || workouts.count < queryDepth {
                return runs.prefix(limit).map { make_health_workout($0) }
            }
            queryDepth *= 2
        }
    }

    /// Modèle d'activité : statistiques embarquées sur le HKWorkout (distance,
    /// cardio min/moy/max, énergie active) — aucune valeur n'est inventée.
    private func make_health_workout(_ workout: HKWorkout) -> HealthWorkout {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        var distance: Double?
        if let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
           let stats = workout.statistics(for: distanceType) {
            distance = HealthKitSafeUnits.double_value(stats.sumQuantity(), in: .meter())
        }
        var minBpm: Double?
        var avgBpm: Double?
        var maxBpm: Double?
        var energy: Double?
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
           let hrStats = workout.statistics(for: hrType) {
            minBpm = HealthKitSafeUnits.double_value(hrStats.minimumQuantity(), in: bpmUnit)
            avgBpm = HealthKitSafeUnits.double_value(hrStats.averageQuantity(), in: bpmUnit)
            maxBpm = HealthKitSafeUnits.double_value(hrStats.maximumQuantity(), in: bpmUnit)
        }
        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           let energyStats = workout.statistics(for: energyType) {
            energy = HealthKitSafeUnits.double_value(energyStats.sumQuantity(), in: .kilocalorie())
        }
        var avgPace: Double?
        if let distance, distance > 0, workout.duration > 0 {
            avgPace = workout.duration / (distance / 1000.0)
        }
        return HealthWorkout(
            id: workout.uuid.uuidString,
            startDate: workout.startDate,
            duration: workout.duration,
            activityTypeName: "Course à pied",
            sourceName: workout.sourceRevision.source.name,
            distanceMeters: distance,
            avgPaceSecPerKm: avgPace,
            minHeartRate: minBpm,
            avgHeartRate: avgBpm,
            maxHeartRate: maxBpm,
            activeEnergyKcal: energy,
            routePoints: [],
            heartRateSamples: [],
            vo2maxMlPerKgMin: nil,
            gpsMeanAccuracyMeters: nil,
            gpsWorstAccuracyMeters: nil,
            recordedEndDate: workout.endDate
        )
    }

    /// Observe les nouvelles activités enregistrées dans Santé : actualise l'historique
    /// dès qu'une course arrive (au premier plan ; à chaque réouverture, le système
    /// appelle l'handler pour les données enregistrées entre-temps). La livraison en
    /// arrière-plan exige l'entitlement payant `com.apple.developer.healthkit.background-delivery`
    /// (indisponible en équipe gratuite) : elle est tentée avec repli sûr, et l'étude
    /// complète est consignée dans la checklist IW-01-C01 §9.
    public func start_observer() {
        if observerQuery == nil {
            let workoutType = HKQuantityType.workoutType()
            let descriptor = HKQueryDescriptor(sampleType: workoutType, predicate: nil)
            let query = HKObserverQuery(queryDescriptors: [descriptor]) { [weak self] _, _, completionHandler, _ in
                Task { @MainActor [weak self] in
                    await self?.refresh()
                }
                completionHandler()
            }
            healthStore.execute(query)
            observerQuery = query
            request_background_delivery(workoutType)
        }
    }

    /// Demande la livraison en arrière-plan (fréquence horaire, maximum autorisé
    /// sur watchOS pour ce type). Échec silencieux sans l'entitlement payant :
    /// les actualisations ciblées (lancement, premier plan, après séance, synchro)
    /// restent en place.
    private func request_background_delivery(_ type: HKObjectType) {
        Task { [healthStore] in
            do {
                try await healthStore.enableBackgroundDelivery(for: type, frequency: .hourly)
            } catch {
                // Entitlement absent (équipe gratuite) : repli sur les actualisations ciblées.
            }
        }
    }
}
