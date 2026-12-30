import Foundation

/// Un exercice prévu : un muscle et ses séries, avec le repos qui suit chacune.
public struct StrengthExercise: Identifiable, Codable, Hashable, Sendable {
    /// Durées de repos proposées, en secondes ; 0 : pas de rappel.
    public static let restChoices = [0, 45, 60, 90, 120, 150, 180, 240]
    static let setSeconds = 40.0

    public private(set) var id = UUID()
    public var muscle: Muscle
    /// Nom facultatif, « Développé couché » par exemple.
    public var name: String
    /// Répétitions et poids de chaque série. Une valeur absente reprend la dernière notée sur la montre.
    public private(set) var sets: [StrengthTarget]
    /// Repos après la première série, et après toutes les autres si `rests` est absent.
    public private(set) var rest: Int
    /// Repos après chaque série, seulement s'ils diffèrent. Absent des séances créées avant ce réglage.
    private var rests: [Int]?

    public init(muscle: Muscle, name: String = "", sets: [StrengthTarget], rest: Int = 120) {
        self.muscle = muscle; self.name = name; self.rest = rest
        self.sets = sets.isEmpty ? [StrengthTarget()] : sets
    }

    public init(muscle: Muscle, name: String = "", count: Int = 3, reps: Int? = 10, kilos: Double? = nil, rest: Int = 120) {
        self.init(muscle: muscle, name: name, sets: Array(repeating: StrengthTarget(reps: reps, kilos: kilos), count: max(1, count)), rest: rest)
    }

    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? muscle.title : trimmed
    }
    public var isUniform: Bool { Set(sets).count == 1 }

    public func rest(after index: Int) -> Int {
        guard let rests, rests.indices.contains(index) else { return rest }
        return rests[index]
    }
    public var allRests: [Int] { sets.indices.map(rest(after:)) }

    /// Règle le repos après une série, ou après toutes si `index` est nil.
    public mutating func setRest(_ seconds: Int, after index: Int? = nil) {
        guard let index else { rest = seconds; rests = nil; return }
        guard sets.indices.contains(index) else { return }
        var all = allRests
        all[index] = seconds
        keep(all)
    }

    private mutating func keep(_ all: [Int]) {
        rest = all.first ?? rest
        rests = Set(all).count > 1 ? all : nil
    }

    /// Une série ajoutée reprend la dernière, repos compris.
    public mutating func setCount(_ count: Int) {
        let count = min(20, max(1, count))
        var all = Array(allRests.prefix(count))
        while all.count < count { all.append(all.last ?? rest) }
        defer { keep(all) }
        if count < sets.count { sets.removeLast(sets.count - count) }
        while count > sets.count { sets.append(sets[sets.count - 1]) }
    }

    /// Remplace toutes les séries et leurs repos.
    mutating func replace(_ sets: [StrengthTarget], rests: [Int]) {
        guard !sets.isEmpty, sets.count == rests.count else { return }
        self.sets = sets
        keep(rests)
    }

    /// Règle une série, ou toutes si `index` est nil.
    public mutating func set(_ target: StrengthTarget, at index: Int? = nil) {
        guard let index else { sets = Array(repeating: target, count: sets.count); return }
        if sets.indices.contains(index) { sets[index] = target }
    }

    public func duplicate() -> Self {
        var copy = StrengthExercise(muscle: muscle, name: name, sets: sets, rest: rest)
        copy.rests = rests
        return copy
    }

    /// Une ligne par groupe de séries identiques : « (50 × 20 kg) × 3 », puis « (20 × 40 kg) × 3 ».
    public var lines: [String] { StrengthTarget.lines(sets) }
    public var summary: String { lines.joined(separator: ", ") }

    static func number(_ kilos: Double) -> String { Formatters.number_string(kilos, decimals: kilos.rounded() == kilos ? 0 : 1) }
}

extension StrengthTarget {
    /// Séries identiques qui se suivent, réunies. L'ordre de la séance ne change pas.
    public static func lines(_ sets: [StrengthTarget]) -> [String] {
        var groups: [(target: StrengthTarget, count: Int)] = []
        for set in sets {
            if groups.last?.target == set { groups[groups.count - 1].count += 1 } else { groups.append((set, 1)) }
        }
        return groups.map { group in
            let times = group.count > 1 ? " × \(group.count)" : ""
            let kilos = group.target.kilos.map { StrengthExercise.number($0) + " kg" }
            switch (group.target.reps, kilos) {
            case (let reps?, let kilos?): return group.count > 1 ? "(\(reps) × \(kilos))" + times : "\(reps) × \(kilos)"
            case (let reps?, nil): return tr("\(reps) rép.") + times
            case (nil, let kilos?): return kilos + times
            case (nil, nil): return Plural.text(group.count, "série")
            }
        }
    }
}

