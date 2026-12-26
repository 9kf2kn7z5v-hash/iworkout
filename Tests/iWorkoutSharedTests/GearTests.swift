import Foundation
import Testing
import iWorkoutShared

@Suite("Usure des chaussures et des vélos")
struct GearTests {
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Paris")!
        return value
    }()

    private func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 0))! }

    private func activity(_ date: Date, _ sport: String = "Course à pied", km: Double = 10, id: UUID = UUID()) -> RunningSession {
        var session = RunningSession(id: id, startDate: date, endDate: date + 3_600, sourceDevice: "test")
        session.activityTypeName = sport
        session.distanceMeters = km * 1_000
        session.activeDuration = 3_600
        return session
    }

    private func save(_ gear: Gear, _ sports: Set<String>, in locker: inout GearLocker, now: Date) {
        locker.save(gear, sports: sports, now: now, calendar: calendar)
    }

    @Test("Affectation par défaut depuis la date de début, pour plusieurs sports")
    func defaults() {
        var locker = GearLocker()
        let shoes = Gear(kind: .shoes, brand: "Nike", model: "Pegasus", startDate: day(3, 10) + 40_000, initialMeters: 50_000)
        save(shoes, ["Course à pied", "Marche"], in: &locker, now: day(4, 1))
        let sessions = [activity(day(3, 9)), activity(day(3, 10)), activity(day(3, 12), "Course en extérieur"),
                        activity(day(3, 13), "Marche en extérieur", km: 4), activity(day(3, 14), "Cyclisme", km: 40)]
        let usage = locker.usage(sessions)[shoes.id]
        #expect(usage?.meters == 74_000)
        #expect(usage?.count == 3)
        #expect(usage?.lastDate == day(3, 13))
        #expect(shoes.name == "Nike Pegasus")
    }

    @Test("Une nouvelle paire prend la suite sans retirer les kilomètres de l’ancienne")
    func succession() {
        var locker = GearLocker()
        let old = Gear(kind: .shoes, model: "A", startDate: day(1, 1)), new = Gear(kind: .shoes, model: "B", startDate: day(6, 1))
        save(old, ["Course à pied"], in: &locker, now: day(1, 1))
        save(new, ["Course à pied"], in: &locker, now: day(6, 5))
        let sessions = [activity(day(2, 1)), activity(day(6, 2)), activity(day(7, 1)), activity(day(9, 1))]
        #expect(locker.usage(sessions)[old.id]?.meters == 10_000)
        #expect(locker.usage(sessions)[new.id]?.meters == 30_000)
        #expect(locker.item(old.id)?.defaultSports.isEmpty == true)
        #expect(locker.holder(.shoes, sport: "Course à pied", besides: old.id)?.id == new.id)
        // L'ancienne redevient la paire par défaut : à partir de maintenant seulement.
        save(locker.item(old.id)!, ["Course à pied"], in: &locker, now: day(8, 1))
        #expect(locker.usage(sessions)[old.id]?.meters == 20_000)
        #expect(locker.usage(sessions)[new.id]?.meters == 20_000)
    }

    @Test("Une paire plus ancienne ajoutée après coup s’arrête où la paire actuelle commence")
    func lateHistory() {
        var locker = GearLocker()
        let current = Gear(kind: .shoes, model: "B", startDate: day(6, 1)), former = Gear(kind: .shoes, model: "A", startDate: day(1, 1))
        save(current, ["Course à pied"], in: &locker, now: day(7, 1))
        save(former, ["Course à pied"], in: &locker, now: day(7, 1))
        let sessions = [activity(day(2, 1)), activity(day(6, 2)), activity(day(8, 1))]
        #expect(locker.usage(sessions)[former.id]?.meters == 10_000)
        #expect(locker.usage(sessions)[current.id]?.meters == 20_000)
        #expect(locker.item(current.id)?.defaultSports == ["Course à pied"])
    }

    @Test("Décocher un sport garde le passé ; déplacer la date de début le recalcule")
    func edits() {
        var locker = GearLocker()
        var gear = Gear(kind: .shoes, model: "A", startDate: day(3, 1))
        save(gear, ["Course à pied"], in: &locker, now: day(3, 1))
        let sessions = [activity(day(2, 1)), activity(day(4, 1)), activity(day(6, 1))]
        save(gear, [], in: &locker, now: day(5, 1))
        #expect(locker.usage(sessions)[gear.id]?.meters == 10_000)
        gear.startDate = day(1, 1)
        save(gear, [], in: &locker, now: day(5, 2))
        #expect(locker.usage(sessions)[gear.id]?.meters == 20_000)
    }

    @Test("Le choix fait sur une séance l’emporte, chaussures et vélo séparément")
    func choices() {
        var locker = GearLocker()
        let shoes = Gear(kind: .shoes, model: "Route", startDate: day(1, 1)), trail = Gear(kind: .shoes, model: "Trail", startDate: day(1, 1))
        let bike = Gear(kind: .bike, model: "Gravel", startDate: day(1, 1))
        save(shoes, ["Course à pied", "Cyclisme"], in: &locker, now: day(1, 1))
        save(trail, [], in: &locker, now: day(1, 1))
        save(bike, ["Cyclisme"], in: &locker, now: day(1, 1))
        let run = activity(day(2, 1)), other = activity(day(2, 2)), ride = activity(day(2, 3), "Cyclisme", km: 40)
        #expect(locker.gear(.bike, for: ride)?.id == bike.id)
        #expect(locker.gear(.shoes, for: ride)?.id == shoes.id)
        #expect(locker.gear(.bike, for: run) == nil)
        locker.assign(trail.id, kind: .shoes, to: [run.id, other.id])
        #expect(locker.usage([run, other, ride])[trail.id]?.meters == 20_000)
        locker.assign(nil, kind: .shoes, to: [ride.id])
        #expect(locker.gear(.shoes, for: ride) == nil)
        #expect(locker.gear(.bike, for: ride)?.id == bike.id)
        locker.use_default(.shoes, for: run.id)
        #expect(locker.gear(.shoes, for: run)?.id == shoes.id)
        locker.remove(trail.id)
        #expect(locker.gear(.shoes, for: other)?.id == shoes.id)
    }

    @Test("Archiver garde le kilométrage et arrête l’affectation ; réactiver reprend à ce jour")
    func archive() {
        var locker = GearLocker()
        let gear = Gear(kind: .bike, model: "Route", startDate: day(1, 1), limitMeters: 5_000)
        save(gear, ["Cyclisme"], in: &locker, now: day(1, 1))
        let rides = [activity(day(2, 1), "Cyclisme"), activity(day(4, 1), "Cyclisme"), activity(day(6, 1), "Cyclisme")]
        locker.archive(gear.id, now: day(3, 1))
        #expect(locker.usage(rides)[gear.id]?.meters == 10_000)
        #expect(locker.due(locker.usage(rides)).isEmpty)
        locker.restore(gear.id, now: day(5, 1))
        #expect(locker.item(gear.id)?.isArchived == false)
        #expect(locker.usage(rides)[gear.id]?.meters == 20_000)
    }

    @Test("Limite signalée une seule fois, puis de nouveau si elle change")
    func limit() {
        var locker = GearLocker()
        var gear = Gear(kind: .shoes, model: "A", startDate: day(1, 1), initialMeters: 5_000, limitMeters: 15_000)
        save(gear, ["Course à pied"], in: &locker, now: day(1, 1))
        #expect(locker.due(locker.usage([])).isEmpty)
        let usage = locker.usage([activity(day(2, 1))])
        #expect(locker.due(usage).map(\.id) == [gear.id])
        locker.mark_alerted(gear.id, limit: 15_000)
        #expect(locker.due(usage).isEmpty)
        gear.notes = "Semelle usée"
        save(gear, ["Course à pied"], in: &locker, now: day(2, 2))
        #expect(locker.due(usage).isEmpty)
        gear.limitMeters = 14_000
        save(gear, ["Course à pied"], in: &locker, now: day(2, 3))
        #expect(locker.due(usage).count == 1)
    }

    @Test("Une séance présente dans Santé et sur la montre ne compte qu’une fois, les copies jamais")
    func duplicates() {
        var locker = GearLocker()
        let gear = Gear(kind: .shoes, model: "A", startDate: day(1, 1)), id = UUID()
        save(gear, ["Course à pied"], in: &locker, now: day(1, 1))
        var local = activity(day(2, 1)), copy = activity(day(2, 1))
        local.healthKitUUID = id.uuidString
        copy.dataSource = "iworkout-edit"
        #expect(locker.usage([local, activity(day(2, 1), id: id), copy])[gear.id]?.meters == 10_000)
    }

    @Test("Une pièce suit son vélo depuis sa pose, puis repart de zéro une fois remplacée")
    func parts() {
        var locker = GearLocker()
        let bike = Gear(kind: .bike, model: "Route", startDate: day(1, 1), initialMeters: 900_000)
        var chain = Gear(kind: .accessory, startDate: day(3, 1), limitMeters: 60_000)
        chain.label = "Chaîne"
        chain.parent = bike.id
        save(bike, ["Cyclisme"], in: &locker, now: day(1, 1))
        save(chain, [], in: &locker, now: day(3, 1))
        let rides = [activity(day(2, 1), "Cyclisme", km: 40), activity(day(3, 5), "Cyclisme", km: 40), activity(day(4, 1), "Cyclisme", km: 40), activity(day(4, 2))]
        let usage = locker.usage(rides)
        #expect(chain.name == "Chaîne")
        #expect(usage[bike.id]?.meters == 1_020_000)
        #expect(usage[chain.id]?.meters == 80_000)
        #expect(locker.includes(locker.item(chain.id)!, in: rides[1]))
        #expect(locker.due(usage).map(\.id) == [chain.id])
        locker.mark_alerted(chain.id, limit: 60_000)
        locker.replace(chain.id, usage: usage[chain.id]!, now: day(4, 1) + 43_200)
        let later = rides + [activity(day(5, 1), "Cyclisme", km: 70)]
        #expect(locker.usage(rides)[chain.id]?.meters == 0)
        #expect(locker.item(chain.id)?.replacements.first?.meters == 80_000)
        #expect(locker.due(locker.usage(later)).map(\.id) == [chain.id])
        // Modifier ensuite la pièce ne recompte pas la sortie du matin.
        save(locker.item(chain.id)!, [], in: &locker, now: day(4, 3))
        #expect(locker.usage(rides)[chain.id]?.meters == 0)
        #expect(locker.item(chain.id)?.replacements.count == 1)
        locker.remove(bike.id)
        #expect(locker.items.isEmpty)
    }

    @Test("Les accessoires se cumulent, par sport ou séance par séance")
    func accessories() {
        var locker = GearLocker()
        var strap = Gear(kind: .accessory, startDate: day(1, 1)), poles = Gear(kind: .accessory, startDate: day(1, 1))
        strap.label = "Ceinture"
        strap.limit = .init(unit: .hours, value: 2)
        poles.label = "Bâtons"
        poles.limit = .init(unit: .sessions, value: 2)
        save(strap, ["Course à pied", "Cyclisme"], in: &locker, now: day(1, 1))
        save(poles, ["Course à pied"], in: &locker, now: day(1, 1))
        let run = activity(day(2, 1)), ride = activity(day(2, 2), "Cyclisme"), walk = activity(day(2, 3), "Marche")
        #expect(locker.usage([run, ride, walk])[strap.id]?.seconds == 7_200)
        #expect(locker.due(locker.usage([run, ride, walk])).map(\.id) == [strap.id])
        locker.set_accessory(poles.id, used: true, in: [walk.id])
        #expect(locker.due(locker.usage([run, ride, walk])).count == 2)
        locker.set_accessory(strap.id, used: false, in: [run.id])
        #expect(locker.usage([run, ride, walk])[strap.id]?.count == 1)
        #expect(locker.usage([run])[poles.id]?.count == 1)
    }

    @Test("Limite en mois : programmée une fois, reprogrammée si la date change, annulée à l’archivage")
    func months() {
        var locker = GearLocker()
        var strap = Gear(kind: .accessory, startDate: day(1, 31))
        strap.label = "Pile"
        strap.limit = .init(unit: .months, value: 1)
        save(strap, [], in: &locker, now: day(1, 31))
        let planned = locker.upcoming(now: day(2, 1))
        #expect(planned.first.map { Calendar.current.component(.day, from: $0.date) } == 28)
        #expect(locker.due([:], now: day(2, 1)).isEmpty)
        #expect(locker.due([:], now: day(3, 2)).count == 1)
        locker.mark_alerted(strap.id, limit: 1)
        #expect(locker.upcoming(now: day(2, 1)).isEmpty)
        #expect(locker.due([:], now: day(3, 2)).isEmpty)
        #expect(locker.datedReminders == [strap.id])
        strap.startDate = day(2, 10)
        save(strap, [], in: &locker, now: day(2, 10))
        #expect(locker.upcoming(now: day(2, 11)).count == 1)
        locker.mark_alerted(strap.id, limit: 1)
        locker.archive(strap.id, now: day(2, 12))
        #expect(locker.datedReminders.isEmpty)
        locker.restore(strap.id, now: day(2, 13))
        #expect(locker.upcoming(now: day(2, 13)).count == 1)
    }

    @Test("Un fichier enregistré avant les accessoires se relit")
    func formerFile() throws {
        let id = UUID().uuidString
        let file: [String: Any] = ["choices": [Any](), "items": [["id": id, "kind": "shoes", "brand": "Nike", "model": "Pegasus", "notes": "",
                                                                  "initialMeters": 1_000.0, "limitMeters": 700_000.0, "rules": [Any]()] as [String: Any]]]
        let data = try PropertyListSerialization.data(fromPropertyList: file, format: .binary, options: 0)
        let locker = try PropertyListDecoder().decode(GearLocker.self, from: data)
        #expect(locker.items.first?.name == "Nike Pegasus")
        #expect(locker.items.first?.limit == .init(unit: .distance, value: 700_000))
        #expect(locker.items.first?.replacements.isEmpty == true)
    }

    @Test("Reprise des chaussures du journal, puis enregistrement séparé")
    func migration() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let run = activity(day(2, 1)), old = SessionJournal.Equipment(name: "Paire 1", initialMeters: 3_000, reminderMeters: 700_000)
        let journal = SessionJournalStore(directory: folder)
        try await journal.update {
            $0.equipment = [old]
            $0.entries[run.id] = .init(session: run)
            $0.entries[run.id]?.equipment = old.id
        }
        let store = GearStore(directory: folder)
        let loaded = try await store.load()
        #expect(loaded.items.first?.name == "Paire 1")
        #expect(loaded.items.first?.limitMeters == 700_000)
        #expect(loaded.usage([run])[old.id]?.meters == 13_000)
        let bike = Gear(kind: .bike, model: "Gravel")
        async let first = store.update { $0.save(bike, sports: ["Cyclisme"]) }
        async let second = store.update { $0.archive(old.id) }
        _ = try await (first, second)
        let saved = try await GearStore(directory: folder).load()
        #expect(saved.items.count == 2)
        #expect(saved.item(old.id)?.isArchived == true)
        #expect(saved.usage([run])[old.id]?.meters == 13_000)
    }

    @Test func wearAgainstTheLimit() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        var gear = Gear(kind: .shoes, model: "Test", startDate: now.addingTimeInterval(-100 * 86_400), initialMeters: 100_000)
        var usage = GearLocker.Usage(meters: 500_000)
        usage.count = 40
        #expect(gear.wear(usage, now: now) == nil)

        gear.limitMeters = 800_000
        let wear = try #require(gear.wear(usage, now: now))
        #expect(wear.share == 0.625)
        #expect(wear.left == 300_000)
        // 400 km en 40 séances : le kilométrage de départ n'entre pas dans la moyenne.
        #expect(wear.perSession == 10_000)
        #expect(wear.sessionsLeft == 30)
        let expected = try #require(wear.expected)
        #expect(abs(expected.timeIntervalSince(now) - 75 * 86_400) < 1)

        usage.meters = 900_000
        let worn = try #require(gear.wear(usage, now: now))
        #expect(worn.share > 1)
        #expect(worn.left == 0)
        #expect(worn.expected == nil)
    }

    @Test func wearWithoutEnoughHistoryGivesNoDate() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let gear = Gear(kind: .shoes, model: "Neuve", startDate: now.addingTimeInterval(-3 * 86_400), limitMeters: 700_000)
        let fresh = try #require(gear.wear(GearLocker.Usage(), now: now))
        #expect(fresh.share == 0)
        #expect(fresh.perSession == nil)
        #expect(fresh.sessionsLeft == nil)
        var usage = GearLocker.Usage(meters: 30_000)
        usage.count = 3
        #expect(gear.wear(usage, now: now)?.expected == nil)
    }
}
