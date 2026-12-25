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
}
