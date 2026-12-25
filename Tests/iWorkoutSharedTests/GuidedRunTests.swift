import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Séance guidée")
struct GuidedRunTests {
    private func run(_ blocks: [TrainingBlock]) throws -> GuidedRun {
        try #require(GuidedRun(TrainingProgram(name: "Test", blocks: blocks), zones: .defaults))
    }

    @Test("Une frontière tombe à l'instant exact, même entre deux mesures")
    func boundaries() throws {
        let effort = TrainingBlock(.work, .meters, 400)
        var guide = try run([.init(.group, children: [effort], iterations: 3, recoverySeconds: 60)])
        // 4 m/s, une mesure toutes les 7 s : aucun multiple de 100 s ne tombe sur une mesure.
        for i in 1...80 { _ = guide.update(.init(seconds: Double(i) * 7, meters: Double(i) * 28)) }
        #expect(guide.isFinished)
        #expect(guide.laps.map { $0.end.rounded() } == [100, 160, 260, 320, 420])
        #expect(guide.laps.filter { guide.steps[$0.step].role == .work }.allSatisfy { abs($0.endMeters - $0.startMeters - 400) < 1e-6 })
        #expect(guide.steps.compactMap(\.place) == ["1/3", "2/3", "3/3"])
    }

    @Test("Une étape libre attend la validation, une étape abrégée est signalée")
    func manual() throws {
        var guide = try run([.init(.free, .open), .init(.work, .time, 100), .init(.cooldown, .time, 60)])
        #expect(guide.update(.init(seconds: 500, meters: 1_500)).isEmpty)
        #expect(guide.skip(.init(seconds: 505, meters: 1_515)) == [.step(1)])
        #expect(guide.skip(.init(seconds: 540, meters: 1_650)) == [.step(2)])
        #expect(guide.laps.map(\.isCut) == [false, true])
        guide.stop(.init(seconds: 560, meters: 1_700))
        #expect(guide.isFinished && guide.laps.last?.isCut == true)
    }

    @Test("Hors cible : une alerte après un délai, puis le retour dans la plage")
    func alerts() throws {
        var guide = try run([.init(.work, .time, 300, target: .pace, lower: 230, upper: 240)])
        var events: [(Int, GuidedRun.Event)] = []
        for second in 1...120 {
            let pace = second < 60 ? 210.0 : 235.0
            for event in guide.update(.init(seconds: Double(second), meters: Double(second) * 4, pace: pace)) { events.append((second, event)) }
        }
        #expect(events.map(\.1) == [.gap(.over), .gap(.over), .back])
        #expect(events.first?.0 == 23)
        #expect(events.last?.0 == 60)
    }

    @Test("Cible progressive : la plage glisse et la distance suit la vitesse moyenne")
    func progressive() throws {
        let step = TrainingBlock(.work, .time, 600, target: .pace, lower: 295, upper: 305, endLower: 245, endUpper: 255)
        #expect(step.range(.defaults, at: 0) == 295...305)
        #expect(step.range(.defaults, at: 1)?.contains(250) == true)
        #expect(step.envelope(.defaults) == 245...305)
        let meters = try #require(step.estimate(easyPace: 360).meters)
        #expect(abs(meters - 600 * (1_000 / 300.0 + 1_000 / 250.0) / 2) < 1e-6)
    }

    @Test("Déplacer un bloc dans une série, puis juste après elle")
    func outline() throws {
        let warm = TrainingBlock(.warmup), effort = TrainingBlock(.work), cool = TrainingBlock(.cooldown)
        let set = TrainingBlock(.group, children: [effort], iterations: 3)
        let blocks = [warm, set, cool]
        // Lignes : échauffement, série, effort, fin de série, retour au calme.
        let inside = TrainingOutline.moving(blocks, from: 4, to: 2)
        #expect(inside.map(\.id) == [warm.id, set.id])
        #expect(inside.last?.children.map(\.id) == [cool.id, effort.id])
        let beside = TrainingOutline.moving(blocks, from: 0, to: 4)
        #expect(beside.map(\.id) == [set.id, warm.id, cool.id])
        #expect(TrainingOutline.moving(blocks, from: 1, to: 3) == blocks)
        #expect(TrainingOutline.moving(blocks, from: 1, to: 0).map(\.id) == [set.id, warm.id, cool.id])
    }

