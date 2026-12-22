import Foundation
import SwiftUI
import iWorkoutShared

/// Fournisseur du détail de séance unifié (IW-01-C03) : chargement progressif
/// avec repli hors ligne. La fiche de base s'affiche immédiatement (données
/// locales + cache) ; l'analyse et l'enrichissement Santé complètent ensuite
/// les sections, puis sont mis en cache pour la consultation sans réseau.
/// L'iPhone enrichit via WatchConnectivity quand le lien est actif, sans être
/// obligatoire (repli : calcul local par les calculateurs partagés).
@MainActor
@Observable
public final class SessionDetailProvider {

    /// Identifiant de l'entrée dont le détail est affiché (nil = aucun).
    public private(set) var currentEntryID: String?
    /// Analyse de la séance courante (sessions iWorkout), nil si en attente.
    public private(set) var analysis: SessionAnalysis?
    /// Enrichissement Santé de l'activité courante (activités importées).
    public private(set) var enrichment: HealthWorkoutEnrichment?
    /// Météo résolue (observation enregistrée ou archive identifiée).
    public private(set) var weather: WeatherSnapshot?
    public private(set) var weatherOrigin: SessionWeatherOrigin?
    public private(set) var vo2max: VO2maxInfo?
    /// true pendant le chargement progressif des sections avancées.
    public private(set) var isLoading: Bool = false

    private let store: SessionStore
    private let history: WatchHistoryProvider
    private let settingsStore: AppSettingsStore
    private let sync: SyncCoordinator
    private let enricher: HealthWorkoutEnricher
    /// Réglages persistés mémoïsés (invalider via `reload_settings()`).
    private var cachedSettings: AppSettings?

    public init(
        store: SessionStore,
        history: WatchHistoryProvider,
        settingsStore: AppSettingsStore,
        sync: SyncCoordinator,
        enricher: HealthWorkoutEnricher = HealthWorkoutEnricher()
    ) {
        self.store = store
        self.history = history
        self.settingsStore = settingsStore
        self.sync = sync
        self.enricher = enricher
    }

    /// Zones cardiaques en vigueur (réglages persistés localement) : utilisées
    /// pour les zones des activités importées.
    public var zones: HeartRateZones {
        current_settings().heartRateZones
    }

    /// Invalide les réglages mémoïsés (appelé à la réception de nouveaux
    /// réglages depuis l'iPhone).
    public func reload_settings() {
        cachedSettings = nil
    }

    /// Charge le détail d'une entrée de façon progressive : état de base
    /// immédiat depuis le cache, puis analyse/enrichissement/météo.
    public func load_detail(for entry: HistoryEntry) async {
        currentEntryID = entry.id
        reset_state()
        switch entry {
        case .session(let session):
            load_cached_session_state(session)
        case .healthWorkout(let workout):
            load_cached_workout_state(workout)
        }
        isLoading = true
        switch entry {
        case .session(let session):
            await load_session_details(session)
        case .healthWorkout(let workout):
            await load_workout_details(workout)
        }
        if currentEntryID == entry.id { isLoading = false }
    }

    /// Analyse reçue de l'iPhone (lien actif) : mise en cache + application si
    /// c'est bien la séance dont le détail est affiché.
    public func apply_received_analysis(sessionID: UUID, analysis received: SessionAnalysis) {
        guard received.sessionId == sessionID, received.version == SessionAnalysis.currentVersion else { return }
        history.save_analysis(sessionID: sessionID, received)
        let entryID = "session-" + sessionID.uuidString
        if currentEntryID == entryID {
            analysis = received
        }
    }

    // MARK: - État de base (immédiat, hors ligne)

    private func reset_state() {
        analysis = nil
        enrichment = nil
        weather = nil
        weatherOrigin = nil
        vo2max = nil
    }

