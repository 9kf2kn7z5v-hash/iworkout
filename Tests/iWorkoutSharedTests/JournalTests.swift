import Foundation
import Testing
import iWorkoutShared

@Suite("Journal de course")
struct JournalTests {
    private func run(_ date: Date, id: UUID = UUID()) -> RunningSession {
        var s = RunningSession(id: id, startDate: date, endDate: date + 1800, sourceDevice: "test")
        s.distanceMeters = 5_000
        s.activeDuration = 1_800
        return s
    }

    @Test("Une seule annotation Santé et montre, sans mutation de l’original")
    func canonicalKey() {
        let id = UUID()
        var local = run(.now)
        local.healthKitUUID = id.uuidString
        let imported = run(local.startDate, id: id)
        var journal = SessionJournal()
        let equipment = SessionJournal.Equipment(name: "Paire 1", initialMeters: 3_000)
        journal.equipment = [equipment]
        var fields = SessionJournal.Entry(session: local)
        fields.intent = .race
        fields.title = "Compétition"
        fields.equipment = equipment.id
        fields.effort = 8
        journal.entries[SessionJournal.key(local)] = fields
        #expect(journal.annotated(imported).name == "Compétition")
        #expect(journal.annotated(local).intent == .race)
        #expect(local.intent == nil)
        #expect(journal.mileage([local, imported])[equipment.id] == 8_000)
        let totals = journal.totals([local, imported], period: .year, on: local.startDate)
        #expect(totals.races == 1)
        #expect(totals.effortLoad == 240)
        #expect(totals.count == 1)
    }

    @Test("Bornes mensuelles semi-ouvertes à travers le changement d’heure et exclusion des copies")
    func periods() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let march = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let april = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 1)))
        var copy = run(march)
        copy.dataSource = "iworkout-edit"
        let sessions = [run(march - 1), run(march), run(april - 1), run(april), copy]
        let totals = SessionJournal().totals(sessions, period: .month, on: march, calendar: calendar)
        #expect(totals.count == 2)
        #expect(totals.days.count == 2)
        #expect(totals.meters == 10_000)
        #expect(totals.avgPace == 360)
    }

    @Test("Écritures indépendantes sérialisées et préservation d’un journal illisible")
    func storage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionJournalStore(directory: folder)
        let session = run(.now)
        async let addGoal = store.update { $0.distanceGoals["week"] = 20_000 }
        async let addEntry = store.update { $0.entries[session.id] = .init(session: session) }
        _ = try await (addGoal, addEntry)
        let loaded = try await store.load()
        #expect(loaded.distanceGoals["week"] == 20_000)
        #expect(loaded.entries.count == 1)
        let url = folder.appendingPathComponent("SessionJournal-v1.plist")
        let bytes = Data("corrompu".utf8)
        try bytes.write(to: url)
        do {
            try await store.update { $0.entries = [:] }
            Issue.record("Écriture refusée attendue")
        } catch { #expect(try Data(contentsOf: url) == bytes) }
    }
}
