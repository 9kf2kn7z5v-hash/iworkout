import Foundation
import Testing
import iWorkoutShared

@Suite("Trim de l'historique (règle des 20 séances)")
struct SessionStoreTrimTests {

    private func make_session(id: UUID, start: TimeInterval) -> RunningSession {
        RunningSession(
            id: id,
            startDate: Date(timeIntervalSince1970: start),
            endDate: Date(timeIntervalSince1970: start + 3000),
            sourceDevice: "watch"
        )
    }

    @Test("Moins de séances que la limite : rien n'est supprimé")
    func below_limit_untouched() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        try store.save(make_session(id: UUID(), start: 1_700_000_000))
        try store.save(make_session(id: UUID(), start: 1_700_100_000))

        let deleted = store.trim_to(limit: 20, protectedIDs: [])
        #expect(deleted == 0)
        #expect(store.count == 2)
    }

    @Test("Plus de 20 séances : les plus anciennes sont supprimées")
    func trims_oldest() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        // 25 séances espacées de 100 s ; la plus récente porte ce marqueur.
        var newest: RunningSession?
        for index in 0..<25 {
            let session = make_session(id: UUID(), start: 1_700_000_000 + Double(index) * 100)
            if index == 24 {
                newest = session
            }
            try store.save(session)
        }

        let deleted = store.trim_to(limit: 20, protectedIDs: [])
        #expect(deleted == 5)
        #expect(store.count == 20)
        if let newest {
            #expect(store.load(id: newest.id) != nil)
        }
    }

    @Test("Séance non synchronisée (protégée) : jamais supprimée, même au-delà de la limite")
    func protected_session_never_deleted() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        // 22 séances : sans protection, 2 seraient supprimées.
        var oldest: RunningSession?
        for index in 0..<22 {
            let session = make_session(id: UUID(), start: 1_700_000_000 + Double(index) * 100)
            if index == 0 {
                oldest = session
            }
            try store.save(session)
        }
        // La séance la plus ancienne est encore en attente de transfert (non accusée).
        if let oldest {
            let deleted = store.trim_to(limit: 20, protectedIDs: [oldest.id])
            #expect(deleted == 1)
            #expect(store.count == 21)
            #expect(store.load(id: oldest.id) != nil)
        }
    }

    @Test("Toutes protégées : aucune suppression possible")
    func all_protected_nothing_deleted() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SessionStore(directory: directory)
        var ids: Set<UUID> = []
        for index in 0..<25 {
            let session = make_session(id: UUID(), start: 1_700_000_000 + Double(index) * 100)
            ids.insert(session.id)
            try store.save(session)
        }

        let deleted = store.trim_to(limit: 20, protectedIDs: ids)
        #expect(deleted == 0)
        #expect(store.count == 25)
    }
}