    private func load_cached_session_state(_ session: RunningSession) {
        if let cached = history.cached_analysis(for: session.id), cached.is_current(for: session) {
            analysis = cached
        }
        let savedWeather = session.weather.isEmpty ? store.load_weather(for: session.id) : session.weather
        if let snapshot = SessionDetailPresenter.closest_recorded_observation(savedWeather, reference: session.startDate) {
            weather = snapshot
            weatherOrigin = snapshot.source == .openMeteoArchive ? .archive : .recorded
        }
    }

    private func load_cached_workout_state(_ workout: HealthWorkout) {
        enrichment = history.cached_enrichment(for: workout.id)
        if let snapshot = workout.weatherMetadata {
            weather = snapshot
            weatherOrigin = .recorded
        } else if let id = UUID(uuidString: workout.id), let snapshot = store.load_weather(for: id).first {
            weather = snapshot
            weatherOrigin = .archive
        }
    }

    // MARK: - Chargement progressif

    private func load_session_details(_ session: RunningSession) async {
        if analysis == nil {
            let computed = compute_local_analysis(session)
            analysis = computed
            history.save_analysis(sessionID: session.id, computed)
        }
        // Enrichissement via l'iPhone quand disponible (réponse asynchrone) ;
        // sans lien actif la demande est ignorée et le calcul local suffit.
        sync.request_analysis(ids: [session.id])
        if session.vo2maxAtDate == nil {
            let measured = await enricher.fetch_vo2max(reference: session.endDate)
            guard currentEntryID == "session-" + session.id.uuidString else { return }
            vo2max = measured
        }
        if weather == nil {
            await load_archive_weather(id: session.id, referenceDate: session.startDate, firstPoint: session.gpsPoints.first)
        }
    }

    private func load_workout_details(_ workout: HealthWorkout) async {
        if enrichment == nil || enrichment?.runningMetrics == nil {
            let endDate = workout.endDate
            let fetched = await enricher.fetch_enrichment(workoutID: workout.id, startDate: workout.startDate, endDate: endDate)
            history.save_enrichment(fetched)
            guard currentEntryID == "workout-" + workout.id else { return }
            enrichment = fetched
        }
        if weather == nil {
            var routePoints: [GPSSample] = workout.routePoints
            if let enrichmentRoute = enrichment?.routePoints, enrichmentRoute.count >= 2 {
                routePoints = enrichmentRoute
            }
            if let id = UUID(uuidString: workout.id) {
                await load_archive_weather(id: id, referenceDate: workout.startDate, firstPoint: routePoints.first)
            }
        }
    }

    /// Météo historique Open-Meteo (identifiée comme archive) : requête réseau
    /// silencieuse, jamais la météo actuelle à la place d'une observation.
    private func load_archive_weather(id: UUID, referenceDate: Date, firstPoint: GPSSample?) async {
        if let firstPoint {
            let snapshot = await ArchiveWeatherService.fetch_closest(
                latitude: firstPoint.latitude,
                longitude: firstPoint.longitude,
                referenceDate: referenceDate
            )
            if let snapshot {
                try? store.save_weather([snapshot], for: id)
                guard currentEntryID == "session-" + id.uuidString || currentEntryID == "workout-" + id.uuidString else { return }
                weather = snapshot
                weatherOrigin = .archive
            }
        }
    }

    // MARK: - Calcul local (calculateurs partagés, aucune duplication)

    /// Analyse locale d'une séance : même orchestrateur pur que l'iPhone,
    /// avec les réglages persistés sur la montre (autonomie).
    private func compute_local_analysis(_ session: RunningSession) -> SessionAnalysis {
        let settings = current_settings()
        let parameters = SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            trimpGender: settings.trimpGender
        )
        return SessionAnalysisCalculator.compute(session: session, parameters: parameters)
    }

    private func current_settings() -> AppSettings {
        if let cached = cachedSettings {
            return cached
        }
        var result = AppSettings()
        if let stored = settingsStore.load() {
            result = stored
        }
        cachedSettings = result
        return result
    }
}
