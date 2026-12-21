#if os(watchOS)
import Foundation
import HealthKit
import WatchKit
import Network
import WatchConnectivity
import MediaPlayer

/// Moteur de séance : machine à états indépendante des vues SwiftUI.
/// Orchestre HealthKit (cardio, calories, puissance, pas), le chronométrage actif,
/// les pauses, les snapshots de récupération et l'assemblage de la RunningSession finale.
/// Isolé sur l'acteur principal : aucun état mutable partagé entre threads.
@MainActor
@Observable
public final class WorkoutEngine: NSObject {

    public private(set) var state: WorkoutState = .idle
    /// Métriques temps réel publiées vers l'interface (~1 Hz + événements).
    public private(set) var liveMetrics = LiveMetrics()
    /// Séance en cours (agrégat vivant ; sert aussi de contenu des snapshots).
    public private(set) var currentSession: RunningSession?
    /// true si un snapshot de séance non finalisée est présent sur le disque.
    public private(set) var hasPendingSnapshot = false
    private var unsavedFinalSession: RunningSession?
    /// Dernière séance finalisée (affichée à l'écran de fin, vidée par reset).
    public private(set) var lastCompletedSession: RunningSession?
    /// Appelé après chaque persistance locale (finalisation ou récupération) :
    /// sert à republier le manifeste de synchronisation.
    public var on_session_persisted: (() -> Void)?
    /// Instantané live de la séance en cours (~5 s + finalisation), pour l'onglet Course iPhone.
    public var on_live_snapshot: ((LiveSessionSnapshot) -> Void)?

    private var settings: AppSettings
    private let store: SessionStore
    /// Séances accusées réceptionnées par l'iPhone : seules les autres (non
    /// synchronisées) sont protégées du trim local (IW-01-C01).
    private let syncedTracker = SyncedSessionTracker()
    private let healthStore: HKHealthStore
    private let locationService: LocationService
    private let compassService: CompassService
    private let weatherService: WatchWeatherService
    private var headingTracker: HeadingTracker
    private var lastWeatherFetch: Date?
    private var workoutService: HealthKitWorkoutService?
    private var gpsFilter: GPSPointFilter
    private var weatherTask: Task<Void, Never>?

    // Chronométrage actif (hors pauses).
    private var startDate: Date?
    private var lastResumeDate: Date?
    private var pausedSince: Date?
    private var inActiveSegment = false
    private var accumulatedActiveSeconds: TimeInterval = 0

    // Accumulateurs pour calculs dérivés.
    private var paceTracker: PaceTracker
    private var lastStrideSample: MetricSample?
    private var lastStrideDistance: Double?
    private var lastDistancePoint: (date: Date, distance: Double)?
    private var maxSpeedMs: Double = 0

    private var tickerTask: Task<Void, Never>?
    private var snapshotTask: Task<Void, Never>?
    // Connectivité et médias (schéma v2) : échantillonnage raisonné pendant la séance.
    private var connectivityMonitor = ConnectivityMonitor()
    private var connectivityTask: Task<Void, Never>?
    private var mediaTask: Task<Void, Never>?
    /// Pas cumulés estimés (Δdistance / longueur de pas), cohérents avec la cadence.
    private var accumulatedSteps: Double = 0
    /// Signature du média observé courant (titre|artiste) pour détecter les changements.
    private var lastMediaSignature: String?
    // Dénivelé positif incrémental (même deadband 2 m qu'ElevationAnalyzer).
    private var elevationReferenceMeters: Double?
    private var accumulatedElevationGainMeters: Double = 0

    public init(
        settings: AppSettings,
        store: SessionStore = SessionStore(),
        locationService: LocationService = LocationService(),
        compassService: CompassService = CompassService(),
        weatherService: WatchWeatherService = WatchWeatherService()
    ) {
        self.settings = settings
        self.store = store
        self.healthStore = HKHealthStore()
        self.locationService = locationService
        self.compassService = compassService
        self.weatherService = weatherService
        self.headingTracker = HeadingTracker()
        self.gpsFilter = GPSPointFilter(
            maxAccuracyMeters: settings.maxGPSErrorMeters,
            maxPlausibleSpeedMs: settings.maxPlausibleSpeedMs,
            jumpToleranceFactor: settings.jumpToleranceFactor,
            gapThresholdSeconds: settings.gpsGapThresholdSeconds
        )
        self.paceTracker = PaceTracker(
            windowSeconds: settings.paceWindowSeconds,
            minDistanceMeters: settings.paceMinDistanceMeters
        )
        super.init()
        wire_location_service()
        wire_compass_service()
        hasPendingSnapshot = SessionSnapshotStore.load() != nil
    }

    /// Branche le service de localisation sur le moteur (positions → filtre GPS).
    private func wire_location_service() {
        locationService.on_position = { [weak self] sample in
            Task { @MainActor in
                self?.handle_position(sample)
            }
        }
    }

