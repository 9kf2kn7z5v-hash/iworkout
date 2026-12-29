import Foundation
import Observation
import iWorkoutShared

/// Chargement d'une fiche de séance, section par section.
///
/// 1. Les totaux et la silhouette du parcours viennent du résumé : ils sont affichés dès
///    l'ouverture.
/// 2. Les mesures (parcours, cœur, distance…) arrivent ensuite, chacune à son rythme.
/// 3. L'analyse, la météo, les nuits et la récupération cardiaque sont demandées en
///    parallèle ; l'échec de l'une ne retient pas les autres.
/// 4. La comparaison avec l'historique vient en dernier : elle attend que celui-ci soit prêt.
///
/// Une section n'est dite « absente » qu'une fois lue. Quitter la fiche annule ce qui reste.
@MainActor
@Observable
final class SessionDetailModel {
    enum Part: Hashable, CaseIterable { case measures, analysis, weather, air, nights, afterEffort, context }

    private enum Origin { case stored, health, fixed }

    /// Résumé d'abord, séance complète ensuite.
    private(set) var session: RunningSession
    private(set) var figures: SessionFigures?
    private(set) var analysis: SessionAnalysis?
    private(set) var recovery: RecoveryReport?
    private(set) var afterEffort: [MetricSample] = []
    /// Réponse cardiaque, effets de la fatigue et de la pente dans la séance.
    private(set) var response: SessionResponse.Detail?
    private(set) var climbs: [Climb] = []
    /// Place de la séance dans l'historique, et réserve au-dessus du seuil si elle a servi.
    private(set) var context: SessionContext?
    private(set) var reserve: EffortReserve?
    private(set) var place: String?
    private(set) var windExposure: WindExposure?
    private(set) var air: AirSnapshot?
    /// Variabilité cardiaque de la nuit précédente, à défaut des 24 heures avant le départ (ms).
    private(set) var variability: Double?
    /// Faux quand la valeur vient des 24 h avant la séance, faute de nuit mesurée.
    private(set) var variabilityIsNight = true
    /// Parcours affichable : silhouette du résumé, puis tracé complet.
    private(set) var geometry: RouteGeometry?
    /// Moyennes habituelles, dans l'ordre des axes du profil d'effort.
    private(set) var typical: [Double?] = []
    private(set) var typicalCount = 0
    /// Toutes les séries sont lues : l'export et l'édition sont possibles.
    private(set) var isComplete = false

    /// Consultée sans être modifiée : activité Santé, import ou version éditée.
    let temporary: Bool

    private var phases: [Part: LoadPhase] = [:]
    private var reading: WorkoutReading?
    @ObservationIgnored private let origin: Origin
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var partialTask: Task<Void, Never>?
    @ObservationIgnored private var pendingPartial: WorkoutReading?

    /// `readOnly` : version éditée ou séance étrangère à l'app, jamais réécrite.
    init(session: RunningSession, readOnly: Bool = false) {
        self.session = session
        if session.dataSource == "healthkit-summary" {
            origin = .health
        } else {
            origin = session.isSummary ? .stored : .fixed
        }
        temporary = readOnly || origin == .health || session.sourceDevice == HealthWorkoutImporter.sourceDevice
        geometry = session.isSummary ? RouteGeometry(shape: session.routeShape) : nil
    }

    init(workout: HealthWorkout, zones: HeartRateZones) {
        session = HealthWorkoutImporter.display_session(from: workout, zones: zones)
        origin = .health
        temporary = true
    }

    /// Fréquence cardiaque à l'arrêt ; nil sans mesure dans les 15 dernières secondes.
    var lastHeartRate: Double? {
        session.heartRateSamples.last.flatMap { (0...15).contains(session.endDate.timeIntervalSince($0.timestamp)) ? $0.value : nil }
    }

    func phase(_ part: Part) -> LoadPhase { phases[part] ?? .loading }