    @Test("Activer la cible progressive garde une plage valide, même près des limites")
    func progressiveSwitch() {
        for (target, low, high) in [(TrainingBlock.Target.pace, 295.0, 305.0), (.pace, 65, 75), (.speed, 11, 12), (.speed, 58, 59.8),
                                    (.heart, 130, 145), (.heart, 240, 249), (.watts, 200, 230), (.cadence, 165, 175)] {
            var step = TrainingBlock(.work, .time, 600, target: target, lower: low, upper: high)
            step.setProgressive(true)
            #expect(step.isProgressive)
            #expect(step.envelope(.defaults) != nil, "\(target.rawValue) \(low) à \(high)")
            #expect(abs(((step.endUpper ?? 0) - (step.endLower ?? 0)) - (high - low)) < 1e-9)
            step.setProgressive(false)
            #expect(!step.isProgressive && step.endLower == nil && step.endUpper == nil)
        }
        var zone = TrainingBlock(.work, .time, 600, target: .heartZone, zone: 3)
        zone.setProgressive(true)
        #expect(!zone.isProgressive)
        // Sans fin mesurable, la plage reste celle du départ.
        let open = TrainingBlock(.work, .open, target: .pace, lower: 295, upper: 305, endLower: 245, endUpper: 255)
        #expect(!open.isProgressive)
        #expect(open.range(.defaults, at: 1) == 295...305)
    }

    @Test("Monter et descendre d'un cran traverse les séries sans perdre d'étape")
    func stepping() {
        let warm = TrainingBlock(.warmup), effort = TrainingBlock(.work), cool = TrainingBlock(.cooldown)
        let set = TrainingBlock(.group, children: [effort], iterations: 3)
        let start = [warm, set, cool]
        var blocks = start
        let inside = TrainingOutline.stepping(blocks, warm.id, down: true)
        #expect(inside.map(\.id) == [set.id, cool.id])
        #expect(inside.first?.children.map(\.id) == [warm.id, effort.id])
        for _ in 0..<8 {
            blocks = TrainingOutline.stepping(blocks, warm.id, down: true)
            #expect(TrainingOutline.rows(blocks).count == 5)
        }
        #expect(blocks.map(\.id) == [set.id, cool.id, warm.id])
        for _ in 0..<8 { blocks = TrainingOutline.stepping(blocks, warm.id, down: false) }
        #expect(blocks == start)
        // Une série se déplace avec son contenu.
        #expect(TrainingOutline.stepping(start, set.id, down: true).map(\.id) == [warm.id, cool.id, set.id])
        #expect(TrainingOutline.stepping(start, set.id, down: false).map(\.id) == [set.id, warm.id, cool.id])
    }

    @Test("Dupliquer place la copie juste après, au même niveau")
    func duplicating() {
        let effort = TrainingBlock(.work)
        let set = TrainingBlock(.group, children: [effort], iterations: 3)
        let twin = TrainingOutline.duplicating(effort.id, in: [set])
        #expect(twin.count == 1 && twin[0].children.count == 2)
        let sets = TrainingOutline.duplicating(set.id, in: [set])
        #expect(sets.count == 2 && sets[1].children.count == 1)
        #expect(sets[0].id != sets[1].id && sets[0].children[0].id != sets[1].children[0].id)
    }

    @Test("Le bilan reprend les étapes courues, pas celles déduites du plan")
    func review() throws {
        let plan = TrainingProgram(name: "Test", blocks: [.init(.warmup, .open), .init(.work, .time, 30)])
        var guide = try #require(GuidedRun(plan, zones: .defaults))
        _ = guide.update(.init(seconds: 20, meters: 50))
        _ = guide.skip(.init(seconds: 20, meters: 50))
        _ = guide.update(.init(seconds: 50, meters: 150))
        var session = RunningSession(id: UUID(), startDate: Date(timeIntervalSince1970: 0), endDate: Date(timeIntervalSince1970: 60), sourceDevice: "watch")
        let guessed = try TrainingReview.compute(plan, session: session, zones: .defaults)
        #expect(guessed.rows.isEmpty)
        session.guided = guide
        let real = try TrainingReview.compute(plan, session: session, zones: .defaults)
        #expect(real.rows.map { $0.seconds.rounded() } == [20, 30])
        #expect(real.interruptedReason == nil)
    }

    @Test("La séance conserve les étapes courues")
    func persistence() throws {
        var session = RunningSession(id: UUID(), startDate: Date(timeIntervalSince1970: 0), endDate: Date(timeIntervalSince1970: 60), sourceDevice: "watch")
        var guide = try run([.init(.work, .time, 30)])
        _ = guide.update(.init(seconds: 40, meters: 100))
        session.guided = guide
        let copy = try JSONDecoder().decode(RunningSession.self, from: JSONEncoder().encode(session))
        #expect(copy.guided == guide)
    }
}