    /// Branche le service boussole sur le moteur (cap brut → suivi lissé).
    private func wire_compass_service() {
        compassService.on_heading = { [weak self] time, heading in
            Task { @MainActor in
                self?.handle_heading(at: time, degrees: heading)
            }
        }
    }

    // MARK: - Démarrage / pause / reprise / arrêt

    /// Démarre une nouvelle course en extérieur (autorisation HealthKit incluse).
    /// Toute erreur (refus, échec de la session système) est portée par `state`.
    public func start_session() async {
        if state == .idle {
            set_state(.preparing)
            do {
                if hasPendingSnapshot && recover_pending_snapshot() == nil {
                    set_state(.error(message: "Impossible de sauvegarder la séance précédente. Réessaie la récupération."))
                    return
                }
                try await HealthKitAuthorization.request_access()
                let service = HealthKitWorkoutService(healthStore: healthStore)
                service.on_sample_batch = { [weak self] batch in
                    Task { @MainActor in
                        self?.handle_sample_batch(batch)
                    }
                }
                service.on_session_state = { [weak self] hkState in
                    Task { @MainActor in
                        self?.handle_session_state(hkState)
                    }
                }
                service.on_session_failed = { [weak self] message in
                    Task { @MainActor in
                        self?.handle_session_failure(message: message)
                    }
                }
                try await service.start()
                workoutService = service
                configure_new_session(at: Date())
            } catch {
                // Le service a déjà arrêté toute session partiellement démarrée.
                set_state(.error(message: error.localizedDescription))
            }
        }
    }

    /// Initialise la séance et les accumulateurs après le démarrage réussi de la session système.
    private func configure_new_session(at now: Date) {
        startDate = now
        lastResumeDate = now
        pausedSince = nil
        inActiveSegment = true
        accumulatedActiveSeconds = 0
        maxSpeedMs = 0
        lastStrideSample = nil
        lastStrideDistance = nil
        lastDistancePoint = nil
        accumulatedSteps = 0
        lastMediaSignature = nil
        elevationReferenceMeters = nil
        accumulatedElevationGainMeters = 0
        paceTracker.reset()
        gpsFilter.reset()
        headingTracker.reset()
        lastWeatherFetch = nil

        // La surveillance batterie est désactivée par défaut sur watchOS : on l'active
        // pour que les lectures de début/fin de séance soient mesurables.
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true

        var newSession = RunningSession(id: UUID(), startDate: now, endDate: now, sourceDevice: Self.source_device_name)
        newSession.heartRateZones = settings.heartRateZones
        newSession.appVersion = app_version_string()
        newSession.deviceInfo = make_device_info()
        newSession.watchBatteryStart = read_watch_battery(at: now)
        currentSession = newSession
        liveMetrics = LiveMetrics()
        set_state(.running)
        start_background_tasks()
        locationService.start()
        compassService.start()
        start_weather_task()
        start_connectivity_task()
        start_media_task()
    }

    /// Met la séance en pause : le chronomètre actif s'arrête, la distance ne progresse plus.
    public func pause_session() {
        if state == .running {
            close_active_segment(at: Date())
            pausedSince = Date()
            workoutService?.pause()
            locationService.stop()
            compassService.stop()
            liveMetrics.isPaused = true
            set_state(.paused)
            save_snapshot_now()
        }
    }

    /// Reprend la séance après une pause.
    public func resume_session() {
        if state == .paused {
            let now = Date()
            if let pausedSince {
                currentSession?.pauses.append(PauseInterval(start: pausedSince, end: now))
            }
            pausedSince = nil
            // Ne jamais mesurer l'allure/la cadence à travers une pause.
            paceTracker.reset()
            lastStrideSample = nil
            lastStrideDistance = nil
            lastDistancePoint = nil
            liveMetrics.currentPaceSecPerKm = nil
            liveMetrics.cadenceSpm = nil
            lastResumeDate = now
            inActiveSegment = true
            workoutService?.resume()
            locationService.start()
            compassService.start()
            liveMetrics.isPaused = false
            set_state(.resuming)
        }
    }

    /// Commande reçue de l'iPhone (onglet Course) : pause, reprise ou arrêt.
    /// Les transitions restent bornées par la machine à états (commande hors état = ignorée).
    public func handle_command(_ action: SyncCommandAction) {
        switch action {
        case .pause:
            pause_session()
        case .resume:
            resume_session()
        case .stop:
            Task {
                await self.end_session()
            }
        }
    }

    /// Termine proprement la séance : session HealthKit, statistiques, sauvegarde.
    public func end_session() async {
        if state == .running || state == .paused {
            let now = Date()
            if state == .paused {
                if let pauseStart = pausedSince {
                    currentSession?.pauses.append(PauseInterval(start: pauseStart, end: now))
                    pausedSince = nil
                }
            }
            close_active_segment(at: now)
            stop_background_tasks()
            set_state(.ending)
            do {
                let workout = try await workoutService?.end()
                finalize_session(workout: workout, end: now, interrupted: false)
            } catch {
                // Les données collectées sont conservées même si la finalisation HealthKit échoue.
                finalize_session(workout: nil, end: now, interrupted: true)
            }
        }
    }

