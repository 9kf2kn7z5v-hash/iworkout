import Foundation
import iWorkoutShared

/// Analyse post-séance : calcule et conserve le sidecar versionné `<id>.analysis.json`
/// à partir des calculateurs partagés. Aucun décodage, calcul ni enregistrement ne passe
/// par le fil de l'interface, et les écritures d'une même analyse ne se croisent pas.
/// L'analyse est toujours recalculable ; elle ne modifie jamais la donnée brute.
actor SessionAnalysisService {
    /// Séances enregistrées dans l'app.
    private let saved: SessionAnalysisStore
    /// Activités Santé consultées sans être importées : analyses recalculables, donc en cache.
    private let cached: SessionAnalysisStore

    init(saved: SessionAnalysisStore = SessionAnalysisStore(),
         cached: SessionAnalysisStore = SessionAnalysisStore(directory: StorageLocation.caches.appendingPathComponent("analyses", isDirectory: true))) {
        self.saved = saved
        self.cached = cached
    }

    static func parameters(_ settings: AppSettings) -> SessionAnalysisCalculator.Parameters {
        SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            trimpGender: settings.trimpGender
        )
    }

    /// Analyse de la séance complète : relue si elle correspond encore aux mesures et aux
    /// réglages, recalculée sinon. La récupération déjà obtenue est conservée.
    func analysis(for session: RunningSession, settings: AppSettings, temporary: Bool = false, force: Bool = false) async -> SessionAnalysis {
        let parameters = Self.parameters(settings)
        let store = temporary ? cached : saved
        if !force, let previous = store.load(sessionID: session.id), previous.parameters == parameters, previous.is_current(for: session) {
            return previous
        }
        let work = Task.detached(priority: .userInitiated) {
            SessionAnalysisCalculator.compute(session: session, parameters: parameters)
        }
        var result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled else { return result }
        if let latest = store.load(sessionID: session.id) {
            result.postWorkoutHeartRate = latest.postWorkoutHeartRate
            if let recovery = latest.recovery, Self.is_usable(recovery) { result.recovery = recovery }
        }
        try? store.save(result)
        return result
    }

    private static func is_usable(_ recovery: RecoveryReport) -> Bool {
        [recovery.night, recovery.previousNightDetail?.report].compactMap { $0 }
            .allSatisfy { $0.trace.formulaVersion == SleepRecoveryMath.formulaVersion }
    }

    func recovery(for sessionID: UUID, temporary: Bool = false) -> RecoveryReport? {
        (temporary ? cached : saved).load(sessionID: sessionID)?.recovery.flatMap { Self.is_usable($0) ? $0 : nil }
    }

    /// Remplace le rapport de récupération. Si l'analyse n'existe pas encore, un sidecar
    /// partiel est créé : les nuits lues ne sont jamais perdues en attendant le calcul.
    func update_recovery(_ recovery: RecoveryReport, for sessionID: UUID, temporary: Bool = false) {
        let store = temporary ? cached : saved
        var analysis = store.load(sessionID: sessionID) ?? SessionAnalysis(sessionId: sessionID)
        analysis.recovery = recovery
        analysis.computedAt = Date()
        try? store.save(analysis)
    }

    /// Fréquence cardiaque des trois minutes suivant l'arrêt, lue une seule fois dans Santé.
    func post_workout_heart_rate(for session: RunningSession, temporary: Bool = false) async -> [MetricSample] {
        let store = temporary ? cached : saved
        if let known = store.load(sessionID: session.id)?.postWorkoutHeartRate, !known.isEmpty { return known }
        guard session.endDate.addingTimeInterval(190) <= Date() else { return [] }
        let samples = await HealthKitRecoveryReader().fetch_heart_rate_samples(
            start: session.endDate, end: session.endDate.addingTimeInterval(190))
        let valid = samples.filter { $0.value.isFinite && (30...240).contains($0.value) }
            .sorted { $0.timestamp < $1.timestamp }
        if !valid.isEmpty, var analysis = store.load(sessionID: session.id) {
            analysis.postWorkoutHeartRate = valid
            try? store.save(analysis)
        }
        return valid
    }
}
