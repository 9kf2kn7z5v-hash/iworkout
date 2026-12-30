import Foundation

/// Muscles proposés en musculation, du haut vers le bas du corps.
public enum Muscle: String, Codable, CaseIterable, Sendable, Identifiable {
    case chest, back, shoulders, biceps, triceps, abs, glutes, quads, hamstrings, calves

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chest: tr("Pectoraux")
        case .back: tr("Dos")
        case .shoulders: tr("Épaules")
        case .biceps: tr("Biceps")
        case .triceps: tr("Triceps")
        case .abs: tr("Abdos")
        case .glutes: tr("Fessiers")
        case .quads: tr("Quadriceps")
        case .hamstrings: tr("Ischios")
        case .calves: tr("Mollets")
        }
    }

    /// Couleur du muscle sur tous les écrans, en mode clair puis en mode sombre. Le nom l'accompagne toujours.
    public var tint: (light: UInt, dark: UInt) {
        switch self {
        case .chest: (0xD9480F, 0xFF8A5C)
        case .back: (0x1C6FD1, 0x5AA9FF)
        case .shoulders: (0x0B8A6B, 0x3DD9AC)
        case .biceps: (0xB7791F, 0xFFC14D)
        case .triceps: (0x6D4AE0, 0xAE97FF)
        case .abs: (0xC2255C, 0xFF7DA8)
        case .glutes: (0xA03BB5, 0xE28BF5)
        case .quads: (0x4C8A12, 0xA2DB4F)
        case .hamstrings: (0x0B7F96, 0x4CCFEA)
        case .calves: (0x8A5A3C, 0xD9A585)
        }
    }

    public static let upper: [Muscle] = [.chest, .back, .shoulders, .biceps, .triceps]
    public static let lower: [Muscle] = [.glutes, .quads, .hamstrings, .calves]
}

/// Une série. Les heures manquent si elle a été ajoutée à la main, les répétitions et le poids si
/// l'utilisateur ne les a pas notés.
public struct StrengthSet: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var muscle: Muscle
    public var start: Date?
    public var end: Date?
    public var reps: Int?
    public var kilos: Double?

    public init(id: UUID = UUID(), muscle: Muscle, start: Date? = nil, end: Date? = nil, reps: Int? = nil, kilos: Double? = nil) {
        self.id = id; self.muscle = muscle; self.start = start; self.end = end; self.reps = reps; self.kilos = kilos
    }

    /// Kilos soulevés ; nil si les répétitions ou le poids ne sont pas notés.
    public var volume: Double? {
        guard let reps, let kilos, reps > 0, kilos > 0 else { return nil }
        return Double(reps) * kilos
    }
}

/// Répétitions et poids voulus pour une série. Zéro vaut « pas noté ».
public struct StrengthTarget: Codable, Hashable, Sendable {
    public let reps: Int?
    public let kilos: Double?

    public init(reps: Int? = nil, kilos: Double? = nil) {
        self.reps = reps.flatMap { $0 > 0 ? $0 : nil }
        self.kilos = kilos.flatMap { $0 > 0 ? $0 : nil }
    }

    public var isEmpty: Bool { reps == nil && kilos == nil }
}

/// Muscles et séries d'une séance de musculation. Aucune horloge ici : l'appelant donne l'heure.
public struct StrengthLog: Codable, Hashable, Sendable {
    /// Muscles prévus ou travaillés, dans l'ordre choisi.
    public private(set) var muscles: [Muscle]
    public private(set) var sets: [StrengthSet]
    /// Muscle en cours, et début de la série ouverte.
    public private(set) var current: Muscle?
    public private(set) var openSince: Date?
    /// Réglage fait par l'utilisateur pour la série en cours ou la suivante ; nil s'il n'a rien changé.
    public private(set) var planned: StrengthTarget?
    /// Exercices préparés sur l'iPhone ; nil pour une séance libre.
    public private(set) var program: StrengthPlan?

    public init(program: StrengthPlan) {
        self.init(muscles: program.exercises.map(\.muscle))
        self.program = program
    }

    public init(muscles: [Muscle] = [], sets: [StrengthSet] = []) {
        self.muscles = []
        self.sets = sets
        for muscle in muscles + sets.map(\.muscle) where !self.muscles.contains(muscle) { self.muscles.append(muscle) }
        current = self.muscles.first
    }

    public var isEmpty: Bool { muscles.isEmpty && sets.isEmpty }
    public var isWorking: Bool { openSince != nil }
    /// Totaux des séries finies ; nil si rien n'est noté.
    public var totalReps: Int? { let reps = sets.compactMap(\.reps); return reps.isEmpty ? nil : reps.reduce(0, +) }
    public var totalVolume: Double? { let volumes = sets.compactMap(\.volume); return volumes.isEmpty ? nil : volumes.reduce(0, +) }
    /// Début du repos ; nil pendant une série et avant la première.
    public var restSince: Date? { isWorking ? nil : sets.last?.end }

    public func count(_ muscle: Muscle) -> Int { sets.filter { $0.muscle == muscle }.count }

    /// Change de muscle. Une série ouverte suit : c'est la correction d'un mauvais choix.
    /// Hors d'une série, le réglage prévu pour l'ancien muscle ne vaut plus.
    public mutating func choose(_ muscle: Muscle) {
        if muscle != current, !isWorking { planned = nil }
        if !muscles.contains(muscle) { muscles.append(muscle) }
        current = muscle
    }

    public mutating func begin(at date: Date) {
        guard openSince == nil, current != nil else { return }
        openSince = max(date, sets.last?.end ?? date)
    }