    /// Réinitialise le moteur après un état terminal (completed / interrupted / error).
    public func reset() {
        if !state.is_active && state != .idle {
            set_state(.idle)
            lastCompletedSession = nil
        }
    }

    // MARK: - Historique et paramètres

    /// Toutes les séances persistées, plus récentes d'abord (écran historique).
    public func load_sessions() -> [RunningSession] {
        store.load_all()
    }

    /// Applique des paramètres reçus de l'iPhone (zones cardiaques en particulier).
    /// N'affecte pas la séance en cours : ses zones sont figées au démarrage.
    public func apply_settings(_ newSettings: AppSettings) {
        settings = newSettings
    }

    /// Accusé de réception d'une séance par l'iPhone (synchro) : la séance n'est
    /// plus « en attente de transfert » et redevient éligible au trim local.
    public func mark_session_acked(_ id: UUID) {
        syncedTracker.mark_acked(id)
    }

    /// Identifiants locaux protégés du trim : les séances non encore chez l'iPhone.
    private func protected_session_ids() -> Set<UUID> {
        let localIDs = Set(store.load_all().map { $0.id })
        return localIDs.subtracting(syncedTracker.acked_ids())
    }

    // MARK: - Récupération après crash / interruption système

    /// Snapshot de la dernière séance non finalisée (nil si aucune).
    public var pending_snapshot: RunningSession? {
        unsavedFinalSession ?? SessionSnapshotStore.load()
    }

    /// Abandonne le snapshot en attente.
    public func discard_pending_snapshot() {
        SessionSnapshotStore.remove()
        unsavedFinalSession = nil
        hasPendingSnapshot = false
    }

    /// Récupère le snapshot comme séance interrompue et le persiste durablement.
    @discardableResult
    public func recover_pending_snapshot() -> RunningSession? {
        var result: RunningSession?
        if let loaded = pending_snapshot {
            var session = loaded
            if session.completedAt == nil { session.isInterrupted = true }
            session.totalDuration = max(0, session.endDate.timeIntervalSince(session.startDate))
            session.gpsQuality = GPSQualityAssessor.assess(
                points: session.gpsPoints,
                rejectedCount: session.rejectedPointCount,
                gaps: session.gpsGaps
            )
            StatsAggregator.apply_statistics(to: &session)
            do {
                try store.save(session)
                store.trim_to(limit: 20, protectedIDs: protected_session_ids())
                SessionSnapshotStore.remove()
                unsavedFinalSession = nil
                hasPendingSnapshot = false
                on_session_persisted?()
                result = session
            } catch {
                // Aucun effacement : l'utilisateur peut retenter la récupération.
                hasPendingSnapshot = true
            }
        }
        return result
    }

    // MARK: - Flux d'échantillons

    private func handle_sample_batch(_ batch: HKSampleBatch) {
        if state == .running || state == .paused {
            ingest_samples(batch)
        }
    }

    /// Position brute reçue du service de localisation : filtrage puis tracé + qualité GPS.
    /// La distance affichée reste issue des échantillons système (HealthKit), plus lisse.
    private func handle_position(_ sample: GPSSample) {
        if state == .running {
            let outcome = gpsFilter.ingest(sample)
            switch outcome {
            case .accepted:
                append_gps_point(sample)
            case .rejected:
                sync_gps_counters()
            }
        }
    }

    private func append_gps_point(_ sample: GPSSample) {
        if var session = currentSession {
            session.gpsPoints.append(sample)
            currentSession = session
        }
        liveMetrics.lastPosition = sample
        accumulate_elevation_gain(sample)
        sync_gps_counters()
    }

    /// Dénivelé positif incrémental : référence glissante avec deadband 2 m
    /// (même algorithme qu'ElevationAnalyzer), alimente la page Performance.
    private func accumulate_elevation_gain(_ sample: GPSSample) {
        guard sample.hasValidAltitude else {
            elevationReferenceMeters = nil
            return
        }
        let altitude = sample.altitude
        if let reference = elevationReferenceMeters {
            if altitude > reference + ElevationAnalyzer.deadbandMeters {
                accumulatedElevationGainMeters += altitude - reference
                elevationReferenceMeters = altitude
            } else if altitude < reference - ElevationAnalyzer.deadbandMeters {
                elevationReferenceMeters = altitude
            }
        } else {
            elevationReferenceMeters = altitude
        }
        liveMetrics.elevationGainMeters = accumulatedElevationGainMeters
    }

