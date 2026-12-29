import Foundation
import Testing
import iWorkoutShared

@Suite("Suppression d'une séance")
struct SessionDeletionTests {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("suppression-" + UUID().uuidString) }
    private func session(copy: UUID? = nil) -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var value = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(600), sourceDevice: "Apple Watch")
        value.healthKitUUID = copy?.uuidString
        return value
    }

    @Test("Seule la séance choisie est effacée, et la montre ne peut pas la ramener")
    func erase() throws {
        let directory = folder(), store = SessionStore(directory: directory), copy = UUID()
        defer { try? FileManager.default.removeItem(at: directory) }
        let doomed = session(copy: copy), kept = session()
        try store.save(doomed); try store.save(kept)
        try store.save_weather([WeatherSnapshot](), for: doomed.id)
        try store.erase(doomed)
        #expect(!store.contains(id: doomed.id))
        #expect(store.load(id: kept.id)?.id == kept.id)
        #expect(store.manifest().map(\.id) == [kept.id])
        #expect(store.deleted_ids() == [doomed.id, copy])
        #expect(throws: SessionStoreError.self) { _ = try store.merge(doomed) }
        #expect(SessionStore(directory: directory).load(id: doomed.id) == nil)
    }

    @Test("Des séances reçues en même temps, en arrière-plan, sont toutes gardées une seule fois")
    func concurrent() async throws {
        let directory = folder(), store = SessionStore(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let received = (0..<12).map { _ in session() }
        // La montre peut renvoyer une séance déjà en route : par fragments, puis par fichier.
        let saved = await withTaskGroup(of: UUID?.self) { group in
            for item in received + received { group.addTask { (try? store.merge(item))?.id } }
            return await group.reduce(into: [UUID]()) { list, id in if let id { list.append(id) } }
        }
        #expect(saved.count == 24)
        #expect(Set(store.manifest().map(\.id)) == Set(received.map(\.id)))
        #expect(store.manifest().count == 12)
    }

    @Test("Une liste de suppressions illisible bloque l'effacement au lieu d'être écrasée")
    func damaged() throws {
        let directory = folder(), store = SessionStore(directory: directory), kept = session()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.save(kept)
        try Data("abîmé".utf8).write(to: directory.appendingPathComponent("deleted-sessions.plist"))
        #expect(throws: (any Error).self) { try store.erase(kept) }
        #expect(store.contains(id: kept.id))
    }

    @Test("La demande d'effacement survit au transport")
    func message() throws {
        let id = UUID()
        let text = try SyncEnvelope(kind: .sessionDelete, payload: .sessionDelete(ids: [id])).encoded_base64()
        let back = try #require(SyncEnvelope.decode(base64: text))
        guard case .sessionDelete(let ids) = back.payload else { Issue.record("mauvais message"); return }
        #expect(back.kind == .sessionDelete && ids == [id])
    }

    @Test("Une copie à effacer de Santé reste en attente jusqu'à la réussite, ou deux jours si elle est introuvable")
    func pending() throws {
        let name = "suppression-" + UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let list = PendingHealthDeletions(defaults: defaults), first = UUID(), second = UUID(), now = Date(timeIntervalSince1970: 1_780_000_000)
        list.add([first, second], now: now)
        list.add([first], now: now.addingTimeInterval(86_400))
        #expect(Set(PendingHealthDeletions(defaults: defaults).ids) == [first, second])
        list.missing(first, now: now.addingTimeInterval(86_400))
        #expect(list.ids.contains(first))
        list.missing(first, now: now.addingTimeInterval(PendingHealthDeletions.settlingDelay + 1))
        #expect(list.ids == [second])
        list.finish(second)
        #expect(list.ids.isEmpty)
    }
}