    /// Répétitions et poids de la série en cours ou de la suivante.
    public mutating func plan(_ target: StrengthTarget) {
        guard current != nil else { return }
        planned = target
    }

    /// Ferme la série ouverte, avec les répétitions et le poids réglés, sinon ceux proposés.
    @discardableResult
    public mutating func finish(at date: Date, reps: Int? = nil, kilos: Double? = nil) -> StrengthSet? {
        guard let start = openSince, let current else { return nil }
        let target = planned ?? StrengthTarget(reps: reps, kilos: kilos)
        openSince = nil; planned = nil
        let set = StrengthSet(muscle: current, start: start, end: max(start, date), reps: target.reps, kilos: target.kilos)
        sets.append(set)
        // Exercice prévu terminé : le suivant se présente seul.
        if let step = doneStep, step.isLast, let next = nextExercise(after: step.index) { self.current = next.muscle }
        return set
    }

    /// Change le repos en cours, et ceux qui le suivent dans l'exercice tant qu'ils étaient les mêmes.
    public mutating func setProgramRest(_ seconds: Int) {
        guard let step = doneStep else { return }
        let rests = step.exercise.allRests, first = step.number - 1
        for index in rests.indices.dropFirst(first).prefix(while: { rests[$0] == rests[first] }) {
            program?.exercises[step.index].setRest(seconds, after: index)
        }
    }

    /// Dernière série notée du muscle : elle sert de proposition pour la suivante.
    public func last(_ muscle: Muscle) -> StrengthSet? { sets.last { $0.muscle == muscle } }

    public mutating func note(_ id: UUID, reps: Int?, kilos: Double?) {
        guard let index = sets.firstIndex(where: { $0.id == id }) else { return }
        sets[index].reps = reps.flatMap { $0 > 0 ? $0 : nil }
        sets[index].kilos = kilos.flatMap { $0 > 0 ? $0 : nil }
    }

    public mutating func remove(_ id: UUID) { sets.removeAll { $0.id == id } }

    /// Fin de séance : la série ouverte est gardée, les muscles prévus mais non travaillés sont retirés
    /// dès qu'au moins une série existe.
    public func closed(at date: Date) -> StrengthLog {
        var copy = self
        copy.finish(at: date)
        let worked = Set(copy.sets.map(\.muscle))
        if !worked.isEmpty { copy.muscles.removeAll { !worked.contains($0) } }
        copy.current = nil; copy.planned = nil
        return copy
    }

    /// Séries d'une portion de séance, décalées. Une série appartient à la portion qui contient son milieu ;
    /// sans heure, elle ne suit que la séance entière.
    public func slice(_ start: Date, _ end: Date, offset: TimeInterval, whole: Bool) -> StrengthLog {
        if whole && offset == 0 { return self }
        let kept = sets.compactMap { set -> StrengthSet? in
            guard let a = set.start, let b = set.end else { return whole ? set : nil }
            let middle = a.addingTimeInterval(b.timeIntervalSince(a) / 2)
            guard middle >= start, middle < end || whole else { return nil }
            var moved = set
            moved.start = max(a, start).addingTimeInterval(offset)
            moved.end = min(b, end).addingTimeInterval(offset)
            return moved
        }
        // Sans aucune série notée, les muscles déclarés valent pour toute la séance.
        return StrengthLog(muscles: sets.isEmpty || whole ? muscles : [], sets: kept)
    }

    public func joined(_ other: StrengthLog) -> StrengthLog { StrengthLog(muscles: muscles + other.muscles, sets: sets + other.sets) }
}

/// État résumé envoyé à l'iPhone pendant la séance.
public struct StrengthLive: Codable, Hashable, Sendable {
    public let muscle: Muscle?
    public let sets: Int
    public let isWorking: Bool
    /// Début de la série ou du repos en cours.
    public let since: Date?

    public init(_ log: StrengthLog) {
        muscle = log.current; sets = log.sets.count; isWorking = log.isWorking
        since = log.openSince ?? log.restSince
    }
}

extension RunningSession {
    /// Musculation et renforcement, enregistrés par iWorkout ou lus dans Santé.
    public var isStrength: Bool { Self.is_strength(activityTypeName) }

    public static func is_strength(_ activity: String) -> Bool {
        let name = activity.lowercased()
        return name.contains("renforcement") || name.contains("muscul")
    }
}

/// Dernières répétitions et dernier poids notés pour chaque muscle, proposés à la séance suivante.
public enum StrengthMemory {
    private static func key(_ muscle: Muscle, _ value: String) -> String { "strengthLast-\(muscle.rawValue)-\(value)" }

    public static func last(_ muscle: Muscle, in defaults: UserDefaults = .standard) -> (Int?, Double?) {
        (defaults.object(forKey: key(muscle, "reps")) as? Int, defaults.object(forKey: key(muscle, "kilos")) as? Double)
    }

    public static func keep(_ set: StrengthSet, in defaults: UserDefaults = .standard) {
        defaults.set(set.reps, forKey: key(set.muscle, "reps"))
        defaults.set(set.kilos, forKey: key(set.muscle, "kilos"))
    }
}

extension StrengthLog {
    /// Ajoute une série à la main, après la dernière du même muscle.
    public mutating func add(_ entry: StrengthSet) {
        choose(entry.muscle)
        if let index = sets.lastIndex(where: { $0.muscle == entry.muscle }) { sets.insert(entry, at: index + 1) } else { sets.append(entry) }
    }

    /// Retire un muscle et ses séries.
    public mutating func drop(_ muscle: Muscle) {
        muscles.removeAll { $0 == muscle }
        sets.removeAll { $0.muscle == muscle }
        if current == muscle { current = muscles.first; planned = nil }
    }
}
