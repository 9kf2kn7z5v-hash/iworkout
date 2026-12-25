import Foundation
import Testing
import iWorkoutShared

/// Empreinte de la séance source dans le sidecar d'analyse (IW-UI-01-C04) :
/// un sidecar calculé sur une séance antérieure (re-seed démo, enrichissement
/// d'une séance importée) doit être détecté et recalculé au premier accès.
@Suite("Empreinte de séance du sidecar d'analyse")
struct SessionAnalysisFingerprintTests {

    private static func make_session() -> RunningSession {
        let start = Date(timeIntervalSinceReferenceDate: 8_000_000)
        return RunningSession(
            id: UUID(uuidString: "CCCC0001-0000-0000-0000-00000000A001")!,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            sourceDevice: "test"
        )
    }

    @Test("Empreinte stable après un aller-retour encodage/décodage")
    func fingerprint_stable_across_round_trip() throws {
        let session = Self.make_session()
        let data = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(RunningSession.self, from: data)
        #expect(SessionAnalysis.fingerprint(of: session) == SessionAnalysis.fingerprint(of: decoded))
    }

    @Test("Empreinte changée quand la séance est décalée dans le temps (re-seed)")
    func fingerprint_changes_when_session_shifted() {
        let session = Self.make_session()
        var shifted = session
        shifted.startDate = session.startDate.addingTimeInterval(4918)
        shifted.endDate = session.endDate.addingTimeInterval(4918)
        #expect(SessionAnalysis.fingerprint(of: session) != SessionAnalysis.fingerprint(of: shifted))
    }

    @Test("Empreinte changée quand une série d'échantillons est enrichie")
    func fingerprint_changes_when_samples_enriched() {
        let session = Self.make_session()
        var enriched = session
        enriched.stepCountSamples.append(MetricSample(timestamp: session.endDate, value: 1234))
        #expect(SessionAnalysis.fingerprint(of: session) != SessionAnalysis.fingerprint(of: enriched))
    }

    @Test("Sidecar sans empreinte (version antérieure) jamais à jour")
    func legacy_sidecar_without_fingerprint_is_stale() {
        let analysis = SessionAnalysis(sessionId: UUID())
        #expect(analysis.sourceFingerprint == nil)
        #expect(!analysis.is_current(for: Self.make_session()))
    }

    @Test("Empreinte correspondante : sidecar à jour")
    func matching_fingerprint_is_current() {
        let session = Self.make_session()
        var analysis = SessionAnalysis(sessionId: session.id)
        analysis.sourceFingerprint = SessionAnalysis.fingerprint(of: session)
        #expect(analysis.is_current(for: session))
    }
}

@Suite("IW fiabilité — version des analyses")
struct AnalysisVersionTests {
    @Test func stale_formula_version_invalidates_matching_fingerprint() {
        let start = Date(timeIntervalSince1970: 100)
        let session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(60), sourceDevice: "test")
        var analysis = SessionAnalysis(sessionId: session.id)
        analysis.sourceFingerprint = SessionAnalysis.fingerprint(of: session)
        analysis.version = SessionAnalysis.currentVersion - 1
        #expect(!analysis.is_current(for: session))
    }

    /// Chaque série et chaque agrégat doivent compter, quelle que soit leur position.
    @Test func every_series_changes_the_fingerprint() {
        let session = DigestFixture.sessions[10]
        let reference = SessionAnalysis.fingerprint(of: session)
        var edits: [RunningSession] = []
        func edit(_ change: (inout RunningSession) -> Void) { var copy = session; change(&copy); edits.append(copy) }
        edit { $0.heartRateSamples[$0.heartRateSamples.count / 2] = MetricSample(timestamp: $0.heartRateSamples[$0.heartRateSamples.count / 2].timestamp, value: 99) }
        edit { $0.powerSamples.removeLast() }
        edit { $0.gpsPoints.removeFirst() }
        edit { swap(&$0.powerSamples, &$0.cadenceSamples) }
        edit { $0.distanceMeters += 1 }
        edit { $0.revision += 1 }
        edit { $0.activeEnergyIntervals = [EnergyInterval(start: $0.startDate, end: $0.endDate, kilocalories: 1)] }
        #expect(Set(edits.map { SessionAnalysis.fingerprint(of: $0) } + [reference]).count == edits.count + 1)
        #expect(SessionAnalysis.fingerprint(of: session) == reference)
    }
}