/// Exercices suivis pendant une séance, avec l'occurrence du calendrier d'où ils viennent.
public struct StrengthPlan: Codable, Hashable, Sendable {
    public let name: String
    public let eventID: UUID?
    public internal(set) var exercises: [StrengthExercise]

    public init(name: String, exercises: [StrengthExercise], eventID: UUID? = nil) {
        self.name = name; self.exercises = exercises; self.eventID = eventID
    }

    /// Place d'une série dans le programme.
    public struct Step: Hashable, Sendable {
        public let index: Int
        public let exercise: StrengthExercise
        /// Rang de la série, à partir de 1.
        public let number: Int
        public var target: StrengthTarget { exercise.sets[number - 1] }
        public var isLast: Bool { number == exercise.sets.count }
    }

    /// Séries faites pour chaque exercice, puis celles qui n'étaient pas prévues. Un muscle présent dans deux exercices
    /// remplit d'abord le premier.
    public static func compare(_ exercises: [StrengthExercise], with log: StrengthLog) -> (rows: [(exercise: StrengthExercise, sets: [StrengthSet])], extra: [StrengthSet]) {
        var left = log.sets
        let rows = exercises.map { exercise in
            let taken = Array(left.filter { $0.muscle == exercise.muscle }.prefix(exercise.sets.count)), ids = Set(taken.map(\.id))
            left.removeAll { ids.contains($0.id) }
            return (exercise: exercise, sets: taken)
        }
        return (rows, left)
    }
}

extension StrengthLog {
    /// Prochaine série du muscle dans le programme ; nil hors programme ou une fois toutes ses séries faites.
    public func step(_ muscle: Muscle, after done: Int? = nil) -> StrengthPlan.Step? {
        var left = done ?? count(muscle)
        for (index, exercise) in (program?.exercises ?? []).enumerated() where exercise.muscle == muscle {
            if left < exercise.sets.count { return .init(index: index, exercise: exercise, number: left + 1) }
            left -= exercise.sets.count
        }
        return nil
    }

    public var currentStep: StrengthPlan.Step? { current.flatMap { step($0) } }
    /// Place de la dernière série finie.
    public var doneStep: StrengthPlan.Step? { sets.last.flatMap { step($0.muscle, after: count($0.muscle) - 1) } }
    /// Repos prévu après la dernière série ; nil hors programme.
    public var programRest: Int? { doneStep.map { $0.exercise.rest(after: $0.number - 1) } }
    public var isProgramDone: Bool { program != nil && nextExercise(after: -1) == nil }

    /// Premier exercice inachevé après celui-ci, puis avant lui : un exercice sauté revient à la fin.
    func nextExercise(after index: Int) -> StrengthExercise? {
        guard let program else { return nil }
        let rows = Array(StrengthPlan.compare(program.exercises, with: self).rows.enumerated()).filter { $0.element.sets.count < $0.element.exercise.sets.count }
        return (rows.first { $0.offset > index } ?? rows.first)?.element.exercise
    }

    /// Répétitions et poids proposés : le réglage de l'utilisateur, sinon le programme, sinon la dernière série du muscle.
    /// Un poids corrigé pendant un exercice régulier vaut aussi pour ses séries suivantes.
    public func proposal(memory: (Muscle) -> StrengthTarget) -> StrengthTarget {
        guard let muscle = current else { return StrengthTarget() }
        if let planned { return planned }
        let last = last(muscle).map { StrengthTarget(reps: $0.reps, kilos: $0.kilos) }
        let known = last ?? memory(muscle)
        guard let step = currentStep else { return known }
        let wanted = step.number > 1 && step.exercise.isUniform ? known : step.target
        return StrengthTarget(reps: wanted.reps ?? step.target.reps ?? known.reps, kilos: wanted.kilos ?? step.target.kilos ?? known.kilos)
    }
}

extension TrainingProgram {
    public init(name: String, exercises: [StrengthExercise]) {
        self.init(name: name, blocks: [], activity: .strength)
        setExercises(exercises)
    }

    /// Reprend les séries d'une séance : celles qui se suivent sur un même muscle forment un exercice.
    public init(name: String, reusing log: StrengthLog) {
        var exercises: [StrengthExercise] = []
        var open: (muscle: Muscle, sets: [StrengthTarget])?
        for set in log.sets {
            let target = StrengthTarget(reps: set.reps, kilos: set.kilos)
            if open?.muscle == set.muscle { open?.sets.append(target); continue }
            if let open { exercises.append(.init(muscle: open.muscle, sets: open.sets)) }
            open = (set.muscle, [target])
        }
        if let open { exercises.append(.init(muscle: open.muscle, sets: open.sets)) }
        self.init(name: name, exercises: exercises.isEmpty ? log.muscles.map { .init(muscle: $0) } : exercises)
    }

