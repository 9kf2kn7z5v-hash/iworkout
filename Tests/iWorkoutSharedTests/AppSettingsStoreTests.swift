import Foundation
import Testing
import iWorkoutShared

@Suite("Persistance locale des réglages (autonomie montre)")
struct AppSettingsStoreTests {

    private func make_store() -> (AppSettingsStore, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        return (AppSettingsStore(directory: directory), directory)
    }

    @Test("Jamais de réglages persistés : nil (les défauts s'appliquent en amont)")
    func empty_by_default() throws {
        let (store, directory) = make_store()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(store.load() == nil)
    }

    @Test("Sauvegarde puis chargement : zones cardiaques conservées (survie sans lien iPhone)")
    func save_load_roundtrip() throws {
        let (store, directory) = make_store()
        defer { try? FileManager.default.removeItem(at: directory) }

        var settings = AppSettings()
        settings.restingHeartRateBpm = 52
        settings.maxHeartRateBpm = 185

        store.save(settings)

        // Un store neuf sur le même dossier retrouve les réglages (persistance réelle).
        let reloaded = AppSettingsStore(directory: directory)
        let loaded = reloaded.load()
        #expect(loaded != nil)
        if let loaded {
            #expect(loaded.restingHeartRateBpm == 52)
            #expect(loaded.maxHeartRateBpm == 185)
        }
    }

    @Test("Fichier corrompu : nil (l'app repart sur les valeurs par défaut)")
    func corrupted_returns_nil() throws {
        let (store, directory) = make_store()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("settings.json")
        try Data("pas du json".utf8).write(to: fileURL)

        #expect(store.load() == nil)
    }
}
