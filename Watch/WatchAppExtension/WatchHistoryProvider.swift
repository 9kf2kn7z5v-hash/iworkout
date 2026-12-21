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
    /// Courses demandées à HealthKit : au-delà du top 20 affiché, car la fusion
    /// avec les séances locales peut déplacer des entrées hors du premier écran.
    private let queryLimit = 40

    public init(store: SessionStore, cacheStore: HistoryCacheStore = HistoryCacheStore()) {
        self.store = store
        self.cacheStore = cacheStore
        self.healthStore = HKHealthStore()
        load_cache_into_state()
    }

    /// Affiche immédiatement le cache persisté (consultation hors ligne garantie).
    private func load_cache_into_state() {
        if let cache = cacheStore.load() {
            entries = HistoryEntry.merge_watch_history(
                sessions: cache.localSessions,
                workouts: cache.healthWorkouts,
                limit: 20
            )
            lastUpdated = cache.lastUpdated
            isFromCache = true
        }
    }

    /// Actualise l'historique (idempotent : une actualisation en cours n'est pas relancée).
    public func refresh() async {
        if !isRefreshing {
            isRefreshing = true
            defer { isRefreshing = false }
            await fetch_and_publish()
        }
    }

    /// Requête HealthKit (toutes sources) + fusion + cache. En cas d'échec
    /// (réseau, autorisations, iPhone éteint) : repli sur le cache persisté.
    private func fetch_and_publish() async {
        let localSessions = store.load_all()
        var workouts: [HealthWorkout] = []
        var fetchSucceeded = false
        do {
            try await HealthKitAuthorization.request_workout_read_access()
            workouts = try await fetch_recent_running_workouts(limit: queryLimit)
            fetchSucceeded = true
        } catch {
            // Refus ou indisponible : l'historique reste consultable via le cache.
        }
        if fetchSucceeded {
            let now = Date()
            entries = HistoryEntry.merge_watch_history(
                sessions: localSessions,
                workouts: workouts,
                limit: 20
            )
            lastUpdated = now
            isFromCache = false
            // IW-01-C03 : les enrichissements et analyses déjà mis en cache sont
            // conservés pour les entrées toujours présentes (détail hors ligne).
            let previous = cacheStore.load()
            var enrichments: [String: HealthWorkoutEnrichment] = previous?.workoutEnrichments ?? [:]
            var analyses: [String: SessionAnalysis] = previous?.sessionAnalyses ?? [:]
            let workoutIDs = Set(workouts.map(\.id))
            for key in Array(enrichments.keys) {
                if !workoutIDs.contains(key) {
                    enrichments[key] = nil
                }
            }
            let sessionIDs = Set(localSessions.map { $0.id.uuidString })
            for key in Array(analyses.keys) {
                if !sessionIDs.contains(key) {
                    analyses[key] = nil
                }
            }
            cacheStore.save(HistoryCache(
                lastUpdated: now,
                localSessions: localSessions,
                healthWorkouts: workouts,
                workoutEnrichments: enrichments,
                sessionAnalyses: analyses
            ))
        } else {
            load_cache_into_state()
            // Les nouvelles séances locales non transférées doivent apparaître
            // même si la lecture Santé a échoué.
            let cachedWorkouts = cacheStore.load()?.healthWorkouts ?? []
            entries = HistoryEntry.merge_watch_history(sessions: localSessions, workouts: cachedWorkouts, limit: 20)
        }
    }

    // MARK: - Cache du détail de séance (IW-01-C03)

    /// Analyse mise en cache pour une séance (consultation hors ligne du détail).
    public func cached_analysis(for sessionID: UUID) -> SessionAnalysis? {
        cacheStore.load()?.sessionAnalyses[sessionID.uuidString]
    }

    /// Met en cache l'analyse d'une séance (création du cache si absent).
    public func save_analysis(sessionID: UUID, _ analysis: SessionAnalysis) {
        var cache = cacheStore.load()
        if cache == nil {
            cache = HistoryCache(lastUpdated: lastUpdated ?? Date(), localSessions: store.load_all(), healthWorkouts: [])
        }
        if var current = cache {
            current.sessionAnalyses[sessionID.uuidString] = analysis
            cacheStore.save(current)
        }
    }

    /// Enrichissement mis en cache pour une activité importée (détail hors ligne).
    public func cached_enrichment(for workoutID: String) -> HealthWorkoutEnrichment? {
        cacheStore.load()?.workoutEnrichments[workoutID]
    }

    /// Met en cache l'enrichissement d'une activité importée.
    public func save_enrichment(_ enrichment: HealthWorkoutEnrichment) {
        var cache = cacheStore.load()
        if cache == nil {
            cache = HistoryCache(lastUpdated: lastUpdated ?? Date(), localSessions: store.load_all(), healthWorkouts: [])
        }
        if var current = cache {
            current.workoutEnrichments[enrichment.workoutID] = enrichment
            cacheStore.save(current)
        }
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