    /// Copie les compteurs du filtre dans la séance courante (capturés par les snapshots).
    private func sync_gps_counters() {
        if var session = currentSession {
            session.rejectedPointCount = gpsFilter.rejectedCount
            session.gpsGaps = gpsFilter.gaps
            currentSession = session
        }
    }

    // MARK: - Boussole et météo

    /// Cap brut reçu du service boussole : lissage + fiabilité publiés dans les métriques.
    private func handle_heading(at time: Date, degrees: Double) {
        if state == .running {
            headingTracker.feed(headingDegrees: degrees, at: time)
            let reading = headingTracker.reading(now: time)
            liveMetrics.headingDegrees = reading.headingDegrees
            liveMetrics.headingReliable = reading.isReliable
        }
    }

    /// Boucle météo : récupère une observation toutes les `weatherRefreshMinutes`,
    /// uniquement en cours de course et quand une position GPS est connue.
    private func start_weather_task() {
        weatherTask?.cancel()
        weatherTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if let self {
                    self.refresh_weather_if_due()
                }
            }
        }
    }

    private func stop_weather_task() {
        weatherTask?.cancel()
        weatherTask = nil
    }

    private func refresh_weather_if_due() {
        if state == .running {
            if let position = liveMetrics.lastPosition {
                let now = Date()
                var isDue = true
                if let lastFetch = lastWeatherFetch {
                    isDue = now.timeIntervalSince(lastFetch) >= TimeInterval(settings.weatherRefreshMinutes * 60)
                }
                if isDue {
                    fetch_weather(latitude: position.latitude, longitude: position.longitude)
                }
            }
        }
    }

    private func fetch_weather(latitude: Double, longitude: Double) {
        Task { [weak self] in
            if let self {
                do {
                    let snapshot = try await self.weatherService.fetch_current(latitude: latitude, longitude: longitude)
                    self.apply_weather_snapshot(snapshot)
                } catch {
                    // Météo indisponible : aucune donnée n'est inventée, on réessaiera au prochain cycle.
                }
            }
        }
    }

    /// Enregistre l'observation dans la séance et la publie (avec son horodatage).
    private func apply_weather_snapshot(_ snapshot: WeatherSnapshot) {
        if state == .running || state == .paused {
            if var session = currentSession {
                session.weather.append(snapshot)
                currentSession = session
            }
            liveMetrics.latestWeather = snapshot
            lastWeatherFetch = snapshot.fetchedAt
        }
    }

    private func ingest_samples(_ batch: HKSampleBatch) {
        if state == .running {
            if var session = currentSession {
                if let heartRate = batch.heartRateBpm, heartRate > 0 {
                    session.heartRateSamples.append(MetricSample(timestamp: batch.date, value: heartRate))
                }
                if let power = batch.powerWatts, power >= 0 {
                    session.powerSamples.append(MetricSample(timestamp: batch.date, value: power))
                }
                update_cadence(batch: batch, session: &session)
                update_distance(batch: batch, session: &session)
                sync_session_live_values(&session)
                currentSession = session
            }
        }
        // Métriques affichées : dernières valeurs connues, même pendant la pause.
        if let heartRate = batch.heartRateBpm {
            liveMetrics.heartRateBpm = heartRate
            liveMetrics.zoneIndex = settings.heartRateZones.zone_index(for_bpm: heartRate)
        }
        if let power = batch.powerWatts {
            liveMetrics.powerWatts = power
        }
        // Calories actives : somme HealthKit depuis le début de la séance (cumul direct).
        if let energy = batch.activeEnergyKcal {
            liveMetrics.activeEnergyKcal = energy
        }
        update_live_cadence()
        liveMetrics.elapsedActiveSeconds = active_elapsed(now: batch.date)
        liveMetrics.currentPaceSecPerKm = paceTracker.currentPaceSecPerKm
        liveMetrics.avgPaceSecPerKm = RunningMath.pace_sec_per_km(
            active_seconds: liveMetrics.elapsedActiveSeconds,
            distance_meters: liveMetrics.distanceMeters
        )
    }

    /// Cadence calculée depuis la longueur de pas et la distance (pas de type natif cadence course).
    /// Alimente aussi les séries v2 : longueurs de pas brutes et pas cumulés.
    private func update_cadence(batch: HKSampleBatch, session: inout RunningSession) {
        if let strideLength = batch.strideLengthMeters, strideLength > 0 {
            session.strideLengthSamples.append(MetricSample(timestamp: batch.date, value: strideLength))
            if let lastStride = lastStrideSample, let distance = batch.distanceMeters, let lastDistance = lastStrideDistance {
                let interval = batch.date.timeIntervalSince(lastStride.timestamp)
                let distanceDelta = distance - lastDistance
                if let cadence = CadenceCalculator.cadence_spm(
                    step_length_meters: strideLength,
                    distance_delta_meters: distanceDelta,
                    interval_seconds: interval
                ) {
                    session.cadenceSamples.append(MetricSample(timestamp: batch.date, value: cadence))
                }
                // Pas cumulés : même relation que la cadence (Δdistance / longueur de pas).
                if distanceDelta > 0 {
                    accumulatedSteps += distanceDelta / strideLength
                    session.stepCountSamples.append(MetricSample(timestamp: batch.date, value: accumulatedSteps))
                }
            }
            lastStrideSample = MetricSample(timestamp: batch.date, value: strideLength)
            lastStrideDistance = batch.distanceMeters
        }
    }

    /// Distance cumulée système (échantillon HealthKit) + allure glissante + vitesse max plausible.
    /// Le tracé GPS (carte, qualité) est géré séparément dans handle_position.
    private func update_distance(batch: HKSampleBatch, session: inout RunningSession) {
        if let distance = batch.distanceMeters {
            // Série horodatée de distance : base de l'interpolation des splits.
            session.distanceSamples.append(MetricSample(timestamp: batch.date, value: distance))
            session.distanceMeters = distance
            liveMetrics.distanceMeters = distance
            let relativeTime = batch.date.timeIntervalSince(startDate ?? batch.date)
            paceTracker.add_point(time: relativeTime, distance: distance)
            if let last = lastDistancePoint {
                let interval = batch.date.timeIntervalSince(last.date)
                if interval > 0 {
                    let speed = (distance - last.distance) / interval
                    // Seules les vitesses plausibles comptent pour le record (sautes GPS écartés).
                    if speed > 0 && speed <= 15 {
                        maxSpeedMs = max(maxSpeedMs, speed)
                    }
                }
            }
            lastDistancePoint = (date: batch.date, distance: distance)
        }
    }

    /// Cadence affichée : dernier échantillon exploitable de la séance (jamais estimé).
    private func update_live_cadence() {
        var currentCadence: Double?
        if let session = currentSession {
            for sample in session.cadenceSamples.reversed() {
                if sample.value > 0 {
                    currentCadence = sample.value
                    break
                }
            }
        }
        liveMetrics.cadenceSpm = currentCadence
    }

    private func sync_session_live_values(_ session: inout RunningSession) {
        session.activeDuration = active_elapsed(now: Date())
        session.endDate = Date()
    }

    // MARK: - Horloge et snapshots

    private func start_background_tasks() {
        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if let self {
                    if self.state == .running {
                        self.tick()
                    }
                }
            }
        }
        snapshotTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if let self {
                    if self.state == .running || self.state == .paused {
                        self.save_snapshot_now()
                        self.publish_live_snapshot()
                    }
                }
            }
        }
    }

    private func stop_background_tasks() {
        tickerTask?.cancel()
        tickerTask = nil
        snapshotTask?.cancel()
        snapshotTask = nil
        stop_connectivity_task()
        stop_media_task()
    }

    // MARK: - Connectivité et médias (schéma v2)

    /// Échantillonne la connectivité toutes les 60 s pendant la séance (~1/min).
    private func start_connectivity_task() {
        connectivityMonitor.stop()
        connectivityMonitor.start()
        connectivityTask?.cancel()
        connectivityTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if let self {
                    self.sample_connectivity(now: Date())
                }
            }
        }
    }

    private func stop_connectivity_task() {
        connectivityTask?.cancel()
        connectivityTask = nil
        connectivityMonitor.stop()
    }

    /// Instantané des canaux réseau + lien Watch–iPhone dans la séance courante.
    private func sample_connectivity(now: Date) {
        if state == .running || state == .paused {
            if var session = currentSession {
                var wifiConnected = false
                var cellularConnected = false
                var internetAvailable = false
                var pathDescription: String?
                if let path = connectivityMonitor.current_path() {
                    wifiConnected = path.usesInterfaceType(.wifi)
                    cellularConnected = path.usesInterfaceType(.cellular)
                    internetAvailable = path.status == .satisfied && (wifiConnected || cellularConnected)
                    if path.status == .satisfied {
                        if wifiConnected {
                            pathDescription = "wifi"
                        } else if cellularConnected {
                            pathDescription = "cellular"
                        } else {
                            pathDescription = "autre"
                        }
                    } else {
                        pathDescription = "aucun"
                    }
                }
                // Publiée vers l'écran live : mention « sans réseau » sur la page Navigation.
                liveMetrics.networkAvailable = internetAvailable
                var linkReachable: Bool?
                if WCSession.isSupported() {
                    linkReachable = WCSession.default.isReachable
                }
                let sample = ConnectivitySample(
                    timestamp: now,
                    wifiConnected: wifiConnected,
                    cellularConnected: cellularConnected,
                    internetAvailable: internetAvailable,
                    watchLinkReachable: linkReachable,
                    pathDescription: pathDescription
                )
                session.connectivitySamples.append(sample)
                currentSession = session
            }
        }
    }

    /// Polling du centre Now Playing toutes les 15 s : seuls les médias réellement
    /// observés sont conservés (la lecture des autres apps n'est pas exposée sur iOS/watchOS).
    private func start_media_task() {
        mediaTask?.cancel()
        mediaTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if let self {
                    self.poll_media(now: Date())
                }
            }
        }
    }

    private func stop_media_task() {
        mediaTask?.cancel()
        mediaTask = nil
    }

    /// Observe l'info Now Playing courante : un changement ferme l'événement précédent
    /// et en ouvre un nouveau ; l'absence d'info ferme l'événement encore ouvert.
    private func poll_media(now: Date) {
        if state == .running || state == .paused {
            if var session = currentSession {
                let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
                if let info {
                    let title = info[MPMediaItemPropertyTitle] as? String
                    let artist = info[MPMediaItemPropertyArtist] as? String
                    let album = info[MPMediaItemPropertyAlbumTitle] as? String
                    let signature = [title ?? "", artist ?? ""].joined(separator: "|")
                    if signature != lastMediaSignature {
                        close_open_media_event(&session, at: now)
                        let event = MediaEvent(
                            observedAt: now,
                            endedAt: nil,
                            title: title,
                            artist: artist,
                            album: album,
                            mediaKind: media_kind(from: info),
                            playState: "observed",
                            source: "mpnowplaying-center",
                            reliabilityNote: "Centre Now Playing de l'app ; lecture des autres apps non exposée."
                        )
                        session.mediaEvents.append(event)
                        lastMediaSignature = signature
                    }
                } else {
                    // Plus d'info Now Playing : on ferme l'événement encore ouvert.
                    if !session.mediaEvents.isEmpty {
                        close_open_media_event(&session, at: now)
                        lastMediaSignature = nil
                    }
                }
                currentSession = session
            }
        }
    }

    /// Ferme l'événement média ouvert (le dernier de la liste) à l'instant donné.
    private func close_open_media_event(_ session: inout RunningSession, at date: Date) {
        if !session.mediaEvents.isEmpty {
            var events = session.mediaEvents
            let lastIndex = events.count - 1
            if events[lastIndex].endedAt == nil {
                events[lastIndex] = MediaEvent(
                    observedAt: events[lastIndex].observedAt,
                    endedAt: date,
                    title: events[lastIndex].title,
                    artist: events[lastIndex].artist,
                    album: events[lastIndex].album,
                    mediaKind: events[lastIndex].mediaKind,
                    playState: events[lastIndex].playState,
                    source: events[lastIndex].source,
                    reliabilityNote: events[lastIndex].reliabilityNote
                )
                session.mediaEvents = events
            }
        }
    }

    /// Nature du média déduite du type réellement présent dans l'info (sinon "unknown").
    /// Deux jeux de clés possibles selon qui a posé l'info Now Playing.
    private func media_kind(from info: [String: Any]) -> String {
        var result = "unknown"
        var rawType: NSNumber?
        if let fromItem = info[MPMediaItemPropertyMediaType] as? NSNumber {
            rawType = fromItem
        }
        if rawType == nil {
            if let fromNowPlaying = info[MPNowPlayingInfoPropertyMediaType] as? NSNumber {
                rawType = fromNowPlaying
            }
        }
        if let rawType {
            let typeValue = rawType.uintValue
            if typeValue & MPMediaType.podcast.rawValue != 0 {
                result = "podcast"
            } else if typeValue & MPMediaType.music.rawValue != 0 {
                result = "music"
            } else if typeValue & MPMediaType.audioBook.rawValue != 0 {
                result = "audiobook"
            }
        }
        return result
    }

    // MARK: - Métadonnées appareil et batterie

    /// Métadonnées matérielles réellement accessibles depuis la montre ;
    /// le modèle iPhone n'est pas exposé sur watchOS (nil, jamais déduit).
    private func make_device_info() -> DeviceInfo {
        let device = WKInterfaceDevice.current()
        let bundleInfo = Bundle.main.infoDictionary
        var appVersion: String?
        if let short = bundleInfo?["CFBundleShortVersionString"] as? String {
            appVersion = short
        }
        var appBuild: String?
        if let build = bundleInfo?["CFBundleVersion"] as? String {
            appBuild = build
        }
        return DeviceInfo(
            watchModel: device.model,
            watchOSVersion: device.systemVersion,
            phoneModel: nil,
            phoneOSVersion: nil,
            appVersion: appVersion,
            appBuild: appBuild,
            gpsSource: "watch",
            // La détection des capteurs externes Bluetooth n'est pas exposée sur watchOS.
            externalSensorsDetected: false
        )
    }

    /// Version marketing de l'app (nil si absente de l'info.plist).
    private func app_version_string() -> String? {
        let bundleInfo = Bundle.main.infoDictionary
        return bundleInfo?["CFBundleShortVersionString"] as? String
    }

    /// Lecture batterie de la montre : niveau système 0...1 (−1 si inconnu), état de charge.
    private func read_watch_battery(at date: Date) -> BatteryReading {
        let device = WKInterfaceDevice.current()
        var percent: Double?
        if device.batteryLevel >= 0 {
            percent = Double(device.batteryLevel) * 100
        }
        let isCharging = device.batteryState == .charging
        return BatteryReading(percent: percent, isCharging: isCharging, timestamp: date)
    }

    /// Battement 1 Hz : horloge active + série d'allure pour le graphique.
    private func tick() {
        let now = Date()
        liveMetrics.elapsedActiveSeconds = active_elapsed(now: now)
        liveMetrics.avgPaceSecPerKm = RunningMath.pace_sec_per_km(
            active_seconds: liveMetrics.elapsedActiveSeconds,
            distance_meters: liveMetrics.distanceMeters
        )
        if state == .running {
            paceTracker.expire_if_stale(at: now.timeIntervalSince(startDate ?? now))
            liveMetrics.currentPaceSecPerKm = paceTracker.currentPaceSecPerKm
        }
        if var session = currentSession {
            session.activeDuration = liveMetrics.elapsedActiveSeconds
            session.endDate = now
            if state == .running, let pace = paceTracker.currentPaceSecPerKm {
                session.paceSamples.append(MetricSample(timestamp: now, value: pace))
            }
            currentSession = session
        }
    }

    private func save_snapshot_now() {
        if let session = currentSession {
            do {
                try SessionSnapshotStore.save(session)
                hasPendingSnapshot = true
            } catch {
                // Ne pas déclarer un snapshot persistant qui n'a pas été écrit.
            }
        }
    }

    /// Publie l'instantané live vers l'iPhone (données réelles du moteur uniquement).
    private func publish_live_snapshot() {
        if let session = currentSession {
            let position = liveMetrics.lastPosition
            // Cadence courante : dernier échantillon exploitable (jamais estimé).
            var currentCadence: Double?
            for sample in session.cadenceSamples.reversed() {
                if sample.value > 0 {
                    currentCadence = sample.value
                    break
                }
            }
            var currentSteps: Double?
            if accumulatedSteps > 0 {
                currentSteps = accumulatedSteps
            }
            let battery = read_watch_battery(at: Date())
            let snapshot = LiveSessionSnapshot(
                sessionID: session.id,
                state: live_state_name,
                timestamp: Date(),
                elapsedActiveSeconds: liveMetrics.elapsedActiveSeconds,
                distanceMeters: session.distanceMeters,
                currentPaceSecPerKm: liveMetrics.currentPaceSecPerKm,
                avgPaceSecPerKm: liveMetrics.avgPaceSecPerKm,
                heartRateBpm: liveMetrics.heartRateBpm,
                zoneIndex: liveMetrics.zoneIndex,
                powerWatts: liveMetrics.powerWatts,
                isPaused: state == .paused,
                latitude: position?.latitude,
                longitude: position?.longitude,
                cadenceSpm: currentCadence,
                totalSteps: currentSteps,
                watchBatteryPercent: battery.percent,
                temperatureCelsius: liveMetrics.latestWeather?.temperatureCelsius
            )
            on_live_snapshot?(snapshot)
        }
    }

    /// Nom d'état simplifié pour l'instantané live ("running", "paused", "ended").
    private var live_state_name: String {
        if state == .paused {
            return "paused"
        }
        if state == .running || state == .resuming {
            return "running"
        }
        return "ended"
    }

    /// Instantané live final publié après finalisation : informe l'iPhone que la séance est terminée.
    private func publish_final_live_snapshot(session: RunningSession, end: Date) {
        let position = session.gpsPoints.last
        let snapshot = LiveSessionSnapshot(
            sessionID: session.id,
            state: "ended",
            timestamp: end,
            elapsedActiveSeconds: session.activeDuration,
            distanceMeters: session.distanceMeters,
            currentPaceSecPerKm: nil,
            avgPaceSecPerKm: session.avgPaceSecPerKm,
            heartRateBpm: session.endHeartRate,
            zoneIndex: nil,
            powerWatts: nil,
            isPaused: false,
            latitude: position?.latitude,
            longitude: position?.longitude
        )
        on_live_snapshot?(snapshot)
    }

    // MARK: - États et chronométrage

    private func set_state(_ newState: WorkoutState) {
        if WorkoutStateMachine.can_transition(from: state, to: newState) {
            state = newState
        }
    }

    private func close_active_segment(at date: Date) {
        if inActiveSegment, let lastResumeDate {
            accumulatedActiveSeconds += max(0, date.timeIntervalSince(lastResumeDate))
            inActiveSegment = false
        }
    }

    private func active_elapsed(now: Date) -> TimeInterval {
        var total = accumulatedActiveSeconds
        if inActiveSegment, let lastResumeDate {
            total += max(0, now.timeIntervalSince(lastResumeDate))
        }
        return total
    }

    // MARK: - Finalisation

    private func finalize_session(workout: HKWorkout?, end: Date, interrupted: Bool) {
        locationService.stop()
        compassService.stop()
        stop_weather_task()
        stop_connectivity_task()
        stop_media_task()
        if var session = currentSession {
            session.endDate = end
            session.totalDuration = max(0, end.timeIntervalSince(session.startDate))
            session.activeDuration = accumulatedActiveSeconds
            if maxSpeedMs > 0 {
                session.maxSpeedKmh = maxSpeedMs * 3.6
            }
            session.watchBatteryEnd = read_watch_battery(at: end)
            apply_heart_rate_extremes(&session)
            apply_stride_summary(&session)
            close_open_media_event(&session, at: end)
            sync_gps_counters()
            session.gpsQuality = GPSQualityAssessor.assess(
                points: session.gpsPoints,
                rejectedCount: gpsFilter.rejectedCount,
                gaps: gpsFilter.gaps
            )
            if let workout {
                apply_workout_statistics(workout, to: &session)
                // UUID HealthKit de la copie Santé : dédoublonnage de l'historique montre.
                session.healthKitUUID = workout.uuid.uuidString
            }
            StatsAggregator.apply_statistics(to: &session)
            if interrupted {
                session.isInterrupted = true
            } else {
                session.completedAt = end
            }
            do {
                try store.save(session)
            } catch {
                unsavedFinalSession = session
                try? SessionSnapshotStore.save(session)
                hasPendingSnapshot = true
                currentSession = nil
                workoutService = nil
                set_state(.error(message: "Séance non sauvegardée. Récupération disponible."))
                return
            }
            // Règle de la montre : 20 séances consultables, sans jamais supprimer
            // une séance non synchronisée (IW-01-C01).
            store.trim_to(limit: 20, protectedIDs: protected_session_ids())
            SessionSnapshotStore.remove()
            hasPendingSnapshot = false
            lastCompletedSession = session
            currentSession = nil
            workoutService = nil
            on_session_persisted?()
            if interrupted {
                set_state(.interrupted)
            } else {
                set_state(.completed)
            }
            publish_final_live_snapshot(session: session, end: end)
        } else {
            // Séance absente (échec précoce) : on quitte l'état actif sans données.
            if interrupted {
                set_state(.interrupted)
            } else {
                set_state(.idle)
            }
        }
    }

    /// FC de début / fin / minimale depuis la série réelle (jamais inventées).
    private func apply_heart_rate_extremes(_ session: inout RunningSession) {
        let samples = session.heartRateSamples
        if let first = samples.first {
            session.startHeartRate = first.value
        }
        if let last = samples.last {
            session.endHeartRate = last.value
        }
        var minimum: Double?
        for sample in samples {
            if let currentMin = minimum {
                if sample.value < currentMin {
                    minimum = sample.value
                }
            } else {
                minimum = sample.value
            }
        }
        session.minHeartRate = minimum
    }

    /// Totaux foulée v2 : pas cumulés finaux, longueur de pas moyenne, cadence minimale.
    private func apply_stride_summary(_ session: inout RunningSession) {
        if let lastSteps = session.stepCountSamples.last {
            session.totalSteps = lastSteps.value
        }
        if !session.strideLengthSamples.isEmpty {
            var totalLength = 0.0
            for sample in session.strideLengthSamples {
                totalLength += sample.value
            }
            session.avgStepLengthMeters = totalLength / Double(session.strideLengthSamples.count)
        }
        var minCadence: Double?
        for sample in session.cadenceSamples {
            if let currentMin = minCadence {
                if sample.value < currentMin {
                    minCadence = sample.value
                }
            } else {
                minCadence = sample.value
            }
        }
        session.minCadence = minCadence
    }

    /// Calories réelles HealthKit issues du HKWorkout finalisé.
    private func apply_workout_statistics(_ workout: HKWorkout, to session: inout RunningSession) {
        let activeEnergyType = HKQuantityType(.activeEnergyBurned)
        let basalEnergyType = HKQuantityType(.basalEnergyBurned)
        if let active = workout.statistics(for: activeEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            session.activeEnergyKcal = active
        }
        if let basal = workout.statistics(for: basalEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            if let active = session.activeEnergyKcal {
                session.totalEnergyKcal = active + basal
            }
        }
    }

    // MARK: - Événements système

    private func handle_session_state(_ hkState: HKWorkoutSessionState) {
        if hkState == .running {
            // Confirmation du système après une reprise.
            if state == .resuming {
                set_state(.running)
            }
        }
    }

    private func handle_session_failure(message: String) {
        if state.is_active {
            stop_background_tasks()
            // Finalise les données collectées (état .interrupted), puis signale l'erreur.
            finalize_session(workout: nil, end: Date(), interrupted: true)
            set_state(.error(message: message))
        }
    }

    private static var source_device_name: String {
        #if os(watchOS)
        return "watch"
        #else
        return "iphone"
        #endif
    }
}

#endif