    /// État d'un groupe de mesures : en attente tant qu'une section utile n'est pas lue.
    func phase(_ sections: WorkoutSection...) -> LoadPhase {
        if let failure = phase(.measures).failure { return .failed(failure) }
        guard let reading else { return figures == nil ? .loading : .ready }
        if sections.contains(where: reading.isPending) { return .loading }
        let failed = sections.filter(reading.failed.contains)
        guard !failed.isEmpty else { return figures == nil ? .loading : .ready }
        return .failed("La lecture de \(failed.map(\.label).formatted(.list(type: .and).locale(Locale(identifier: "fr_FR")))) dans Santé a échoué. L’iPhone était peut-être verrouillé.")
    }

    // MARK: - Cycle de vie

    /// Lance ou reprend le chargement. Les sections déjà obtenues ne sont pas relues.
    func start(_ app: PhoneAppModel) {
        guard task == nil else { return }
        task = Task { [weak self] in
            await self?.run(app)
            self?.task = nil
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        partialTask?.cancel()
        partialTask = nil
    }

    /// Relit les sections en erreur.
    func retry(_ app: PhoneAppModel) {
        for (part, phase) in phases where phase.failure != nil { phases[part] = .loading }
        if let reading, !reading.failed.isEmpty { phases[.measures] = .loading }
        stop()
        start(app)
    }

    /// Recalcule l'analyse sans attendre qu'elle soit périmée. Les mesures restent affichées.
    func recalculate(_ app: PhoneAppModel) {
        guard isComplete else { return }
        phases[.analysis] = .loading
        stop()
        task = Task { [weak self] in
            await self?.load_analysis(app, force: true)
            await self?.run(app)
            self?.task = nil
        }
    }

    func refresh_nights(_ app: PhoneAppModel) {
        phases[.nights] = .loading
        Task { await load_nights(app, force: true) }
    }

    private func run(_ app: PhoneAppModel) async {
        await load_measures(app)
        guard isComplete, !Task.isCancelled else { return }
        async let analysis: Void = load_analysis(app)
        async let weather: Void = load_weather(app)
        async let air: Void = load_air(app)
        async let nights: Void = load_nights(app)
        async let after: Void = load_after_effort(app)
        async let place: Void = resolve_place(app)
        async let context: Void = load_context(app)
        async let versions: Void = app.versions.complete(session)
        _ = await (analysis, weather, air, nights, after, place, context, versions)
    }

    // MARK: - Mesures

    private func load_measures(_ app: PhoneAppModel) async {
        guard phase(.measures) != .ready else { return }
        switch origin {
        case .fixed:
            await present(session)
        case .stored:
            guard let full = await app.load_session(session.id) else {
                if !Task.isCancelled { phases[.measures] = .failed("Cette séance n’est plus lisible sur cet iPhone.") }
                return
            }
            await present(full)
            // Ancien import : ce qui manque est relu dans Santé, sans retirer ce qui est affiché.
            if HealthWorkoutImporter.is_incomplete(full) {
                let completed = await app.imported_detail_preview(full)
                if completed != full { await present(completed) }
            }
        case .health:
            do {
                let result = try await app.read_health_workout(session.id.uuidString) { [weak self] partial in
                    self?.receive(partial, zones: app.settings.heartRateZones)
                }
                partialTask?.cancel()
                guard !Task.isCancelled else { return }
                guard let result else {
                    phases[.measures] = .failed("Cette activité n’existe plus dans Santé.")
                    return
                }
                reading = result
                await present(await Self.convert(result, zones: app.settings.heartRateZones, keeping: session))
            } catch {
                if !Task.isCancelled { phases[.measures] = .failed("Santé n’a pas pu être lue. Déverrouille l’iPhone et vérifie l’autorisation d’accès.") }
                return
            }
        }
        guard !Task.isCancelled, figures != nil else { return }
        phases[.measures] = .ready
        isComplete = true
    }

    private func present(_ full: RunningSession) async {
        let prepared = await Task.detached(priority: .userInitiated) { SessionFigures(full) }.value
        guard !Task.isCancelled else { return }
        session = full
        figures = prepared
        geometry = prepared.geometry
        // Sans vitesse mesurée ni parcours, l'axe des distances peut manquer : la vue s'adapte.
    }

    /// Lecture partielle : les sections prêtes s'affichent, les suivantes s'ajoutent. Les
    /// arrivées rapprochées ne déclenchent qu'une préparation.
    private func receive(_ partial: WorkoutReading, zones: HeartRateZones) {
        reading = partial
        pendingPartial = partial
        guard partialTask == nil else { return }
        partialTask = Task { [weak self] in
            while let self, let next = self.pendingPartial, !Task.isCancelled {
                self.pendingPartial = nil
                let converted = await Self.convert(next, zones: zones, keeping: self.session)
                guard !Task.isCancelled else { return }
                await self.present(converted)
            }
            if !Task.isCancelled { self?.partialTask = nil }
        }
    }

    private static func convert(_ reading: WorkoutReading, zones: HeartRateZones, keeping known: RunningSession) async -> RunningSession {
        await Task.detached(priority: .userInitiated) {
            var session = HealthWorkoutImporter.display_session(from: reading.workout, zones: zones)
            // Une météo déjà complétée n'est pas perdue par une relecture.
            if known.weather.count > session.weather.count || known.weather.contains(where: \.isSettled) { session.weather = known.weather }
            session.intent = known.intent
            return session
        }.value
    }

    // MARK: - Sections complémentaires

    private func load_analysis(_ app: PhoneAppModel, force: Bool = false) async {
        guard force || phase(.analysis) != .ready else { return }
        let result = await app.analysis(for: session, temporary: temporary, force: force)
        guard !Task.isCancelled else { return }
        analysis = result
        if recovery == nil { recovery = result.recovery }
        phases[.analysis] = .ready
        compare_with_usual(app)
        guard response == nil else { return }
        let session = self.session, settings = app.settings
        let extra = await Task.detached(priority: .userInitiated) {
            (SessionResponse.detail(session, settings: settings), ClimbDetector.climbs(GradeAdjustment.slices(session)))
        }.value
        guard !Task.isCancelled else { return }
        (response, climbs) = extra
    }

    /// Une version éditée n'est pas comparée : son original figure déjà dans l'historique.
    private func load_context(_ app: PhoneAppModel) async {
        guard phase(.context) != .ready else { return }
        guard session.dataSource != "iworkout-edit" else { phases[.context] = .ready; return }
        while app.digests.phase.isLoading || app.digests.isWorking {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
        }
        let session = self.session, history = app.digests.digests, settings = app.settings
        let result = await Task.detached(priority: .utility) { () -> (SessionContext, EffortReserve?) in
            let digest = history.first { $0.id == session.id } ?? SessionDigest.make(session)
            let context = SessionContext(digest, history: history, settings: settings)
            return (context, digest.isRun ? context.critical.flatMap { EffortReserve(session, critical: $0) } : nil)
        }.value
        guard !Task.isCancelled else { return }
        (context, reserve) = result
        phases[.context] = .ready
    }

    private func load_weather(_ app: PhoneAppModel) async {
        guard phase(.weather) != .ready else { return }
        // Captures déterministes : aucune requête réseau en vérification.
        if !LaunchArguments.is_demo_mode,
           let updated = await app.conditions.weather(for: session, persist: !temporary), !Task.isCancelled,
           updated.weather != session.weather {
            session.weather = updated.weather
            // Le vent relatif dépend des observations : l'analyse les prend en compte.
            let refreshed = await app.analysis(for: session, temporary: temporary)
            guard !Task.isCancelled else { return }
            analysis = refreshed
        }
        guard !Task.isCancelled else { return }
        phases[.weather] = .ready
        let session = self.session
        let exposure = await Task.detached(priority: .utility) {
            WindExposure(points: session.gpsPoints, weather: session.weather, pauses: session.pauses)
        }.value
        if !Task.isCancelled { windExposure = exposure }
    }

    private func load_air(_ app: PhoneAppModel) async {
        guard phase(.air) != .ready else { return }
        #if DEBUG
        if LaunchArguments.is_demo_mode {
            air = ConditionsCenter.demo_air(session.startDate)
            phases[.air] = .ready
            return
        }
        #endif
        let found = await app.conditions.air(for: session)
        guard !Task.isCancelled else { return }
        air = found
        phases[.air] = .ready
    }

    private func load_nights(_ app: PhoneAppModel, force: Bool = false) async {
        guard force || phase(.nights) != .ready else { return }
        if !LaunchArguments.is_demo_mode {
            let report = await app.recovery(for: session, temporary: temporary, force: force)
            guard !Task.isCancelled else { return }
            if let report { recovery = report }
        }
        variability = recovery?.previousNightDetail?.report.hrvSdnnMsAverage
        variabilityIsNight = true
        #if DEBUG
        if LaunchArguments.is_demo_mode {
            variability = 48
            recovery = recovery ?? DemoPages.recovery
        }
        #endif
        phases[.nights] = .ready
        guard variability == nil, !LaunchArguments.is_demo_mode else { return }
        let samples = await HealthKitRecoveryReader().fetch_hrv_sdnn_samples(start: session.startDate.addingTimeInterval(-86_400), end: session.startDate)
        if !Task.isCancelled { (variability, variabilityIsNight) = (RunningMath.mean(samples.map(\.value)), false) }
    }

    private func load_after_effort(_ app: PhoneAppModel) async {
        guard phase(.afterEffort) != .ready else { return }
        #if DEBUG
        if LaunchArguments.is_demo_mode {
            let peak = session.heartRateSamples.last?.value ?? 160
            afterEffort = (0...36).map { MetricSample(timestamp: session.endDate.addingTimeInterval(Double($0) * 5), value: 95 + (peak - 95) * exp(-Double($0) / 9)) }
            phases[.afterEffort] = .ready
            return
        }
        #endif
        let samples = await app.post_workout_heart_rate(for: session, temporary: temporary)
        guard !Task.isCancelled else { return }
        afterEffort = samples
        phases[.afterEffort] = .ready
    }

    /// Moyennes des séances du même sport sur les 180 jours précédents.
    private func compare_with_usual(_ app: PhoneAppModel) {
        let isRun = SessionDigest.is_run(session.activityTypeName)
        let since = session.startDate.addingTimeInterval(-180 * 86_400)
        let others = app.digests.digests.filter {
            $0.id != session.id && $0.start < session.startDate && $0.start >= since && (isRun ? $0.isRun : $0.activity == session.activityTypeName)
        }
        typicalCount = others.count
        guard others.count >= 3 else { typical = []; return }
        func mean(_ value: (SessionDigest) -> Double?) -> Double? {
            let values = others.compactMap(value)
            return values.count >= 3 ? values.reduce(0, +) / Double(values.count) : nil
        }
        typical = [mean { $0.activeSeconds > 0 && $0.meters > 0 ? $0.meters / $0.activeSeconds * 3.6 : nil }, mean(\.power), mean(\.meanHeart),
                   mean(\.ascent), mean { $0.meters > 0 ? $0.meters / 1000 : nil }, mean { $0.activeSeconds / 60 }]
    }

    /// Commune de départ (et d'arrivée), demandée une seule fois par séance.
    private func resolve_place(_ app: PhoneAppModel) async {
        guard place == nil else { return }
        let found = await app.conditions.place(id: session.id, start: geometry?.start, finish: geometry?.finish)
        if !Task.isCancelled { place = found }
    }
}
