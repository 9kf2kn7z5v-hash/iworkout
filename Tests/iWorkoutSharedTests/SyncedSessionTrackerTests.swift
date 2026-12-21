import Foundation
import Testing
import iWorkoutShared

@Suite("Suivi des séances synchronisées (protection du trim)")
struct SyncedSessionTrackerTests {

    private func make_tracker() -> (SyncedSessionTracker, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iworkout-test-\(UUID().uuidString)", isDirectory: true)
        return (SyncedSessionTracker(directory: directory), directory)
    }

    @Test("Aucun accusé persisté : ensemble vide")
    func empty_by_default() throws {
        let (tracker, directory) = make_tracker()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(tracker.acked_ids().isEmpty)
    }

    @Test("Marquage puis relecture : l'identifiant est persisté")
    func mark_then_reload() throws {
        let (tracker, directory) = make_tracker()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        tracker.mark_acked(id)

        // Un tracker neuf sur le même dossier retrouve l'accusé (persistance réelle).
        let reloaded = SyncedSessionTracker(directory: directory)
        #expect(reloaded.is_acked(id))
        #expect(tracker.acked_ids().contains(id))
    }

    @Test("Marquage idempotent : un seul identifiant conservé")
    func mark_is_idempotent() throws {
        let (tracker, directory) = make_tracker()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        tracker.mark_acked(id)
        tracker.mark_acked(id)
        tracker.mark_acked(id)

        #expect(tracker.acked_ids().count == 1)
    }

    @Test("Plusieurs accusés : tous conservés")
    func multiple_acks() throws {
        let (tracker, directory) = make_tracker()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = UUID()
        let second = UUID()
        tracker.mark_acked(first)
        tracker.mark_acked(second)

        let ids = tracker.acked_ids()
        #expect(ids.count == 2)
        #expect(ids.contains(first))
        #expect(ids.contains(second))
    }
}
