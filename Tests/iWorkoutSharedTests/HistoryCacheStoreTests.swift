import Foundation
import Testing
import iWorkoutShared

@Suite("Cache persistant de l'historique montre")
struct HistoryCacheStoreTests {

    private func make_cache() -> HistoryCache {
        let session = RunningSession(
            id: UUID(),
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_030_000),
            sourceDevice: "watch"
        )
        let workout = HealthWorkout(
            id: UUID().uuidString,
            startDate: Date(timeIntervalSince1970: 1_700_100_000),
            duration: 3000,
            activityTypeName: "Course à pied",
            sourceName: "Autre App",
            distanceMeters: 4200,
            avgPaceSecPerKm: 340,
            minHeartRate: nil,
            avgHeartRate: nil,
            maxHeartRate: nil,
            activeEnergyKcal: nil,
            routePoints: [],
            heartRateSamples: [],
            vo2maxMlPerKgMin: nil,
            gpsMeanAccuracyMeters: nil,
            gpsWorstAccuracyMeters: nil
        )
        return HistoryCache(lastUpdated: Date(timeIntervalSince1970: 1_800_000_000), localSessions: [session], healthWorkouts: [workout])
    }

    @Test("Sauvegarde puis chargement : contenu identique (consultation hors ligne)")
    func save_load_roundtrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = HistoryCacheStore(directory: directory)
        let cache = make_cache()
        store.save(cache)

        let loaded = store.load()
        #expect(loaded != nil)
        if let loaded {
            #expect(loaded.lastUpdated == cache.lastUpdated)
            #expect(loaded.localSessions.count == 1)
            #expect(loaded.healthWorkouts.count == 1)
            if let workout = loaded.healthWorkouts.first {
                #expect(workout.distanceMeters == 4200)
            }
        }
    }

    @Test("Cache absent : nil (jamais d'échec vers l'appelant)")
    func missing_cache_returns_nil() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = HistoryCacheStore(directory: directory)
        #expect(store.load() == nil)
    }

    @Test("Fichier corrompu : nil (le repli cache ne plante pas)")
    func corrupted_cache_returns_nil() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("watch-history-cache.json")
        try Data("pas du json".utf8).write(to: fileURL)

        let store = HistoryCacheStore(directory: directory)
        #expect(store.load() == nil)
    }
}
