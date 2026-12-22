import Foundation
import Testing
import iWorkoutShared

@Suite("Stockage local des séances")
struct SessionStoreTests {

    /// Référentielle commune aux tests du store.
    private func make_session(id: UUID, start: TimeInterval) -> RunningSession {
        let session = RunningSession(
            id: id,
            startDate: Date(timeIntervalSince1970: start),
            endDate: Date(timeIntervalSince1970: start + 3000),
            sourceDevice: "watch"
        )
        return session
    }

    @Test("Météo archivée durable et isolée des séances")
    func weather_archive_persists() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = WeatherSnapshot(observedAt: date, fetchedAt: date, latitude: 46, longitude: -1,
            temperatureCelsius: 12, apparentTemperatureCelsius: 10, conditionCode: "rain",
            symbolName: "cloud.rain", source: .openMeteoArchive)
        try SessionStore(directory: directory).save_weather([snapshot], for: id)
        let reopened = SessionStore(directory: directory)
        #expect(reopened.load_weather(for: id) == [snapshot])
        #expect(reopened.load_weather(for: UUID()).isEmpty)
        #expect(reopened.load_all().isEmpty)
    }

    @Test("Sauvegarde puis chargement : contenu identique")
    func save_and_load() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        let session = make_session(id: UUID(), start: 1_700_000_000)
        try store.save(session)

        let loaded = store.load(id: session.id)
        #expect(loaded != nil)
        if let loaded {
            #expect(loaded == session)
        }
    }

    @Test("Re-sauvegarde du même UUID : idempotence (pas de doublon)")
    func save_is_idempotent() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        let id = UUID()
        var first = make_session(id: id, start: 1_700_000_000)
        try store.save(first)

        first.revision = 2
        first.distanceMeters = 5000
        try store.save(first)

        #expect(store.count == 1)
        let loaded = store.load(id: id)
        #expect(loaded?.revision == 2)
        #expect(loaded?.distanceMeters == 5000)
    }

    @Test("Tri chronologique décroissant")
    func load_all_sorted_descending() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        let old = make_session(id: UUID(), start: 1_700_000_000)
        let recent = make_session(id: UUID(), start: 1_700_100_000)
        let middle = make_session(id: UUID(), start: 1_700_050_000)
        try store.save(old)
        try store.save(recent)
        try store.save(middle)

        let all = store.load_all()
        #expect(all.count == 3)
        #expect(all.first?.id == recent.id)
        #expect(all.last?.id == old.id)
    }

    @Test("Suppression d'une séance")
    func delete_session() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        let session = make_session(id: UUID(), start: 1_700_000_000)
        try store.save(session)
        #expect(store.count == 1)

        store.delete(id: session.id)
        #expect(store.count == 0)
        #expect(store.load(id: session.id) == nil)
    }

    @Test("Chargement d'un fichier corrompu : nil sans crash")
    func corrupted_file_returns_nil() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let id = UUID()
        let fileURL = directory.appendingPathComponent(id.uuidString + ".json")
        try Data("pas du json".utf8).write(to: fileURL)

        let store = SessionStore(directory: directory)
        #expect(store.load(id: id) == nil)
        #expect(store.count == 0)
    }
}

@Suite("IW fiabilité — intégrité du stockage")
struct StoreIntegrityTests {
    @Test func pending_snapshot_and_wrong_filename_are_not_history() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(directory: directory)
        let start = Date(timeIntervalSince1970: 1000)
        let session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(60), sourceDevice: "test")
        let data = try JSONEncoder().encode(session)
        try data.write(to: directory.appendingPathComponent(".in-progress.json"))
        try data.write(to: directory.appendingPathComponent(UUID().uuidString + ".json"))
        #expect(store.load_all().isEmpty)
        try store.save(session)
        #expect(store.load_all().count == 1)
    }
}