    public var setCount: Int { (exercises ?? []).reduce(0) { $0 + $1.sets.count } }
    /// Kilos prévus ; nil si aucune série n'a répétitions et poids.
    public var plannedKilos: Double? {
        let values = (exercises ?? []).flatMap(\.sets).compactMap { set in set.reps.flatMap { reps in set.kilos.map { Double(reps) * $0 } } }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Une étape par série, à valider soi-même, suivie de son repos : c'est ce que lisent l'app Exercice et le guide de l'iPhone.
    static func blocks(_ exercises: [StrengthExercise]) -> [TrainingBlock] {
        var blocks: [TrainingBlock] = []
        for exercise in exercises {
            for (index, set) in exercise.sets.enumerated() {
                let value = [set.reps.map { tr("\($0) rép.") }, set.kilos.map { StrengthExercise.number($0) + " kg" }].compactMap { $0 }.joined(separator: " × ")
                blocks.append(.init(.work, .open, name: exercise.title + " \(index + 1)/\(exercise.sets.count)" + (value.isEmpty ? "" : " · " + value)))
                let rest = exercise.rest(after: index)
                if rest > 0 { blocks.append(.init(.rest, .time, Double(rest))) }
            }
        }
        if blocks.last?.role == .rest { blocks.removeLast() }
        return blocks
    }

    /// Durée estimée : 40 secondes par série, et les repos.
    public var strengthSeconds: Double {
        blocks.reduce(0) { $0 + ($1.goal == .time ? $1.value : StrengthExercise.setSeconds) }
    }

    /// Séance qui montre tout ce qu'un programme sait noter : échauffement puis charges qui montent, deux exercices d'un même
    /// muscle, repos propres à chaque ligne, poids du corps et séries sans nombre fixé.
    public static var strengthExample: Self {
        func exercise(_ muscle: Muscle, _ name: String, _ lines: [(reps: Int?, kilos: Double?, times: Int, rest: Int)]) -> StrengthExercise {
            var value = StrengthExercise(muscle: muscle, name: name)
            value.replace(lines.flatMap { Array(repeating: StrengthTarget(reps: $0.reps, kilos: $0.kilos), count: $0.times) },
                          rests: lines.flatMap { Array(repeating: $0.rest, count: $0.times) })
            return value
        }
        return Self(name: tr("Exemple complet"), exercises: [
            exercise(.chest, tr("Développé couché"), [(12, 40, 2, 90), (8, 60, 3, 150), (5, 70, 2, 180)]),
            exercise(.chest, tr("Écarté à la poulie"), [(15, 12.5, 3, 60)]),
            exercise(.back, tr("Tractions"), [(8, nil, 3, 120)]),
            exercise(.shoulders, tr("Développé militaire"), [(10, 30, 3, 90), (15, 20, 1, 90)]),
            exercise(.biceps, tr("Curl haltères"), [(12, 10, 3, 60)]),
            exercise(.triceps, tr("Dips à l’échec"), [(nil, nil, 2, 120)]),
            exercise(.abs, tr("Relevés de jambes"), [(15, nil, 3, 45)])
        ])
    }

    /// Modèles sans poids : la montre propose le dernier noté pour chaque muscle.
    public static var strengthTemplates: [Self] {
        [
            Self(name: tr("Haut du corps"), exercises: [
                .init(muscle: .chest, count: 4), .init(muscle: .back, count: 4), .init(muscle: .shoulders, rest: 90),
                .init(muscle: .biceps, reps: 12, rest: 60), .init(muscle: .triceps, reps: 12, rest: 60)
            ]),
            Self(name: tr("Bas du corps"), exercises: [
                .init(muscle: .quads, count: 4), .init(muscle: .hamstrings), .init(muscle: .glutes), .init(muscle: .calves, reps: 15, rest: 60)
            ]),
            Self(name: tr("Corps entier"), exercises: [
                .init(muscle: .quads), .init(muscle: .chest), .init(muscle: .back), .init(muscle: .shoulders, rest: 90), .init(muscle: .abs, reps: 15, rest: 60)
            ])
        ]
    }
}

/// Exercice en cours de réglage, ligne par ligne : « 50 répétitions × 20 kg × 3 séries », avec le repos qui suit chacune.
/// L'exercice enregistré garde une série par élément : la montre et les anciennes séances ne voient aucune différence.
public struct StrengthDraft: Identifiable, Hashable, Sendable {
    public static let weightStep = 2.5
    public static let maxSets = 20

    public struct Line: Identifiable, Hashable, Sendable {
        public let id = UUID()
        public fileprivate(set) var reps: Int?
        public fileprivate(set) var kilos: Double?
        /// Nombre de séries identiques.
        public fileprivate(set) var times: Int
        public fileprivate(set) var rest: Int
    }

