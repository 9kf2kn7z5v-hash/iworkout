import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct StrengthPlanTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let bench = StrengthExercise(muscle: .chest, name: "Développé couché", count: 2, reps: 10, kilos: 50, rest: 90)
    private let row = StrengthExercise(muscle: .back, sets: [.init(reps: 12, kilos: 40), .init(reps: 8, kilos: 47.5)], rest: 45)
    private let fly = StrengthExercise(muscle: .chest, name: "Écarté", count: 1, reps: 15)
    private let none: (Muscle) -> StrengthTarget = { _ in StrengthTarget() }

    private func perform(_ log: inout StrengthLog, _ count: Int = 1) {
        for _ in 0..<count {
            let date = start.addingTimeInterval(Double(log.sets.count) * 100), target = log.proposal(memory: none)
            log.begin(at: date)
            log.finish(at: date.addingTimeInterval(30), reps: target.reps, kilos: target.kilos)
        }
    }

    @Test func theProgramLeadsFromSetToSet() throws {
        var log = StrengthLog(program: .init(name: "Essai", exercises: [bench, row, fly]))
        #expect(log.muscles == [.chest, .back] && log.current == .chest && log.programRest == nil)
        #expect(log.proposal(memory: none) == .init(reps: 10, kilos: 50))
        perform(&log)
        #expect(log.currentStep?.number == 2 && log.programRest == 90)
        perform(&log)
        #expect(log.current == .back && log.programRest == 90 && log.proposal(memory: none) == .init(reps: 12, kilos: 40))
        perform(&log)
        #expect(log.proposal(memory: none) == .init(reps: 8, kilos: 47.5) && log.programRest == 45)
        perform(&log)
        // Le même muscle revient avec un autre exercice.
        #expect(log.currentStep?.exercise.title == "Écarté" && log.currentStep?.number == 1 && !log.isProgramDone)
        perform(&log)
        #expect(log.isProgramDone && log.currentStep == nil)
        #expect(log.sets.map(\.reps) == [10, 10, 12, 8, 15])
        #expect(try JSONDecoder().decode(StrengthLog.self, from: JSONEncoder().encode(log)) == log)
        #expect(log.closed(at: start.addingTimeInterval(900)).program?.name == "Essai")
    }

    @Test func aCorrectedWeightLastsForTheExercise() {
        var log = StrengthLog(program: .init(name: "Essai", exercises: [bench, row]))
        log.plan(.init(reps: 9, kilos: 45))
        perform(&log)
        #expect(log.proposal(memory: none) == .init(reps: 9, kilos: 45))
        perform(&log)
        #expect(log.proposal(memory: none) == .init(reps: 12, kilos: 40))
    }

    @Test func aSkippedExerciseComesBackLast() {
        var log = StrengthLog(program: .init(name: "Essai", exercises: [bench, row, .init(muscle: .abs, count: 1)]))
        log.choose(.back)
        perform(&log, 2)
        #expect(log.current == .abs)
        perform(&log)
        #expect(log.current == .chest && !log.isProgramDone)
    }

    @Test func missingWeightsComeFromMemory() {
        let log = StrengthLog(program: .init(name: "Essai", exercises: [fly]))
        #expect(log.proposal { _ in .init(reps: 6, kilos: 12) } == .init(reps: 15, kilos: 12))
        #expect(StrengthLog(muscles: [.chest]).proposal { _ in .init(reps: 6, kilos: 12) } == .init(reps: 6, kilos: 12))
    }

    @Test func restCanChangeDuringTheSession() {
        var log = StrengthLog(program: .init(name: "Essai", exercises: [bench, row]))
        log.setProgramRest(60)
        #expect(log.program?.exercises.map(\.rest) == [90, 45])
        perform(&log)
        log.setProgramRest(60)
        #expect(log.programRest == 60 && log.program?.exercises.map(\.rest) == [60, 45])
    }

    @Test func programsKeepExercisesAndDeriveSteps() throws {
        let program = TrainingProgram(name: "Essai", exercises: [bench, row])
        #expect(try JSONDecoder().decode(TrainingProgram.self, from: JSONEncoder().encode(program)) == program)
        #expect(program.activity == .strength && program.setCount == 4 && program.plannedKilos == 1_860)
        #expect(try program.expanded().map(\.role) == [.work, .rest, .work, .rest, .work, .rest, .work])
        #expect(program.blocks.first?.name == "Développé couché 1/2 · 10 rép. × 50 kg")
        #expect(program.strengthSeconds == 160 + 90 + 90 + 45)
        #expect(throws: TrainingProblem.self) { try TrainingProgram(name: "Vide", exercises: []).expanded() }
        #expect(TrainingProgram.templates.allSatisfy { $0.exercises == nil })
        for template in TrainingProgram.strengthTemplates { _ = try template.expanded() }
    }

    @Test func summariesReadNaturally() {
        #expect(bench.summary == "(10 × 50 kg) × 2")
        #expect(row.summary == "12 × 40 kg, 8 × 47,5 kg")
        #expect(fly.summary == "15 rép.")
        var edited = bench
        edited.setCount(4)
        #expect(edited.sets.count == 4 && edited.isUniform)
        edited.set(.init(reps: 6, kilos: 60), at: 3)
        #expect(!edited.isUniform)
        edited.setCount(0)
        #expect(edited.sets.count == 1)
    }

    @Test func reviewSeparatesPlannedAndExtraSets() {
        var log = StrengthLog(program: .init(name: "Essai", exercises: [bench, row]))
        perform(&log, 3)
        log.add(.init(muscle: .abs, reps: 20))
        let result = StrengthPlan.compare([bench, row], with: log)
        #expect(result.rows.map(\.sets.count) == [2, 1])
        #expect(result.extra.map(\.muscle) == [.abs])
    }

    /// L'exemple fourni couvre tous les réglages, et l'éditeur le rouvre sans rien changer.
    @Test func exampleShowsEverything() throws {
        let example = TrainingProgram.strengthExample, exercises = try #require(example.exercises)
        _ = try example.expanded()
        #expect(exercises[0].lines == ["(12 × 40 kg) × 2", "(8 × 60 kg) × 3", "(5 × 70 kg) × 2"] && exercises[0].allRests == [90, 90, 150, 150, 150, 180, 180])
        #expect(exercises[0].muscle == exercises[1].muscle && exercises.allSatisfy { !$0.name.isEmpty })
        #expect(exercises.contains { $0.lines == ["8 rép. × 3"] } && exercises.contains { $0.lines == ["2 séries"] })
        #expect(exercises.allSatisfy { exercise in exercise.allRests.allSatisfy(StrengthExercise.restChoices.contains) && StrengthDraft(exercise).exercise == exercise })
        #expect(!TrainingProgram.strengthTemplates.contains { $0.name == example.name })
    }

    /// Une ligne vaut plusieurs séries identiques ; l'exercice enregistré les garde une par une.
    @Test func aLineIsSeveralSets() {
        var draft = StrengthDraft(.init(muscle: .chest, reps: 50, kilos: 20, rest: 60))
        #expect(draft.lines.count == 1 && draft.lines[0].times == 3)
        draft.insertLine(after: 0)
        draft.setReps(20, at: 1); draft.setKilos(40, at: 1); draft.setTimes(2, at: 1); draft.setRest(120, at: 1)
        #expect(draft.exercise.lines == ["(50 × 20 kg) × 3", "(20 × 40 kg) × 2"] && draft.exercise.allRests == [60, 60, 60, 120, 120])
        // Relu, il retrouve ses lignes, et rien ne change tant qu'on n'y touche pas.
        let saved = StrengthDraft(draft.exercise)
        #expect(saved.lines.map(\.times) == [3, 2] && saved.exercise == draft.exercise)
        for exercise in [bench, row, fly] { #expect(StrengthDraft(exercise).exercise == exercise) }
    }

    @Test func linesStayWithinBounds() {
        var draft = StrengthDraft(.init(muscle: .abs, count: 1, reps: 1, rest: 0))
        draft.stepReps(-1, at: 0); draft.stepKilos(-1, at: 0); draft.stepReps(1, at: 7); draft.stepTimes(-1, at: 0); draft.setTimes(nil, at: 0); draft.removeLine(0)
        #expect(draft.exercise.sets == [.init()])
        draft.stepKilos(1, at: 0); draft.setReps(5_000, at: 0)
        #expect(draft.exercise.sets == [.init(reps: 999, kilos: 2.5)])
        draft.setTimes(12, at: 0); draft.insertLine(after: 0)
        #expect(draft.lines.map(\.times) == [12, 8] && draft.isFull)
        draft.stepTimes(1, at: 1); draft.insertLine(after: 0)
        #expect(draft.setCount == 20 && draft.lines.count == 2)
    }

    /// Une ligne s'ajoute, se déplace ou se retire à une place précise ; son repos la suit.
    @Test func linesMoveWithTheirRest() {
        var draft = StrengthDraft(.init(muscle: .chest, sets: [.init(reps: 12, kilos: 40), .init(reps: 10, kilos: 50), .init(reps: 8, kilos: 60)], rest: 60))
        let id = draft.id
        draft.setRest(120, at: 1); draft.setRest(180, at: 2)
        draft.insertLine(after: 0)
        #expect(draft.lines.map(\.reps) == [12, 12, 10, 8] && draft.lines.map(\.rest) == [60, 60, 120, 180])
        draft.moveLine(3, to: 0)
        #expect(draft.exercise.sets.map(\.kilos) == [60, 40, 40, 50] && draft.exercise.allRests == [180, 60, 60, 120])
        draft.moveLine(0, to: 2); draft.moveLine(9, to: 0); draft.removeLine(3); draft.removeLine(9)
        #expect(draft.lines.map(\.reps) == [12, 12, 8] && draft.id == id)
    }

    @Test func eachSetHasItsOwnRest() throws {
        var exercise = StrengthExercise(muscle: .chest, count: 4, reps: 10, rest: 60)
        exercise.setRest(90, after: 1); exercise.setRest(180, after: 2); exercise.setRest(180, after: 3); exercise.setRest(45, after: 9)
        #expect(exercise.allRests == [60, 90, 180, 180])
        #expect(try JSONDecoder().decode(StrengthExercise.self, from: JSONEncoder().encode(exercise)) == exercise)
        #expect(exercise.duplicate().allRests == [60, 90, 180, 180] && StrengthDraft(exercise).lines.map(\.times) == [1, 1, 2])
        let program = TrainingProgram(name: "Essai", exercises: [exercise, row])
        #expect(program.blocks.filter { $0.role == .rest }.map(\.value) == [60, 90, 180, 180, 45])
        // Sur la montre, chaque repos a sa durée ; un changement ne touche que les suivants identiques.
        var log = StrengthLog(program: .init(name: "Essai", exercises: [exercise, row]))
        perform(&log); #expect(log.programRest == 60)
        perform(&log); #expect(log.programRest == 90)
        perform(&log); #expect(log.programRest == 180)
        log.setProgramRest(240)
        #expect(log.program?.exercises.first?.allRests == [60, 90, 240, 240])
        exercise.setRest(0)
        #expect(exercise.allRests == [0, 0, 0, 0] && exercise == StrengthDraft(exercise).exercise)
    }

    /// Les séries identiques qui se suivent font une seule ligne, dans l'ordre de la séance.
    @Test func equalSetsShareALine() {
        func sets(_ count: Int, _ reps: Int?, _ kilos: Double?) -> [StrengthTarget] { Array(repeating: .init(reps: reps, kilos: kilos), count: count) }
        let bench = StrengthExercise(muscle: .chest, name: "Développé couché", sets: sets(3, 50, 20) + sets(3, 20, 40) + sets(3, 10, 60) + sets(1, 5, 72.5) + sets(1, 50, 20))
        #expect(bench.lines == ["(50 × 20 kg) × 3", "(20 × 40 kg) × 3", "(10 × 60 kg) × 3", "5 × 72,5 kg", "50 × 20 kg"])
        #expect(StrengthTarget.lines(sets(3, 50, nil) + sets(2, nil, 20) + sets(2, nil, nil)) == ["50 rép. × 3", "20 kg × 2", "2 séries"])
    }

    /// Une séance préparée avant ce réglage garde un seul repos.
    @Test func olderProgramsKeepOneRest() throws {
        let old = Data(#"{"id":"6F1C1E0A-6E0C-4C53-9F0A-0C2C5D1A7B11","muscle":"chest","name":"","sets":[{"reps":10},{"reps":10}],"rest":90}"#.utf8)
        #expect(try JSONDecoder().decode(StrengthExercise.self, from: old).allRests == [90, 90])
    }

    @Test func groupsKeepTheOrderOfTheSession() {
        let list = [bench, fly, row, bench.duplicate()], groups = StrengthGroup.groups(list)
        #expect(groups.map(\.muscle) == [.chest, .back, .chest] && groups.map(\.setCount) == [3, 2, 2])
        #expect(groups.flatMap(\.drafts).map(\.exercise) == list)
        #expect(StrengthGroup.name([.chest]) == "Pectoraux" && StrengthGroup.name([.chest, .back, .chest, .shoulders]) == "Pectoraux, dos et épaules")
        #expect(StrengthGroup.name([.chest, .back, .shoulders, .abs]) == "Pectoraux, dos et 2 autres muscles" && StrengthGroup.name([]).isEmpty)
    }
}
