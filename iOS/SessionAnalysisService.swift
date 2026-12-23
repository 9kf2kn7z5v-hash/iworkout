import Foundation
import iWorkoutShared

/// Service d'analyse post-séance (côté iPhone) : calcule et persiste le sidecar
/// versionné `<id>.analysis.json` à partir des calculateurs purs partagés.
/// L'analyse est recalculable à la demande ; elle ne modifie jamais la donnée brute.
@MainActor
public final class SessionAnalysisService {

    private let analysisStore: SessionAnalysisStore
    /// Fournisseur des paramètres courants (appelé sur l'acteur principal).
    private var settingsProvider: (@MainActor () -> AppSettings)?

    public init(analysisStore: SessionAnalysisStore = SessionAnalysisStore()) {
        self.analysisStore = analysisStore
    }

    /// Enregistre le fournisseur des paramètres courants ;
    /// à appeler après l'initialisation complète de l'appelant.
    public func set_settings_provider(_ provider: @escaping @MainActor () -> AppSettings) {
        settingsProvider = provider
    }

    /// Charge et calcule l’analyse hors du thread d’interface.
    public func analysis_for_display(for session: RunningSession, readOnly: Bool) async -> SessionAnalysis {
        let settings = settingsProvider?() ?? AppSettings()
        let parameters = SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            trimpGender: settings.trimpGender
        )
        let store = analysisStore
        return await Task.detached(priority: .userInitiated) {
            let previous = readOnly ? nil : store.load(sessionID: session.id)
            if let previous, previous.version >= SessionAnalysis.currentVersion, previous.is_current(for: session) {
                return previous
            }
            var result = SessionAnalysisCalculator.compute(session: session, parameters: parameters)
            if !readOnly {
                result.sourceFingerprint = SessionAnalysis.fingerprint(of: session)
                result.postWorkoutHeartRate = previous?.postWorkoutHeartRate
                if let recovery = previous?.recovery,
                   [recovery.night, recovery.previousNightDetail?.report].compactMap({ $0 }).allSatisfy({ $0.trace.formulaVersion == SleepRecoveryMath.formulaVersion }) {
                    result.recovery = recovery
                }
                try? store.save(result)
            }
            return result
        }.value
    }

    /// Calcule l'analyse complète d'une séance et persiste le sidecar.
    /// Un rapport de récupération déjà calculé est conservé à travers le recalcul.
    public func compute_and_save(for session: RunningSession) -> SessionAnalysis {
        let settings = settingsProvider?() ?? AppSettings()
        let parameters = SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            trimpGender: settings.trimpGender
        )
        var analysis = SessionAnalysisCalculator.compute(session: session, parameters: parameters)
        // Empreinte de la séance source : détecte au chargement toute séance
        // modifiée après le calcul (re-seed démo, enrichissement d'import).
        analysis.sourceFingerprint = SessionAnalysis.fingerprint(of: session)
        analysis.postWorkoutHeartRate = analysisStore.load(sessionID: session.id)?.postWorkoutHeartRate
        if let previous = analysisStore.load(sessionID: session.id), let recovery = previous.recovery,
           [recovery.night, recovery.previousNightDetail?.report].compactMap({ $0 }).allSatisfy({ $0.trace.formulaVersion == SleepRecoveryMath.formulaVersion }) {
            analysis.recovery = recovery
        }
        try? analysisStore.save(analysis)
        return analysis
    }

    /// Charge le sidecar existant (nil si absent, illisible ou calculé avec une
    /// version de formule antérieure : le premier accès déclenche alors un recalcul).
    public func load_analysis(for sessionID: UUID) -> SessionAnalysis? {
        var result = analysisStore.load(sessionID: sessionID)
        if let analysis = result {
            if analysis.version < SessionAnalysis.currentVersion {
                result = nil
            }
        }
        return result
    }

    /// Supprime le sidecar (la donnée brute de la séance n'est jamais touchée).
    public func delete_analysis(for sessionID: UUID) {
        analysisStore.delete(sessionID: sessionID)
    }

    /// Remplace le rapport de récupération dans le sidecar (remplissage après synchronisation).
    /// Si l'analyse complète n'a pas encore été calculée, un sidecar partiel est créé :
    /// les données de récupération ne sont jamais perdues en attente du premier calcul.
    public func update_recovery(_ recovery: RecoveryReport, for sessionID: UUID) {
        var analysis = analysisStore.load(sessionID: sessionID)
        if analysis == nil {
            analysis = SessionAnalysis(sessionId: sessionID)
        }
        if var mutable = analysis {
            mutable.recovery = recovery
            mutable.computedAt = Date()
            try? analysisStore.save(mutable)
        }
    }

    public func post_workout_heart_rate(for session: RunningSession, readOnly: Bool) async -> [MetricSample] {
        if let cached = analysisStore.load(sessionID: session.id)?.postWorkoutHeartRate, !cached.isEmpty {
            return cached
        }
        guard session.endDate.addingTimeInterval(120) <= Date() else { return [] }
        let samples = await HealthKitRecoveryReader().fetch_heart_rate_samples(
            start: session.endDate, end: session.endDate.addingTimeInterval(120))
        let valid = samples.filter { $0.value.isFinite && (30...240).contains($0.value) }
            .sorted { $0.timestamp < $1.timestamp }
        if !readOnly, !valid.isEmpty, var analysis = analysisStore.load(sessionID: session.id) {
            analysis.postWorkoutHeartRate = valid
            try? analysisStore.save(analysis)
        }
        return valid
    }
}
