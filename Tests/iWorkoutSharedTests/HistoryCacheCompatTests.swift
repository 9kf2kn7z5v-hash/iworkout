import Foundation
import Testing
import iWorkoutShared

@Suite("Cache d'historique enrichi — rétrocompatibilité et roundtrip (IW-01-C03)")
struct HistoryCacheCompatTests {

    private func make_enrichment(workoutID: String) -> HealthWorkoutEnrichment {
        HealthWorkoutEnrichment(
            workoutID: workoutID,
            heartRateSamples: [MetricSample(timestamp: Date(timeIntervalSince1970: 1_700_000_000), value: 150)],
            routePoints: [],
            vo2max: VO2maxInfo(valueMlPerKgMin: 50.5, sampleDate: Date(timeIntervalSince1970: 1_700_003_000), source: "healthkit"),
            gpsMeanAccuracyMeters: 6,
            gpsWorstAccuracyMeters: 18,
            enrichedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    private func make_analysis(sessionID: UUID) -> SessionAnalysis {
        var analysis = SessionAnalysis(sessionId: sessionID)
        analysis.computedAt = Date(timeIntervalSince1970: 1_800_000_000)
        return analysis
    }

    @Test("JSON v1 (sans clés d'enrichissement) : décodage avec dictionnaires vides")
    func legacy_v1_json_decodes() throws {
        let session = RunningSession(id: UUID(), startDate: .now, endDate: .now.addingTimeInterval(60), sourceDevice: "watch")
        // Encodage forcé au format v1 : uniquement les trois clés historiques.
        let sessionData = try JSONEncoder().encode(session)
        let sessionJSON = try JSONSerialization.jsonObject(with: sessionData) as! [String: Any]
        let v1: [String: Any] = [
            "lastUpdated": Date().timeIntervalSince1970,
            "localSessions": [sessionJSON],
            "healthWorkouts": []
        ]
        let data = try JSONSerialization.data(withJSONObject: v1)
        let decoded = try JSONDecoder().decode(HistoryCache.self, from: data)
        #expect(decoded.workoutEnrichments.isEmpty)
        #expect(decoded.sessionAnalyses.isEmpty)
        #expect(decoded.localSessions.count == 1)
    }

    @Test("Roundtrip complet : enrichissements et analyses conservés")
    func enriched_cache_roundtrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = HistoryCacheStore(directory: directory)
        let sessionID = UUID()
        let workoutID = UUID().uuidString
        let cache = HistoryCache(
            lastUpdated: Date(timeIntervalSince1970: 1_800_000_000),
            localSessions: [RunningSession(id: sessionID, startDate: .now, endDate: .now.addingTimeInterval(60), sourceDevice: "watch")],
            healthWorkouts: [],
            workoutEnrichments: [workoutID: make_enrichment(workoutID: workoutID)],
            sessionAnalyses: [sessionID.uuidString: make_analysis(sessionID: sessionID)]
        )
        store.save(cache)

        let loaded = store.load()
        #expect(loaded != nil)
        if let loaded {
            #expect(loaded.workoutEnrichments[workoutID]?.vo2max?.valueMlPerKgMin == 50.5)
            #expect(loaded.sessionAnalyses[sessionID.uuidString] != nil)
            #expect(loaded.localSessions.count == 1)
        }
    }

    @Test("Vide par défaut : un cache sans option porte des dictionnaires vides")
    func default_dictionaries_are_empty() {
        let cache = HistoryCache(lastUpdated: .now, localSessions: [], healthWorkouts: [])
        #expect(cache.workoutEnrichments.isEmpty)
        #expect(cache.sessionAnalyses.isEmpty)
    }
}