    private var base: StrengthExercise
    public private(set) var lines: [Line]

    /// Les séries identiques qui se suivent, repos compris, font une ligne.
    public init(_ exercise: StrengthExercise) {
        base = exercise
        lines = []
        for (index, set) in exercise.sets.enumerated() {
            let rest = exercise.rest(after: index)
            if let last = lines.last, last.reps == set.reps, last.kilos == set.kilos, last.rest == rest { lines[lines.count - 1].times += 1 } else {
                lines.append(Line(reps: set.reps, kilos: set.kilos, times: 1, rest: rest))
            }
        }
    }

    public var exercise: StrengthExercise {
        var copy = base
        copy.replace(lines.flatMap { Array(repeating: StrengthTarget(reps: $0.reps, kilos: $0.kilos), count: $0.times) },
                     rests: lines.flatMap { Array(repeating: $0.rest, count: $0.times) })
        return copy
    }
    public var id: UUID { base.id }
    public var name: String { get { base.name } set { base.name = newValue } }
    public var setCount: Int { lines.reduce(0) { $0 + $1.times } }
    public var isFull: Bool { setCount >= Self.maxSets }

    /// À zéro, la case se vide : la montre propose alors la dernière valeur notée.
    public mutating func setReps(_ value: Int?, at index: Int) {
        guard lines.indices.contains(index) else { return }
        lines[index].reps = value.flatMap { $0 > 0 ? min(999, $0) : nil }
    }

    public mutating func setKilos(_ value: Double?, at index: Int) {
        guard lines.indices.contains(index) else { return }
        lines[index].kilos = value.flatMap { $0 > 0 ? min(999, $0) : nil }
    }

    /// Au moins une série par ligne, et vingt en tout pour l'exercice.
    public mutating func setTimes(_ value: Int?, at index: Int) {
        guard lines.indices.contains(index), let value else { return }
        lines[index].times = max(1, min(value, Self.maxSets - setCount + lines[index].times))
    }

    public mutating func setRest(_ seconds: Int, at index: Int) {
        if lines.indices.contains(index) { lines[index].rest = max(0, seconds) }
    }

    public mutating func stepReps(_ step: Int, at index: Int) {
        if lines.indices.contains(index) { setReps((lines[index].reps ?? 0) + step, at: index) }
    }

    public mutating func stepKilos(_ step: Int, at index: Int) {
        if lines.indices.contains(index) { setKilos((lines[index].kilos ?? 0) + Double(step) * Self.weightStep, at: index) }
    }

    public mutating func stepTimes(_ step: Int, at index: Int) {
        if lines.indices.contains(index) { setTimes(lines[index].times + step, at: index) }
    }

    /// Nouvelle ligne juste après une autre, dont elle reprend les valeurs.
    public mutating func insertLine(after index: Int) {
        guard lines.indices.contains(index), !isFull else { return }
        let model = lines[index]
        lines.insert(Line(reps: model.reps, kilos: model.kilos, times: min(model.times, Self.maxSets - setCount), rest: model.rest), at: index + 1)
    }

    /// Amène une ligne à la place `target`, avec son repos.
    public mutating func moveLine(_ index: Int, to target: Int) {
        guard index != target, lines.indices.contains(index), lines.indices.contains(target) else { return }
        lines.insert(lines.remove(at: index), at: target)
    }

    public mutating func removeLine(_ index: Int) {
        if lines.count > 1, lines.indices.contains(index) { lines.remove(at: index) }
    }
}

/// Muscle d'une séance en préparation, avec un ou plusieurs exercices.
public struct StrengthGroup: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let muscle: Muscle
    public var drafts: [StrengthDraft]

    public init(_ muscle: Muscle, _ exercises: [StrengthExercise]) {
        id = UUID(); self.muscle = muscle; drafts = exercises.map(StrengthDraft.init)
    }

    public var setCount: Int { drafts.reduce(0) { $0 + $1.exercise.sets.count } }

    /// Seuls les exercices qui se suivent sont réunis : l'ordre de la séance ne change jamais.
    public static func groups(_ exercises: [StrengthExercise]) -> [Self] {
        exercises.reduce(into: []) { groups, exercise in
            if groups.last?.muscle == exercise.muscle { groups[groups.count - 1].drafts.append(.init(exercise)) } else { groups.append(.init(exercise.muscle, [exercise])) }
        }
    }

    /// Nom d'une séance laissée sans nom : « Pectoraux, dos et épaules ».
    public static func name(_ muscles: [Muscle]) -> String {
        var names: [String] = []
        for muscle in muscles where !names.contains(muscle.title) { names.append(muscle.title) }
        if names.count > 3 { names = names.prefix(2) + [tr("\(names.count - 2) autres muscles")] }
        names = names.enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + tr(" et ") + last
    }
}
