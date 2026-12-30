#if os(watchOS)
import Foundation
import HealthKit
import WatchKit
import Network
import WatchConnectivity
import AVFAudio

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
    private var weatherRequestInFlight = false
    private var lastWeatherAttempt: Date?
    private var workoutService: HealthKitWorkoutService?
    private var pendingStartBatches: [HKSampleBatch] = []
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
    private var cadenceTracker = LiveCadenceTracker()
    private var lastHeartRateAt: Date?
    private var lastPowerAt: Date?
    private var basalEnergyKcal: Double?

    private var tickerTask: Task<Void, Never>?
    private var snapshotTask: Task<Void, Never>?
    // Connectivité et médias (schéma v2) : échantillonnage raisonné pendant la séance.
    private var connectivityMonitor = ConnectivityMonitor()
    private var connectivityTask: Task<Void, Never>?
    private var mediaRecorder = MediaRecorder()
    private var phoneMedia: (media: NowPlaying?, date: Date)?
    private var elevation = ElevationGainTracker()
    /// Séance structurée en cours. Elle avance dans le moteur, écran éteint compris.
    public private(set) var guided: GuidedRun?
    /// Muscles et séries de la séance de musculation en cours.
    public private(set) var strength: StrengthLog?
    /// La fin du repos en cours a déjà été signalée.
    private var restSignaled = false
    /// Mesures d'avant le départ, montrées sur l'écran « Prêt ».
    public private(set) var readyPosition: GPSSample?
    public private(set) var readyHeartRate: MetricSample?
    private var warmService: (service: HealthKitWorkoutService, sport: WorkoutSport)?
    private var heartQuery: HKQuery?
    /// Alerte à montrer : kilomètre franchi ou nouvelle zone.
    public private(set) var notice: WorkoutNotice?
    private var alertTracker = WorkoutAlertTracker()
    /// Écrans masqués depuis la montre ; change pour redessiner la liste.
    private var hiddenRevision = 0
    /// Cap lissé, à part des autres mesures : il change plusieurs fois par seconde
    /// et ne doit redessiner que la boussole.
    public private(set) var heading = HeadingReading(headingDegrees: nil, isReliable: false)
    /// Direction montrée sur les pages de mesures : déplacement en avançant, boussole à l'arrêt.
    public private(set) var direction = HeadingReading(headingDegrees: nil, isReliable: false)
    private var travelHeading = TravelHeading()
    public private(set) var sport = WorkoutSport.run
    /// Tapis ou musculation : ni GPS, ni boussole, ni météo.
    public var isIndoor: Bool { !sport.isOutdoor }
    /// Programme choisi avant le départ.
    public var selectedProgram: WatchPrograms.Item?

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

    #if DEBUG && os(watchOS)
    /// Données synthétiques réservées aux captures du simulateur.
    public func seed_watch_preview() {
        let now = Date()
        let start = now.addingTimeInterval(-1200)
        var sample = RunningSession(id: UUID(), startDate: start, endDate: now, sourceDevice: "watch")
        sample.distanceMeters = 4200
        sample.activeDuration = 1200
        var points: [GPSSample] = []
        var heart: [MetricSample] = [], power: [MetricSample] = []
        for index in 0..<120 {
            let i = Double(index)
            let date = start.addingTimeInterval(i * 10.0)
            let latitude: Double = 46.160 + i * 0.00015
            let longitude: Double = -1.153 + sin(i / 18.0) * 0.004
            let altitude: Double = 14.0 + sin(i / 12.0) * 6.0
            points.append(GPSSample(timestamp: date, latitude: latitude, longitude: longitude,
                                    altitude: altitude, horizontalAccuracy: 5, speedMs: 3.5))
            heart.append(MetricSample(timestamp: date, value: 150.0 + sin(i / 9.0) * 8.0))
            power.append(MetricSample(timestamp: date, value: 240.0 + sin(i / 5.0) * 18.0 + cos(i / 2.0) * 7.0))
        }
        sample.gpsPoints = points
        sample.heartRateSamples = heart
        sample.powerSamples = power
        sample.weather = [WeatherSnapshot(observedAt: start, fetchedAt: start, latitude: 46.16, longitude: -1.15,
            temperatureCelsius: 12, apparentTemperatureCelsius: 10, windSpeedMs: 4, windGustMs: 6.5, windFromDegrees: 240,
            conditionCode: "clear", symbolName: "sun.max", source: .recorded)]
        currentSession = sample
        var live = LiveMetrics()
        live.elapsedActiveSeconds = 1200
        live.distanceMeters = 4200
        live.currentPaceSecPerKm = 280
        live.avgPaceSecPerKm = 286
        live.heartRateBpm = 157
        live.zoneIndex = 3
        live.powerWatts = 246
        live.cadenceSpm = 173
        live.activeEnergyKcal = 260
        live.elevationGainMeters = 12
        live.lastPosition = sample.gpsPoints.last
        // `--preview-heading 60` : autre cap, pour voir la boussole sous tous les vents.
        let course = ProcessInfo.processInfo.arguments.firstIndex(of: "--preview-heading").flatMap { index in
            ProcessInfo.processInfo.arguments.dropFirst(index + 1).first.flatMap(Double.init)
        }
        heading = HeadingReading(headingDegrees: course ?? 177, isReliable: true)
        direction = heading
        let arguments = ProcessInfo.processInfo.arguments
        sport = arguments.contains("--indoor") ? .treadmill : arguments.contains("--walk") ? .walk : arguments.contains("--strength") ? .strength : .run
        sample.activityTypeName = sport.activityName
        if sport == .walk {
            live.distanceMeters = 1_830; live.avgPaceSecPerKm = 656; live.currentPaceSecPerKm = 641; live.heartRateBpm = 104; live.zoneIndex = 1; live.activeEnergyKcal = 96
        } else if sport == .strength {
            live.distanceMeters = 0; live.avgPaceSecPerKm = nil; live.currentPaceSecPerKm = nil; live.heartRateBpm = 132; live.zoneIndex = 2; live.activeEnergyKcal = 148
        }
        if arguments.contains("--watch-notice") { notice = WorkoutNotice(title: tr("Kilomètre 3"), value: "05:12") }
        if sport == .strength {
            var log = StrengthLog(muscles: [.chest, .shoulders, .triceps])
            for index in 0..<3 {
                log.begin(at: start.addingTimeInterval(300 + Double(index) * 170))
                log.finish(at: start.addingTimeInterval(342 + Double(index) * 170), reps: 10, kilos: index == 2 ? 50 : 45)
            }
            if arguments.contains("--set-open") { log.begin(at: now.addingTimeInterval(-42)) }
            else if arguments.contains("--set-rest") {
                log.begin(at: now.addingTimeInterval(-86)); log.finish(at: now.addingTimeInterval(-46), reps: 10, kilos: 50)
            } else { log = StrengthLog(muscles: arguments.contains("--set-none") ? [] : [.chest, .shoulders, .triceps]) }
            strength = log
            sample.strength = log
        }
        currentSession = sample
        if isIndoor { sample.gpsPoints = []; sample.weather = []; live.lastPosition = nil; currentSession = sample }
        if ProcessInfo.processInfo.arguments.contains("guide"),
           let program = TrainingProgram.templates.first,
           var run = GuidedRun(program, zones: .defaults) {
            // Vingt minutes d'échauffement, l'accélération, puis 150 m de la première répétition.
            _ = run.update(.init(seconds: 1_200, meters: 3_300))
            _ = run.update(.init(seconds: 1_500, meters: 4_300))
            live.elapsedActiveSeconds = 1_538
            live.distanceMeters = 4_450
            live.currentPaceSecPerKm = 231
            _ = run.update(.init(seconds: 1_538, meters: 4_450, pace: 231))
            guided = run
        }
        accumulatedActiveSeconds = live.elapsedActiveSeconds
        lastResumeDate = now
        inActiveSegment = true
        live.isPaused = ProcessInfo.processInfo.arguments.contains("--paused")
        liveMetrics = live
        state = live.isPaused ? .paused : .running
    }
    #endif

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

    /// Demande les accès manquants à l'ouverture : le départ n'est plus interrompu.
    public func request_permissions() async {
        try? await HealthKitAuthorization.request_access()
        locationService.request_permission()
        await HealthRouteWriter.shared.flush(store)
    }

    // MARK: - Avant le départ

    /// Allume le GPS et le capteur cardiaque sans enregistrer de séance.
    public func warm_up(_ sport: WorkoutSport) async {
        guard state == .idle else { return }
        if warmService?.sport != sport { cool_down() }
        if sport.isOutdoor { locationService.reportsStandstill = true; locationService.start() }
        guard warmService == nil else { return }
        try? await HealthKitAuthorization.request_access()
        // L'écran a pu être quitté pendant la demande d'accès.
        guard state == .idle, !Task.isCancelled, warmService == nil else { return }
        let service = HealthKitWorkoutService(healthStore: healthStore)
        service.prepare(sport)
        warmService = (service, sport)
        follow_heart()
    }

    /// Éteint les capteurs si la séance n'a pas démarré.
    public func cool_down() {
        warmService?.service.cancel_preparation()
        warmService = nil
        stop_heart()
        readyPosition = nil
        locationService.reportsStandstill = false
        if state == .idle { locationService.stop() }
    }

    private func follow_heart() {
        let type = HKQuantityType(.heartRate), recent = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-30), end: nil)
        let receive: @Sendable (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, (any Error)?) -> Void = { [weak self] query, samples, _, _, _ in
            let id = ObjectIdentifier(query)
            guard let last = (samples as? [HKQuantitySample])?.max(by: { $0.endDate < $1.endDate }),
                  let value = HealthKitSafeUnits.double_value(last.quantity, in: HKUnit.count().unitDivided(by: .minute())) else { return }
            let sample = MetricSample(timestamp: last.endDate, value: value)
            Task { @MainActor in
                guard let self, let current = self.heartQuery, ObjectIdentifier(current) == id else { return }
                if self.readyHeartRate.map({ $0.timestamp < sample.timestamp }) ?? true { self.readyHeartRate = sample }
            }
        }
        let query = HKAnchoredObjectQuery(type: type, predicate: recent, anchor: nil, limit: HKObjectQueryNoLimit, resultsHandler: receive)
        query.updateHandler = receive
        heartQuery = query
        healthStore.execute(query)
    }

    private func stop_heart() {
        if let heartQuery { healthStore.stop(heartQuery) }
        heartQuery = nil
        readyHeartRate = nil
    }

    /// Démarre une séance (autorisation HealthKit incluse).
    /// Toute erreur (refus, échec de la session système) est portée par `state`.
    public func start_session(_ sport: WorkoutSport = .run, muscles: [Muscle] = []) async {
        if state == .idle {
            self.sport = sport
            strength = sport == .strength ? strengthPlan.map(StrengthLog.init(program:)) ?? StrengthLog(muscles: muscles) : nil
            restSignaled = false
            set_state(.preparing)
            pendingStartBatches = []
            do {
                if hasPendingSnapshot && recover_pending_snapshot() == nil {
                    // Les capteurs allumés sur l'écran de départ s'éteignent aussi.
                    cool_down()
                    locationService.stop()
                    set_state(.error(message: tr("Impossible de sauvegarder la séance précédente. Réessaie la récupération.")))
                    return
                }
                try await HealthKitAuthorization.request_access()
                let warm = warmService.flatMap { $0.sport == sport ? $0.service : nil }
                if warm == nil { warmService?.service.cancel_preparation() }
                warmService = nil
                let service = warm ?? HealthKitWorkoutService(healthStore: healthStore)
                // Les callbacks du service arrivent déjà sur MainActor. L'identité
                // protège également des événements d'une séance précédente.
                service.on_sample_batch = { [weak self, weak service] batch in
                    guard let self, let service, self.workoutService === service else { return }
                    self.handle_sample_batch(batch)
                }
                service.on_session_state = { [weak self, weak service] hkState, date in
                    guard let self, let service, self.workoutService === service else { return }
                    self.handle_session_state(hkState, at: date)
                }
                service.on_session_failed = { [weak self, weak service] message in
                    guard let self, let service, self.workoutService === service else { return }
                    self.handle_session_failure(message: message)
                }
                workoutService = service
                let actualStart = try await service.start(sport)
                configure_new_session(at: actualStart)
                let buffered = pendingStartBatches.sorted { $0.date < $1.date }
                pendingStartBatches = []
                for batch in buffered where batch.date >= actualStart { handle_sample_batch(batch) }
                save_snapshot_now()
            } catch {
                pendingStartBatches = []
                // Le service a déjà arrêté toute session partiellement démarrée.
                workoutService = nil
                cool_down()
                locationService.stop()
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
        cadenceTracker.reset()
        lastHeartRateAt = nil
        lastPowerAt = nil
        basalEnergyKcal = nil
        mediaRecorder = MediaRecorder()
        phoneMedia = nil
        elevation = ElevationGainTracker()
        paceTracker.reset()
        gpsFilter.reset()
        headingTracker.reset()
        heading = HeadingReading(headingDegrees: nil, isReliable: false)
        travelHeading = TravelHeading()
        direction = heading
        lastWeatherFetch = nil
        lastWeatherAttempt = nil

        // La surveillance batterie est désactivée par défaut sur watchOS : on l'active
        // pour que les lectures de début/fin de séance soient mesurables.
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true

        var newSession = RunningSession(id: UUID(), startDate: now, endDate: now, sourceDevice: Self.source_device_name)
        newSession.heartRateZones = settings.heartRateZones
        newSession.activityTypeName = sport.activityName
        if isIndoor { newSession.locationTypeName = "Intérieur" }
        newSession.appVersion = app_version_string()
        newSession.deviceInfo = make_device_info()
        newSession.watchBatteryStart = read_watch_battery(at: now)
        newSession.distanceSamples = [MetricSample(timestamp: now, value: 0)]
        guided = selectedProgram.flatMap {
            $0.program.fits(sport) && $0.program.exercises == nil ? GuidedRun($0.program, zones: $0.zones, eventID: $0.date == nil ? nil : $0.id) : nil
        }
        selectedProgram = nil
        newSession.guided = guided
        newSession.strength = strength
        currentSession = newSession
        _ = cadenceTracker.ingest_distance(0, at: now)
        _ = cadenceTracker.ingest_steps(0, at: now)
        liveMetrics = LiveMetrics()
        // Les dernières mesures d'avant le départ évitent un écran vide, sans entrer dans la séance.
        if let ready = readyPosition, now.timeIntervalSince(ready.timestamp) <= 15 { liveMetrics.lastPosition = ready }
        if let ready = readyHeartRate, now.timeIntervalSince(ready.timestamp) <= 10 {
            liveMetrics.heartRateBpm = ready.value
            liveMetrics.zoneIndex = newSession.heartRateZones.zone_index(for_bpm: ready.value)
            lastHeartRateAt = ready.timestamp
        }
        readyPosition = nil
        locationService.reportsStandstill = false
        stop_heart()
        alertTracker = WorkoutAlertTracker()
        notice = nil
        set_state(.running)
        if let guided { play([.step(0)], in: guided) }
        start_background_tasks()
        if !isIndoor {
            locationService.start()
            compassService.start()
            start_weather_task()
        }
        start_connectivity_task()
        save_snapshot_now()
    }

    /// Met la séance en pause : le chronomètre actif s'arrête, la distance ne progresse plus.
    public func pause_session() {
        if state == .running {
            enter_pause(at: Date())
            workoutService?.pause()
        }
    }

    private func enter_pause(at now: Date) {
        close_active_segment(at: now)
        if pausedSince == nil { pausedSince = now }
        // Une série ne continue pas pendant une pause.
        if strength?.isWorking == true { finish_set(at: now) }
        // La boussole reste active : à l'arrêt, elle sert encore à s'orienter.
        locationService.stop()
        cadenceTracker.reset()
        paceTracker.reset()
        liveMetrics.currentPaceSecPerKm = nil
        liveMetrics.cadenceSpm = nil
        liveMetrics.isPaused = true
        liveMetrics.elapsedActiveSeconds = accumulatedActiveSeconds
        set_state(.paused)
        save_snapshot_now()
        publish_live_snapshot()
    }

    /// Ne redémarrer l'horloge et les capteurs qu'à la confirmation HealthKit.
    public func resume_session() {
        if state == .paused {
            set_state(.resuming)
            workoutService?.resume()
        }
    }

    private func complete_resume(at now: Date) {
        if state == .paused { set_state(.resuming) }
        guard state == .resuming else { return }
        if let pausedSince, now > pausedSince {
            currentSession?.pauses.append(PauseInterval(start: pausedSince, end: now))
        }
        pausedSince = nil
        gpsFilter.begin_segment()
        elevation.begin_segment()
        paceTracker.reset()
        cadenceTracker.reset()
        liveMetrics.currentPaceSecPerKm = nil
        liveMetrics.cadenceSpm = nil
        lastResumeDate = now
        inActiveSegment = true
        if !isIndoor { locationService.start() }
        liveMetrics.isPaused = false
        set_state(.running)
        save_snapshot_now()
        publish_live_snapshot()
    }

    /// Commande reçue de l'iPhone (onglet Course) : pause, reprise ou arrêt.
    /// Les transitions restent bornées par la machine à états (commande hors état = ignorée).
    /// Elle vise une séance précise : arrivée en retard, elle ne doit pas arrêter la suivante.
    public func handle_command(_ action: SyncCommandAction, for id: UUID) {
        guard currentSession?.id == id else { return }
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
        await end_session(at: Date())
    }

    private func end_session(at now: Date) async {
        if state.is_active {
            if state == .paused || state == .resuming {
                if let pauseStart = pausedSince {
                    currentSession?.pauses.append(PauseInterval(start: pauseStart, end: now))
                    pausedSince = nil
                }
            }
            close_active_segment(at: now)
            save_snapshot_now()
            stop_background_tasks()
            set_state(.ending)
            do {
                guard let workoutService else { throw WorkoutError.notStarted }
                let workout = try await workoutService.end(at: now)
                finalize_session(workout: workout, end: now, interrupted: workout == nil)
            } catch {
                // Les données collectées sont conservées même si la finalisation HealthKit échoue.
                finalize_session(workout: nil, end: now, interrupted: true)
            }
        }
    }

    /// Abandon explicite de la séance courante, sans sauvegarde du workout.
    public func discard_session() async {
        guard state.is_active else { return }
        set_state(.ending)
        stop_background_tasks()
        // L'iPhone suit la séance en direct : sans ce dernier message, il la croit encore en cours.
        publish_live_snapshot()
        locationService.stop()
        compassService.stop()
        stop_weather_task()
        await workoutService?.discard(at: Date())
        workoutService = nil
        // Seul le snapshot de la séance en cours peut être supprimé.
        if let id = currentSession?.id, SessionSnapshotStore.load()?.id == id {
            SessionSnapshotStore.remove()
        }
        currentSession = nil
        guided = nil
        strength = nil
        liveMetrics = LiveMetrics()
        hasPendingSnapshot = SessionSnapshotStore.load() != nil
        set_state(.interrupted)
    }

    /// Réinitialise le moteur après un état terminal (completed / interrupted / error).
    public func reset() {
        if !state.is_active && state != .idle {
            set_state(.idle)
            lastCompletedSession = nil
        }
    }

    // MARK: - Historique et paramètres

    /// Résumés des séances persistées, plus récentes d'abord (écran historique).
    public func load_sessions() -> [RunningSession] {
        store.load_summaries()
    }

    /// Applique des paramètres reçus de l'iPhone (zones cardiaques en particulier).
    /// N'affecte pas la séance en cours : ses zones sont figées au démarrage.
    public func apply_settings(_ newSettings: AppSettings) {
        settings = newSettings
    }

    /// Mannequin des écrans de musculation, le même que sur l'iPhone.
    public var mannequin: String { settings.mannequin ?? (settings.trimpGender == .female ? "female" : "male") }

    /// Écrans choisis sur l'iPhone. Un changement s'applique aussi à la séance en cours.
    public func phone_screens(for sport: WorkoutSport) -> [WatchScreen] {
        (settings.watchLayouts ?? WatchLayouts()).shown(for: sport)
    }

    /// Écrans affichés : ceux de l'iPhone, moins ceux masqués sur la montre. Il en reste toujours un.
    public func screens(for sport: WorkoutSport) -> [WatchScreen] {
        _ = hiddenRevision
        let all = phone_screens(for: sport), hidden = hidden_screens(sport), shown = all.filter { !hidden.contains($0.id) }
        return shown.isEmpty ? Array(all.prefix(1)) : shown
    }

    public func show_screen(_ id: String, _ isShown: Bool, for sport: WorkoutSport) {
        var hidden = hidden_screens(sport)
        if isShown { hidden.remove(id) } else { hidden.insert(id) }
        UserDefaults.standard.set(hidden.sorted(), forKey: "hiddenScreens-" + sport.rawValue)
        hiddenRevision += 1
    }

    private func hidden_screens(_ sport: WorkoutSport) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: "hiddenScreens-" + sport.rawValue) ?? [])
    }

    /// Accusé de réception d'une séance par l'iPhone (synchro) : la séance n'est
    /// plus « en attente de transfert » et redevient éligible au trim local.
    public func mark_session_acked(_ id: UUID) {
        syncedTracker.mark_acked(id)
    }

    /// Vrai si l'iPhone a confirmé la réception de la séance.
    public func is_session_acked(_ id: UUID) -> Bool { syncedTracker.is_acked(id) }

    /// Identifiants locaux protégés du trim : les séances non encore chez l'iPhone.
    private func protected_session_ids() -> Set<UUID> {
        let localIDs = Set(store.manifest().map(\.id))
        return localIDs.subtracting(syncedTracker.acked_ids())
    }

    // MARK: - Récupération après crash / interruption système

    /// Snapshot de la dernière séance non finalisée (nil si aucune).
    public var pending_snapshot: RunningSession? {
        unsavedFinalSession ?? SessionSnapshotStore.load()
    }

    /// Abandonne le snapshot en attente.
    public func discard_pending_snapshot() {
        if let session = pending_snapshot { publish_final_live_snapshot(session: session, end: Date()) }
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
            session.strength = session.strength.map { $0.closed(at: session.endDate) }.flatMap { $0.isEmpty ? nil : $0 }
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
                publish_final_live_snapshot(session: session, end: Date())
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
        if state == .preparing {
            pendingStartBatches.append(batch)
            if pendingStartBatches.count > 128 { pendingStartBatches.removeFirst() }
        } else if state == .running || state == .paused {
            ingest_samples(batch)
        }
    }

    /// Position brute reçue du service de localisation : filtrage puis tracé + qualité GPS.
    /// La distance affichée reste issue des échantillons système (HealthKit), plus lisse.
    private func handle_position(_ sample: GPSSample) {
        if state == .idle || state == .preparing { readyPosition = sample }
        // Le système rend parfois une position gardée en mémoire, prise avant le départ ou pendant la pause.
        if state == .running, lastResumeDate.map({ sample.timestamp >= $0 }) ?? true {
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
        currentSession?.gpsPoints.append(sample)
        liveMetrics.lastPosition = sample
        if lastWeatherFetch == nil { refresh_weather_if_due() }
        elevation.add(sample)
        if liveMetrics.elevationGainMeters != elevation.gainMeters { liveMetrics.elevationGainMeters = elevation.gainMeters }
        sync_gps_counters()
    }

    /// Copie les compteurs du filtre dans la séance courante (capturés par les snapshots).
    private func sync_gps_counters() {
        currentSession?.rejectedPointCount = gpsFilter.rejectedCount
        currentSession?.gpsGaps = gpsFilter.gaps
    }

    // MARK: - Boussole et météo

    /// Cap brut reçu du service boussole : lissage + fiabilité publiés dans les métriques.
    private func handle_heading(at time: Date, degrees: Double) {
        guard state.is_active else { return }
        headingTracker.feed(headingDegrees: degrees, at: time)
        heading = headingTracker.reading(now: time)
        update_direction(at: time)
    }

    /// Une séance en pause n'avance pas : seule la boussole compte.
    private func update_direction(at time: Date) {
        let travel = state == .running ? WindRelativeMath.recent_runner_heading(points: currentSession?.gpsPoints ?? [], now: time) : nil
        travelHeading.update(travel: travel, compass: heading, now: time)
        if direction != travelHeading.reading { direction = travelHeading.reading }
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
        guard !weatherRequestInFlight, let sessionID = currentSession?.id else { return }
        if let attempt = lastWeatherAttempt, Date().timeIntervalSince(attempt) < 60 { return }
        lastWeatherAttempt = Date()
        weatherRequestInFlight = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.weatherRequestInFlight = false }
            do {
                let snapshot = try await self.weatherService.fetch_current(latitude: latitude, longitude: longitude)
                if self.currentSession?.id == sessionID { self.apply_weather_snapshot(snapshot) }
            } catch {
                // Une mesure absente reste absente.
            }
        }
    }

    /// Enregistre l'observation dans la séance et la publie (avec son horodatage).
    private func apply_weather_snapshot(_ snapshot: WeatherSnapshot) {
        if state == .running || state == .paused {
            currentSession?.weather.append(snapshot)
            liveMetrics.latestWeather = snapshot
            lastWeatherFetch = snapshot.fetchedAt
        }
    }

    private func ingest_samples(_ source: HKSampleBatch) {
        var batch = source
        // Les allers-retours entre deux machines ne sont pas un parcours.
        if !sport.hasDistance { batch.distanceMeters = nil; batch.stepCount = nil }
        let now = batch.date
        if let heartRate = batch.heartRateBpm, heartRate.isFinite, heartRate > 0 {
            let time = batch.heartRateDate ?? now
            if (startDate.map { time >= $0 } ?? false), time <= now, lastHeartRateAt.map({ time > $0 }) ?? true {
                lastHeartRateAt = time
                liveMetrics.heartRateBpm = heartRate
                liveMetrics.zoneIndex = currentSession?.heartRateZones.zone_index(for_bpm: heartRate)
            }
        }
        if let power = batch.powerWatts, power.isFinite, power >= 0 {
            let time = batch.powerDate ?? now
            if (startDate.map { time >= $0 } ?? false), time <= now, lastPowerAt.map({ time > $0 }) ?? true {
                lastPowerAt = time
                liveMetrics.powerWatts = power
            }
        }
        if let energy = batch.activeEnergyKcal, energy.isFinite, energy >= 0 {
            liveMetrics.activeEnergyKcal = energy
        }
        if let basal = batch.basalEnergyKcal, basal.isFinite, basal >= 0 { basalEnergyKcal = basal }
        if currentSession != nil { record(batch, now: now, in: &currentSession!) }
        refresh_live_metrics(at: now)
        liveMetrics.elapsedActiveSeconds = active_elapsed(now: now)
        liveMetrics.currentPaceSecPerKm = paceTracker.currentPaceSecPerKm
        liveMetrics.avgPaceSecPerKm = RunningMath.pace_sec_per_km(
            active_seconds: liveMetrics.elapsedActiveSeconds,
            distance_meters: liveMetrics.distanceMeters
        )
    }

    /// Ajoute les mesures directement dans la séance : la copier à chaque lot recopiait toutes ses séries,
    /// des milliers de valeurs en fin de sortie longue. Ne pas lire `currentSession` d'ici.
    private func record(_ batch: HKSampleBatch, now: Date, in session: inout RunningSession) {
        session.activeEnergyKcal = liveMetrics.activeEnergyKcal
        if let active = liveMetrics.activeEnergyKcal, let basalEnergyKcal {
            session.totalEnergyKcal = active + basalEnergyKcal
        }
        if state == .running {
            // Les événements d'avant une pause ou d'avant la séance ne
            // doivent pas être réinjectés dans les séries actives.
            append_metric(batch.heartRateBpm, at: batch.heartRateDate ?? now, now: now, positive: true, to: &session.heartRateSamples)
            append_metric(batch.powerWatts, at: batch.powerDate ?? now, now: now, to: &session.powerSamples)
            append_metric(batch.runningSpeedMs, at: batch.runningSpeedDate ?? now, now: now, to: &session.runningSpeedSamples)
            append_metric(batch.groundContactTimeMs, at: batch.groundContactDate ?? now, now: now, positive: true, to: &session.groundContactTimeMsSamples)
            append_metric(batch.verticalOscillationCm, at: batch.verticalOscillationDate ?? now, now: now, to: &session.verticalOscillationCmSamples)
            update_cadence(batch: batch, session: &session)
            update_distance(batch: batch, session: &session)
            sync_session_live_values(&session)
        }
    }

    private func append_metric(_ value: Double?, at date: Date, now: Date, positive: Bool = false, to series: inout [MetricSample]) {
        guard let value, value.isFinite, value >= 0, (!positive || value > 0),
              let lastResumeDate, date >= lastResumeDate, date <= now,
              series.last.map({ date > $0.timestamp }) ?? true else { return }
        series.append(MetricSample(timestamp: date, value: value))
    }

    /// Les pas HealthKit restent distincts des estimations de cadence.
    private func update_cadence(batch: HKSampleBatch, session: inout RunningSession) {
        let now = batch.date
        if let stride = batch.strideLengthMeters {
            let measuredAt = batch.strideDate ?? now
            append_metric(stride, at: measuredAt, now: now, positive: true, to: &session.strideLengthSamples)
            if let last = session.strideLengthSamples.last, last.timestamp == measuredAt, last.value == stride {
                cadenceTracker.ingest_stride(stride, at: measuredAt)
            }
        }
        var cadence: MetricSample?
        if let steps = batch.stepCount, steps.isFinite, steps >= 0,
           session.stepCountSamples.last.map({ steps >= $0.value && now > $0.timestamp }) ?? true {
            if session.stepCountSamples.isEmpty {
                session.stepCountSamples.append(MetricSample(timestamp: session.startDate, value: 0))
            }
            session.stepCountSamples.append(MetricSample(timestamp: now, value: steps))
            session.totalSteps = steps
            session.stepCountSource = .healthKit
            cadence = cadenceTracker.ingest_steps(steps, at: now)
        }
        if let distance = batch.distanceMeters {
            let derived = cadenceTracker.ingest_distance(distance, at: now)
            if cadence == nil { cadence = derived }
        }
        if let cadence {
            append_metric(cadence.value, at: cadence.timestamp, now: now, to: &session.cadenceSamples)
        }
    }

    /// Distance cumulée système (échantillon HealthKit) + allure glissante.
    /// Le tracé GPS (carte, qualité) est géré séparément dans handle_position.
    private func update_distance(batch: HKSampleBatch, session: inout RunningSession) {
        if let distance = batch.distanceMeters, distance.isFinite, distance >= session.distanceMeters,
           session.distanceSamples.last.map({ batch.date > $0.timestamp }) ?? true {
            // Série horodatée de distance : base de l'interpolation des splits.
            session.distanceSamples.append(MetricSample(timestamp: batch.date, value: distance))
            session.distanceMeters = distance
            liveMetrics.distanceMeters = distance
            let relativeTime = batch.date.timeIntervalSince(startDate ?? batch.date)
            paceTracker.add_point(time: relativeTime, distance: distance)
        }
    }

    private func refresh_live_metrics(at date: Date) {
        liveMetrics.cadenceSpm = cadenceTracker.current(at: date)?.value
        if let lastHeartRateAt, date.timeIntervalSince(lastHeartRateAt) > LiveCadenceTracker.freshnessSeconds {
            liveMetrics.heartRateBpm = nil
            liveMetrics.zoneIndex = nil
        }
        if let lastPowerAt, date.timeIntervalSince(lastPowerAt) > LiveCadenceTracker.freshnessSeconds {
            liveMetrics.powerWatts = nil
        }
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
                    } else if self.state == .paused || self.state == .resuming {
                        self.refresh_live_metrics(at: Date())
                    }
                }
            }
        }
        snapshotTask = Task { [weak self] in
            var beat = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                guard self.state.is_active else { continue }
                beat += 1
                self.observe_media()
                self.publish_live_snapshot()
                // Toute la séance est réécrite : moins souvent, et sans bloquer l'affichage.
                if beat % 3 == 0, let copy = self.session_copy() {
                    SessionSnapshotStore.save(copy) { _ in }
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
            if currentSession != nil {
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
                currentSession?.connectivitySamples.append(sample)
            }
        }
    }

    // MARK: - Médias

    /// Réponse de l'iPhone à un instantané : le titre joué par son app Musique, ou un son sans titre.
    public func receive_media(_ media: NowPlaying?) {
        phoneMedia = (media, Date())
        observe_media()
    }

    /// Demande à l'iPhone ce qu'il joue ; la réponse arrive par `receive_media`.
    @ObservationIgnored public var request_phone_media: (() -> Void)?
    public var phoneMediaDate: Date? { phoneMedia?.date }
    /// Un son est joué par l'iPhone ou par la montre.
    public var isMusicPlaying: Bool { phoneMedia?.media != nil || AVAudioSession.sharedInstance().isOtherAudioPlaying }

    private func observe_media(now: Date = Date()) {
        guard state == .running || state == .paused, currentSession != nil else { return }
        var media: NowPlaying?
        if let phoneMedia, now.timeIntervalSince(phoneMedia.date) <= MediaRecorder.freshness { media = phoneMedia.media }
        // Musique jouée par la montre elle-même : watchOS dit qu'un son est joué, jamais lequel.
        if media == nil, AVAudioSession.sharedInstance().isOtherAudioPlaying { media = NowPlaying(source: .otherOnWatch) }
        mediaRecorder.observe(media, at: now, in: &currentSession!.mediaEvents)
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
        refresh_live_metrics(at: now)
        update_direction(at: now)
        liveMetrics.elapsedActiveSeconds = active_elapsed(now: now)
        liveMetrics.avgPaceSecPerKm = RunningMath.pace_sec_per_km(
            active_seconds: liveMetrics.elapsedActiveSeconds,
            distance_meters: liveMetrics.distanceMeters
        )
        if state == .running {
            paceTracker.expire_if_stale(at: now.timeIntervalSince(startDate ?? now))
            liveMetrics.currentPaceSecPerKm = paceTracker.currentPaceSecPerKm
        }
        currentSession?.activeDuration = liveMetrics.elapsedActiveSeconds
        currentSession?.endDate = now
        if state == .running, let pace = paceTracker.currentPaceSecPerKm {
            currentSession?.paceSamples.append(MetricSample(timestamp: now, value: pace))
        }
        if state == .running { advance_guided { $0.update($1) } }
        signal_rest_end(at: now)
        if state == .running { signal_progress() }
    }

    /// Kilomètre franchi ou changement de zone, selon les choix faits sur la montre.
    private func signal_progress() {
        let events = alertTracker.update(meters: sport.hasDistance ? liveMetrics.distanceMeters : 0, seconds: liveMetrics.elapsedActiveSeconds, zone: liveMetrics.zoneIndex)
        // Le kilomètre passe en premier : deux vibrations mêlées ne se comprendraient pas.
        for event in events {
            switch event {
            case .kilometer(let number, let seconds) where SessionAlert.kilometer.isOn:
                StrongHaptic.go.play()
                show_notice(WorkoutNotice(title: tr("Kilomètre \(number)"), value: Formatters.duration_string(seconds: seconds)))
                return
            case .zone(let zone) where SessionAlert.zone.isOn:
                StrongHaptic.tap.play()
                show_notice(WorkoutNotice(title: tr("Zone cardiaque"), value: tr("Zone \(zone)"), zone: zone))
            default: break
            }
        }
    }

    private func show_notice(_ new: WorkoutNotice) { if SessionAlert.banner.isOn { notice = new } }

    // MARK: - Musculation

    /// Durée de repos avant la vibration, en secondes ; 0 : jamais. Réglée sur la montre.
    public static let restKey = "strengthRestSeconds"
    public static let restChoices = StrengthExercise.restChoices
    /// Le repos prévu par l'exercice passe avant le réglage de la montre.
    public var restSeconds: Int { strength?.programRest ?? UserDefaults.standard.object(forKey: Self.restKey) as? Int ?? 120 }

    public func set_program_rest(_ seconds: Int) { change_strength { $0.setProgramRest(seconds) } }

    /// Exercices choisis avant le départ.
    public var strengthPlan: StrengthPlan? {
        guard let item = selectedProgram, let exercises = item.program.exercises else { return nil }
        return StrengthPlan(name: item.program.name, exercises: exercises, eventID: item.date == nil ? nil : item.id)
    }

    public func choose_muscle(_ muscle: Muscle) { change_strength { $0.choose(muscle) } }

    public func begin_set() {
        guard state == .running, strength?.current != nil, strength?.isWorking == false else { return }
        change_strength { $0.begin(at: Date()) }
        StrongHaptic.tap.play()
    }

    /// Termine la série et lance le repos.
    public func finish_set() {
        guard strength?.isWorking == true else { return }
        finish_set(at: Date())
        StrongHaptic.tap.play()
    }

    private func finish_set(at date: Date) {
        let target = setTarget, isChosen = strength?.planned != nil || strength?.currentStep?.target.isEmpty == false
        restSignaled = false
        change_strength { $0.finish(at: date, reps: target.reps, kilos: target.kilos) }
        if isChosen, let set = strength?.sets.last { StrengthMemory.keep(set) }
    }

    /// Répétitions et poids de la série en cours ou de la suivante : le réglage de l'utilisateur, sinon le programme,
    /// sinon la dernière série du muscle, sinon la séance précédente. Rien n'est inventé pour une première fois.
    public var setTarget: StrengthTarget {
        strength?.proposal { muscle in
            let known = StrengthMemory.last(muscle)
            return StrengthTarget(reps: known.0, kilos: known.1)
        } ?? StrengthTarget()
    }

    public func plan_set(reps: Int?, kilos: Double?) { change_strength { $0.plan(StrengthTarget(reps: reps, kilos: kilos)) } }

    public func note_set(_ id: UUID, reps: Int?, kilos: Double?) {
        change_strength { $0.note(id, reps: reps, kilos: kilos) }
        if let set = strength?.sets.first(where: { $0.id == id }) { StrengthMemory.keep(set) }
    }

    public func remove_set(_ id: UUID) { change_strength { $0.remove(id) } }

    private func change_strength(_ change: (inout StrengthLog) -> Void) {
        guard state.is_active, var log = strength else { return }
        change(&log)
        guard log != strength else { return }
        strength = log
        currentSession?.strength = log
        save_snapshot_now()
        publish_live_snapshot()
    }

    private func signal_rest_end(at now: Date) {
        guard state == .running, !restSignaled, restSeconds > 0, let since = strength?.restSince,
              now.timeIntervalSince(since) >= Double(restSeconds) else { return }
        restSignaled = true
        StrongHaptic.go.play()
    }

    // MARK: - Séance structurée

    public var guided_reading: GuidedRun.Reading {
        GuidedRun.Reading(seconds: liveMetrics.elapsedActiveSeconds, meters: liveMetrics.distanceMeters,
                          calories: liveMetrics.activeEnergyKcal ?? 0, ascent: liveMetrics.elevationGainMeters ?? 0,
                          heartRate: liveMetrics.heartRateBpm, pace: liveMetrics.currentPaceSecPerKm,
                          power: liveMetrics.powerWatts, cadence: liveMetrics.cadenceSpm)
    }

    /// Étape suivante demandée par le coureur.
    public func skip_guided_step() {
        guard state == .running || state == .paused else { return }
        advance_guided { $0.skip($1) }
    }

    /// Quitte le programme et garde les étapes déjà courues.
    public func leave_guided() {
        guard var run = guided else { return }
        run.stop(guided_reading)
        currentSession?.guided = run
        guided = nil
    }

    private func advance_guided(_ change: (inout GuidedRun, GuidedRun.Reading) -> [GuidedRun.Event]) {
        guard var run = guided else { return }
        let events = change(&run, guided_reading)
        guard run != guided else { return }
        guided = run
        currentSession?.guided = run
        play(events, in: run)
    }

    private func play(_ events: [GuidedRun.Event], in run: GuidedRun) {
        let device = WKInterfaceDevice.current(), vibrates = SessionAlert.segment.isOn
        for event in events {
            switch event {
            case .step where vibrates: device.play(.start)
            case .countdown where vibrates: device.play(.click)
            case .near where vibrates: device.play(.directionUp)
            case .gap(let gap) where settings.guidedAlerts ?? true: device.play(gap == .over ? .failure : .retry)
            case .gap: break
            case .back where settings.guidedAlerts ?? true: device.play(.success)
            case .back: break
            case .finished where vibrates: device.play(.success)
            case .step, .countdown, .near, .finished: break
            }
        }
        guard settings.guidedVoice ?? false else { return }
        let spoken = events.last { event in
            if case .gap = event { return settings.guidedAlerts ?? true }
            return GuidedWords.phrase(event, in: run) != nil
        }
        if let spoken, let text = GuidedWords.phrase(spoken, in: run) { CoachVoice.shared.say(text) }
    }

    /// Séance telle qu'elle serait si elle s'arrêtait maintenant.
    private func session_copy(now: Date = Date()) -> RunningSession? {
        guard var session = currentSession else { return nil }
        session.endDate = max(session.startDate, now)
        session.totalDuration = max(0, now.timeIntervalSince(session.startDate))
        session.activeDuration = active_elapsed(now: now)
        // La pause ouverte ne figure que dans la copie : la séance vivante ne la reçoit qu'à la reprise.
        if let pausedSince, now > pausedSince { session.pauses.append(PauseInterval(start: pausedSince, end: now)) }
        return session
    }

    private func save_snapshot_now() {
        guard let session = session_copy() else { return }
        // Une copie qui n'a pas été écrite n'est pas annoncée comme récupérable.
        if (try? SessionSnapshotStore.save(session)) != nil { hasPendingSnapshot = true }
    }

    /// Publie l'instantané live vers l'iPhone (données réelles du moteur uniquement).
    private func publish_live_snapshot() {
        if let session = currentSession {
            let position = liveMetrics.lastPosition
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
                isPaused: state == .paused || state == .resuming,
                latitude: position?.latitude,
                longitude: position?.longitude,
                cadenceSpm: liveMetrics.cadenceSpm,
                totalSteps: session.totalSteps,
                watchBatteryPercent: battery.percent,
                temperatureCelsius: liveMetrics.latestWeather?.temperatureCelsius,
                sport: sport,
                strength: strength.map(StrengthLive.init)
            )
            on_live_snapshot?(snapshot)
        }
    }

    /// Nom d'état simplifié pour l'instantané live ("running", "paused", "ended").
    private var live_state_name: String {
        if state == .paused || state == .resuming {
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
            let old = state
            state = newState
            vibrate(from: old, to: newState)
        }
    }

    /// Confirme au poignet un changement réel de la séance, qu'il vienne de la montre ou de l'iPhone.
    private func vibrate(from old: WorkoutState, to new: WorkoutState) {
        guard SessionAlert.state.isOn || new.is_error else { return }
        switch (old, new) {
        case (.preparing, .running), (.resuming, .running): StrongHaptic.go.play()
        // L'arrêt vibre tout de suite, sans attendre l'enregistrement dans Santé.
        case (_, .ending), (.running, .paused), (_, .error): StrongHaptic.halt.play()
        case (.ending, .completed): break
        case (_, .completed): StrongHaptic.halt.play()
        default: break
        }
    }

    private func close_active_segment(at date: Date) {
        if inActiveSegment, let lastResumeDate {
            accumulatedActiveSeconds += max(0, date.timeIntervalSince(lastResumeDate))
            inActiveSegment = false
        }
    }

    public func active_elapsed(now: Date) -> TimeInterval {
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
        if var session = currentSession {
            session.endDate = end
            session.totalDuration = max(0, end.timeIntervalSince(session.startDate))
            session.activeDuration = accumulatedActiveSeconds
            if sport.hasDistance {
                session.maxSpeedKmh = SpeedPeak.max_kmh(speeds: session.runningSpeedSamples, distances: session.distanceSamples, pauses: session.pauses)
            }
            if var run = guided {
                run.stop(guided_reading)
                session.guided = run
            }
            guided = nil
            session.strength = strength.map { $0.closed(at: end) }.flatMap { $0.isEmpty ? nil : $0 }
            strength = nil
            session.watchBatteryEnd = read_watch_battery(at: end)
            apply_stride_summary(&session)
            MediaRecorder.close(&session.mediaEvents, at: end)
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
                set_state(.error(message: tr("Séance non sauvegardée. Récupération disponible.")))
                publish_final_live_snapshot(session: session, end: end)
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
            let store = store
            Task { await HealthRouteWriter.shared.add(session, in: store) }
        } else {
            // Séance absente (échec précoce) : on quitte l'état actif sans données.
            if interrupted {
                set_state(.interrupted)
            } else {
                set_state(.idle)
            }
        }
    }

    /// Totaux foulée v2 : pas cumulés finaux, longueur de pas moyenne, cadence minimale.
    private func apply_stride_summary(_ session: inout RunningSession) {
        if session.totalSteps == nil, let lastSteps = session.stepCountSamples.last, lastSteps.value.isFinite, lastSteps.value >= 0 {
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
        if let active = HealthKitSafeUnits.double_value(workout.statistics(for: activeEnergyType)?.sumQuantity(), in: .kilocalorie()), active >= 0 {
            session.activeEnergyKcal = active
        }
        if let basal = HealthKitSafeUnits.double_value(workout.statistics(for: basalEnergyType)?.sumQuantity(), in: .kilocalorie()),
           basal >= 0, let active = session.activeEnergyKcal {
            session.totalEnergyKcal = active + basal
        }
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        if sport.hasDistance, let distance = HealthKitSafeUnits.double_value(workout.statistics(for: distanceType)?.sumQuantity(), in: .meter()), distance > 0 {
            session.distanceMeters = distance
            if let last = session.distanceSamples.last, session.distanceSamples.count >= 2,
               session.endDate > last.timestamp, distance >= last.value {
                session.distanceSamples.append(MetricSample(timestamp: session.endDate, value: distance))
            }
        }
        let stepsType = HKQuantityType(.stepCount)
        if sport.hasDistance, let steps = HealthKitSafeUnits.double_value(workout.statistics(for: stepsType)?.sumQuantity(), in: .count()), steps >= 0 {
            session.totalSteps = steps
            if session.stepCountSamples.isEmpty { session.stepCountSource = .healthKit }
            if session.stepCountSource == .healthKit, let last = session.stepCountSamples.last,
               session.endDate > last.timestamp, steps >= last.value {
                session.stepCountSamples.append(MetricSample(timestamp: session.endDate, value: steps))
            }
        }
        let metadata = workout.metadata ?? [:]
        func elevation(_ key: String) -> Double? {
            let value: Double?
            if let quantity = metadata[key] as? HKQuantity {
                value = HealthKitSafeUnits.double_value(quantity, in: .meter())
            } else {
                value = (metadata[key] as? NSNumber)?.doubleValue
            }
            return value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        session.hkElevationAscendedMeters = elevation(HKMetadataKeyElevationAscended)
        session.hkElevationDescendedMeters = elevation(HKMetadataKeyElevationDescended)
    }

    // MARK: - Événements système

    private func handle_session_state(_ hkState: HKWorkoutSessionState, at date: Date) {
        let now = max(startDate ?? date, date)
        switch hkState {
        case .running:
            if state == .resuming || state == .paused { complete_resume(at: now) }
        case .paused:
            if state == .running || state == .resuming { enter_pause(at: now) }
        case .stopped:
            if state.is_active {
                Task { await self.end_session(at: now) }
            }
        case .ended:
            if state.is_active { handle_session_failure(message: tr("Séance arrêtée par Santé.")) }
        default:
            break
        }
    }

    private func handle_session_failure(message: String) {
        if state.is_active {
            let now = Date()
            close_active_segment(at: now)
            if let pausedSince, now > pausedSince {
                currentSession?.pauses.append(PauseInterval(start: pausedSince, end: now))
            }
            pausedSince = nil
            stop_background_tasks()
            workoutService?.abort()
            // Finalise les données collectées (état .interrupted), puis signale l'erreur.
            finalize_session(workout: nil, end: now, interrupted: true)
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
