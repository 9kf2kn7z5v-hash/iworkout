#if DEBUG
import Foundation
import Testing
import iWorkoutShared

@Suite("Fixtures de vérification (IW-UI-01-C01)")
struct DemoFixturesTests {

    /// Store temporaire propre au test.
    private func make_store() throws -> SessionStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-demo-test-\(UUID().uuidString)", isDirectory: true)
        return SessionStore(directory: directory)
    }

    @Test("Semis : le magasin est remplacé par les 6 séances déterministes")
    func seed_replaces_store() throws {
        let store = try make_store()
        DemoSessionSeeder.seed(store: store)
        // IW-UI-01-C02 : 5 séances historiques + course de référence ~13 km.
        #expect(store.count == 6)
        // Identifiants fixes : reproductible à chaque exécution.
        #expect(store.load_all().map(\.id).sorted(by: { $0.uuidString < $1.uuidString })[0]
            == UUID(uuidString: "CCCC0001-0000-0000-0000-000000000001")!)
    }

    @Test("Semis idempotent : deux semis successifs donnent le même jeu")
    func seed_is_idempotent() throws {
        let store = try make_store()
        DemoSessionSeeder.seed(store: store)
        let first = store.load_all().map { "\($0.id)-\($0.distanceMeters)" }
        DemoSessionSeeder.seed(store: store)
        let second = store.load_all().map { "\($0.id)-\($0.distanceMeters)" }
        #expect(first == second)
    }

    /// Correction P0 : l'allure des fixtures est en s/km réalistes
    /// (1000 m / vitesse m/s), cohérente avec l'allure globale dérivée
    /// (distance / durée). L'ancienne formule 3600 / v_mps produisait
    /// ~1160 s/km au lieu de ~320 s/km (facteur 3,6).
    @Test("Allures des fixtures : cohérentes avec la distance et la durée")
    func fixture_pace_consistency() throws {
        let store = try make_store()
        DemoSessionSeeder.seed(store: store)
        for session in store.load_all() {
            if let pace = session.avgPaceSecPerKm, session.paceSamples.count > 0 {
                // Plage d'allure de course réaliste (4'00" à 7'30"/km).
                #expect(pace > 240 && pace < 450, "Allure globale \(pace) s/km hors plage réaliste")
                let meanInstant = session.paceSamples.map(\.value).reduce(0, +) / Double(session.paceSamples.count)
                #expect(meanInstant > 240 && meanInstant < 450, "Allure instantanée \(meanInstant) s/km hors plage réaliste")
                // L'allure moyenne instantanée doit suivre l'allure globale (±10 %).
                #expect(abs(meanInstant - pace) / pace < 0.10)
            }
        }
    }

    @Test("Fixture activité Santé : tracé, FC et allure cohérente")
    func health_workout_fixture() {
        let workout = DemoSessionSeeder.make_health_workout()
        #expect(workout.routePoints.count > 100)
        #expect(workout.heartRateSamples.count > 100)
        #expect(workout.sourceName == "Apple Watch")
        #expect(workout.vo2maxMlPerKgMin != nil)
        // Allure globale cohérente avec distance et durée (±5 %).
        if let distance = workout.distanceMeters, let pace = workout.avgPaceSecPerKm, distance > 0 {
            let derived = workout.duration * 1000.0 / distance
            #expect(abs(pace - derived) / derived < 0.05)
            #expect(pace > 240 && pace < 450)
        } else {
            Issue.record("Distance ou allure absente de la fixture Santé")
        }
    }
}
#endif
