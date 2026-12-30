import Foundation

/// Les unités de stockage sont les secondes actives, les mètres, les kcal
/// et, pour les cibles d'allure, les secondes par kilomètre.
public struct TrainingBlock: Identifiable, Codable, Hashable, Sendable {
    public enum Role: String, CaseIterable, Codable, Sendable {
        case warmup = "Échauffement", free = "Course libre", work = "Effort"
        case activeRest = "Récupération active", rest = "Repos", cooldown = "Retour au calme"
        case stretch = "Étirements", group = "Série"
        public var recovery: Bool { self == .rest || self == .activeRest }
        public var stationary: Bool { self == .rest || self == .stretch }

        /// Nom affiché ; la valeur enregistrée ne change pas.
        public func title(for sport: WorkoutSport) -> String {
            guard self == .free, !sport.isRun else { return tr(stored: rawValue) }
            return sport == .walk ? tr("Marche libre") : tr("Exercice libre")
        }
    }

    public enum Goal: String, CaseIterable, Codable, Sendable {
        case time = "Durée", meters = "Distance", calories = "Calories actives"
        case ascent = "Dénivelé positif", open = "Validation manuelle"

        /// Vrai si la montre peut mesurer cette fin d'étape pendant ce sport.
        public func isAvailable(for sport: WorkoutSport) -> Bool {
            switch self {
            case .time, .calories, .open: true
            case .meters: sport.hasDistance
            case .ascent: sport.isOutdoor
            }
        }
    }

    public enum Target: String, CaseIterable, Codable, Sendable {
        case none = "Libre", pace = "Allure", speed = "Vitesse", heart = "Fréquence cardiaque"
        case heartZone = "Zone cardiaque", watts = "Puissance", powerZone = "Zone de puissance", cadence = "Cadence"

        public var unit: String {
            switch self {
            case .none: ""
            case .pace: "s/km"
            case .speed: "km/h"
            case .heart, .heartZone: "bpm"
            case .watts, .powerZone: "W"
            case .cadence: tr("pas/min")
            }
        }

        public var allowed: ClosedRange<Double> {
            switch self {
            case .none: 0...0
            case .pace: 60...3600
            case .speed: 0.1...60
            case .heart, .heartZone: 30...250
            case .watts, .powerZone: 1...5000
            case .cadence: 1...400
            }
        }
        /// Vrai si la montre peut mesurer cette cible pendant ce sport.
        public func isAvailable(for sport: WorkoutSport) -> Bool {
            switch self {
            case .none, .heart, .heartZone: true
            case .pace, .speed: sport.hasDistance
            case .watts, .powerZone, .cadence: sport.isRun
            }
        }

        /// Cibles dont la plage peut glisser du début à la fin de l'étape.
        public var canProgress: Bool { [.pace, .speed, .heart, .watts, .cadence].contains(self) }

        public func formatted(_ value: Double) -> String {
            if self == .pace { return Formatters.pace_string(sec_per_km: value) }
            return Formatters.number_string(value, decimals: self == .speed ? 1 : 0) + " " + unit
        }
    }

    public var id = UUID()
    public var name: String
    public var role: Role
    public var goal: Goal
    public var value: Double
    public var target: Target
    /// Pour la puissance, les bornes de la zone sont saisies par le coureur.
    public var zone: Int
    public var lower: Double
    public var upper: Double
    public var rpe: Int
    public var children: [TrainingBlock]
    public var iterations: Int
    public var recoverySeconds: Double
    public var passiveRecovery: Bool
    /// Plage visée à la fin d'une étape progressive ; nil pour une cible constante.
    public var endLower: Double?
    public var endUpper: Double?
    /// Rang dans les séries (« 2/5 »), rempli seulement au déroulé.
    public var place: String?

    public init(_ role: Role, _ goal: Goal = .time, _ value: Double = 300, name: String = "",
                target: Target = .none, zone: Int = 2, lower: Double = 0, upper: Double = 0,
                rpe: Int? = nil, children: [TrainingBlock] = [], iterations: Int = 1,
                recoverySeconds: Double = 0, passiveRecovery: Bool = false,
                endLower: Double? = nil, endUpper: Double? = nil) {
        self.role = role
        self.name = name
        self.goal = goal
        self.value = value
        self.target = target
        self.zone = zone
        self.lower = lower
        self.upper = upper
        self.rpe = rpe ?? (role == .work ? 7 : role.stationary ? 0 : role.recovery ? 2 : 3)
        self.children = children
        self.iterations = iterations
        self.recoverySeconds = recoverySeconds
        self.passiveRecovery = passiveRecovery
        self.endLower = endLower
        self.endUpper = endUpper
    }

    /// Une étape sans durée connue ne peut pas progresser : rien ne dit où elle en est.
    public var canProgress: Bool { target.canProgress && goal != .open }
    public var isProgressive: Bool { canProgress && endLower != nil && endUpper != nil }

    /// Active la cible progressive avec une arrivée un peu plus exigeante, ou revient à une cible constante.
    public mutating func setProgressive(_ on: Bool) {
        guard on, canProgress else { (endLower, endUpper) = (nil, nil); return }
        let shift: Double = switch target {
        case .pace: -20
        case .speed: 1
        case .watts: 30
        default: 10
        }
        // Le décalage est réduit près des limites, sans jamais resserrer la plage.
        let limits = target.allowed
        let room = min(max(shift, limits.lowerBound - lower), limits.upperBound - upper)
        (endLower, endUpper) = (lower + room, upper + room)
    }

    public var title: String { title(for: .run) }
    public func title(for sport: WorkoutSport) -> String { name.isEmpty ? role.title(for: sport) : name }

    /// Vrai si la montre peut suivre cette étape, et celles qu'elle contient, pendant ce sport.
    public func isAvailable(for sport: WorkoutSport) -> Bool {
        role == .group ? children.allSatisfy { $0.isAvailable(for: sport) } : goal.isAvailable(for: sport) && target.isAvailable(for: sport)
    }

    /// La même étape sans ce que ce sport ne mesure pas : fin à valider soi-même, cible libre.
    public func adapted(to sport: WorkoutSport) -> Self {
        var copy = self
        copy.children = children.map { $0.adapted(to: sport) }
        guard role != .group else { return copy }
        if !goal.isAvailable(for: sport) { copy.goal = .open }
        if !target.isAvailable(for: sport) { copy.target = .none }
        if !copy.canProgress { copy.setProgressive(false) }
        return copy
    }
    public var goalText: String {
        switch goal {
        case .time: Formatters.duration_string(seconds: value)
        case .meters: Formatters.number_string(value, decimals: 0) + " m"
        case .ascent: Formatters.number_string(value, decimals: 0) + tr(" m D+")
        case .calories: Formatters.number_string(value, decimals: 0) + " kcal"
        case .open: tr("Manuel")
        }
    }
    public var targetText: String {
        switch target {
        case .none: tr("Libre")
        case .heartZone: tr("FC · Z\(zone)")
        case .powerZone: tr("Z\(zone) · \(target.formatted(lower)) à \(target.formatted(upper))")
        default:
            if isProgressive, let endLower, let endUpper {
                "\(target.formatted((lower + upper) / 2)) → \(target.formatted((endLower + endUpper) / 2))"
            } else {
                tr("\(target.formatted(lower)) à \(target.formatted(upper))")
            }
        }
    }

    public func duplicate() -> Self {
        var copy = self
        copy.id = UUID()
        copy.children = children.map { $0.duplicate() }
        return copy
    }

    public func range(_ zones: HeartRateZones) -> ClosedRange<Double>? {
        if target == .none { return nil }
        var lo = lower, hi = upper
        if target == .heartZone {
            guard let bound = zones.zones.first(where: { $0.index == zone })?.upperBoundBpm else { return nil }
            lo = (zones.zones.first(where: { $0.index == zone - 1 })?.upperBoundBpm ?? 29) + 1
            hi = bound
        }
        if isProgressive, let endLower, let endUpper {
            guard endLower < endUpper, target.allowed.contains(endLower), target.allowed.contains(endUpper) else { return nil }
        }
        guard lo < hi, target.allowed.contains(lo), target.allowed.contains(hi) else { return nil }
        return lo...hi
    }

    /// Plage visée après la fraction indiquée de l'étape. L'allure progresse à accélération
    /// constante : c'est la vitesse qui varie régulièrement.
    public func range(_ zones: HeartRateZones, at fraction: Double) -> ClosedRange<Double>? {
        guard let start = range(zones) else { return nil }
        guard isProgressive, let endLower, let endUpper else { return start }
        let f = min(1, max(0, fraction))
        func mix(_ a: Double, _ b: Double) -> Double {
            if f == 0 { return a }
            if f == 1 { return b }
            return target == .pace ? 1 / ((1 - f) / a + f / b) : a + f * (b - a)
        }
        let low = mix(start.lowerBound, endLower), high = mix(start.upperBound, endUpper)
        return low < high ? low...high : nil
    }

    /// Toutes les valeurs visées au cours de l'étape, pour les appareils sans cible progressive.
    public func envelope(_ zones: HeartRateZones) -> ClosedRange<Double>? {
        guard let start = range(zones), let end = range(zones, at: 1) else { return nil }
        return min(start.lowerBound, end.lowerBound)...max(start.upperBound, end.upperBound)
    }

    public func estimate(easyPace: Double) -> (seconds: Double?, meters: Double?) {
        var pace = easyPace
        if target == .pace { pace = (lower + upper) / 2 }
        if target == .speed { pace = 3600 / ((lower + upper) / 2) }
        if isProgressive, let endLower, let endUpper {
            let end = (endLower + endUpper) / 2
            if target == .pace { pace = 2 / (1 / pace + 1 / end) }
            if target == .speed { pace = 3600 / (((lower + upper) / 2 + end) / 2) }
        }
        switch goal {
        case .time: return (value, role.stationary ? 0 : pace > 0 ? 1000 * value / pace : nil)
        case .meters: return (pace > 0 ? pace * value / 1000 : nil, value)
        default: return (nil, nil)
        }
    }
}

public enum TrainingProblem: String, LocalizedError, Sendable {
    case name = "Donne un nom à la séance."
    case empty = "Chaque séance et chaque série doit contenir au moins une étape."
    case tooLong = "Limite de 250 étapes développées, 50 répétitions et 4 niveaux de séries."
    case goal = "Vérifie les objectifs et les durées. Le repos et les étirements sont statiques."
    case sport = "Certaines étapes ont une fin ou une cible que ce type d’activité ne mesure pas."
    case target = "Vérifie les cibles. Le minimum doit être inférieur au maximum et les valeurs dans la plage indiquée."
    public var errorDescription: String? { tr(stored: rawValue) }
}

public struct TrainingProgram: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var favorite = false
    public var blocks: [TrainingBlock]
    /// Allure de référence explicitement réglable pour les blocs sans cible d'allure.
    public var easyPace: Double
    /// Absent des séances créées avant le choix du type d'activité : ce sont des courses en extérieur.
    private var sport: WorkoutSport?
    /// Exercices d'une séance de musculation ; `blocks` en est alors déduit. nil pour les autres séances.
    public private(set) var exercises: [StrengthExercise]?

    public init(name: String, blocks: [TrainingBlock], easyPace: Double = 360, activity: WorkoutSport = .run) {
        self.name = name
        self.blocks = blocks
        self.easyPace = easyPace
        self.activity = activity
    }

    public var activity: WorkoutSport {
        get { sport ?? .run }
        // La course en extérieur reste absente du fichier : une ancienne séance et sa copie restent égales.
        set { sport = newValue == .run ? nil : newValue }
    }

    public mutating func setExercises(_ new: [StrengthExercise]) {
        activity = .strength
        exercises = new
        blocks = Self.blocks(new)
    }

    /// Change le type d'activité. L'allure de référence suit si elle n'a pas été réglée.
    public mutating func setActivity(_ new: WorkoutSport) {
        if easyPace == Self.defaultPace(activity) { easyPace = Self.defaultPace(new) }
        activity = new
    }

    private static func defaultPace(_ sport: WorkoutSport) -> Double { sport == .walk ? 660 : 360 }

    /// Vrai si la séance peut guider ce sport : une course prévue dehors se fait aussi sur tapis.
    public func fits(_ sport: WorkoutSport) -> Bool { activity == sport || activity.isRun && sport.isRun }

    public var suitsActivity: Bool { blocks.allSatisfy { $0.isAvailable(for: activity) } }
    public mutating func adaptToActivity() { blocks = blocks.map { $0.adapted(to: activity) } }

    public func expanded(zones: HeartRateZones = .defaults) throws -> [TrainingBlock] {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TrainingProblem.name }
        guard (60...3600).contains(easyPace) else { throw TrainingProblem.target }
        var steps: [TrainingBlock] = []
        func visit(_ blocks: [TrainingBlock], depth: Int, place: String) throws {
            guard !blocks.isEmpty else { throw TrainingProblem.empty }
            guard depth <= 4 else { throw TrainingProblem.tooLong }
            for b in blocks {
                guard steps.count < 250 else { throw TrainingProblem.tooLong }
                if b.role == .group {
                    guard (1...50).contains(b.iterations) else { throw TrainingProblem.tooLong }
                    guard (0...86400).contains(b.recoverySeconds) else { throw TrainingProblem.goal }
                    for i in 0..<b.iterations {
                        if i > 0 && b.recoverySeconds > 0 {
                            steps.append(.init(b.passiveRecovery ? .rest : .activeRest, .time, b.recoverySeconds))
                        }
                        let rank = b.iterations > 1 ? "\(i + 1)/\(b.iterations)" : ""
                        try visit(b.children, depth: depth + 1,
                                  place: [place, rank].filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                } else {
                    guard (0...10).contains(b.rpe),
                          b.goal == .open || (1...1_000_000).contains(b.value),
                          !b.role.stationary || (b.goal == .time || b.goal == .open)
                    else { throw TrainingProblem.goal }
                    guard b.isAvailable(for: activity) else { throw TrainingProblem.sport }
                    guard (1...7).contains(b.zone), b.target == .none || b.envelope(zones) != nil
                    else { throw TrainingProblem.target }
                    var step = b
                    step.place = place.isEmpty ? nil : place
                    // La montre et l'app Exercice n'affichent que l'étape : elle porte déjà le bon nom.
                    if !activity.isRun, step.name.isEmpty, step.role == .free { step.name = step.title(for: activity) }
                    steps.append(step)
                }
            }
        }
        try visit(blocks, depth: 0, place: "")
        return steps
    }

    public struct Forecast: Sendable {
        public let steps: [TrainingBlock]
        public let seconds: Double
        public let meters: Double
        public let unknown: Int
        /// Indice descriptif de charge prévue, en minutes × difficulté cible (0 à 10).
        public let plannedLoad: Double
        public let minutesByIntensity: [Double]
    }

    public func forecast(zones: HeartRateZones = .defaults) throws -> Forecast {
        let steps = try expanded(zones: zones)
        var seconds = 0.0, meters = 0.0, load = 0.0, unknown = 0
        var minutes = [0.0, 0.0, 0.0]
        for block in steps {
            let prediction = block.estimate(easyPace: easyPace)
            guard let time = prediction.seconds, let distance = activity.hasDistance ? prediction.meters : 0 else {
                unknown += 1
                continue
            }
            seconds += time
            meters += distance
            load += time / 60 * Double(block.rpe)
            minutes[block.rpe < 4 ? 0 : block.rpe < 7 ? 1 : 2] += time / 60
        }
        return Forecast(steps: steps, seconds: seconds, meters: meters, unknown: unknown,
                        plannedLoad: load, minutesByIntensity: minutes)
    }

    public static var templates: [Self] {
        let fast = TrainingBlock(.work, .meters, 400, target: .pace, lower: 225, upper: 235, rpe: 8)
        let set = TrainingBlock(.group, children: [fast], iterations: 5, recoverySeconds: 60)
        let series = TrainingBlock(.group, children: [set], iterations: 3, recoverySeconds: 180)
        return [
            Self(name: "3 × 5 × 400 m · 3′50″/km", blocks: [
                .init(.warmup, .time, 1200, target: .heartZone, zone: 2),
                .init(.work, .time, 300, name: tr("Accélération progressive"), target: .pace, lower: 325, upper: 345,
                      rpe: 5, endLower: 265, endUpper: 280),
                series,
                .init(.work, .time, 600, name: tr("Seuil"), target: .heartZone, zone: 4),
                .init(.cooldown, .time, 900)
            ]),
            Self(name: tr("Endurance · 45 min"), blocks: [
                .init(.warmup, .time, 600), .init(.free, .time, 1800, target: .heartZone, zone: 2),
                .init(.cooldown, .time, 300)
            ]),
            Self(name: "10 × 30 / 30", blocks: [
                .init(.warmup, .time, 900),
                .init(.group, children: [.init(.work, .time, 30, rpe: 8)], iterations: 10, recoverySeconds: 30),
                .init(.cooldown, .time, 600)
            ]),
            Self(name: tr("Côtes · 6 × 30 m D+"), blocks: [
                .init(.warmup, .time, 900),
                .init(.group, children: [.init(.work, .ascent, 30), .init(.activeRest, .open)], iterations: 6),
                .init(.cooldown, .time, 600)
            ])
        ]
    }
}

/// Vue à plat d'un programme imbriqué : une ligne par bloc et une ligne de fin par série, pour
/// pouvoir déposer un bloc dans une série ou juste après elle.
public struct TrainingOutline: Sendable {
    public struct Row: Identifiable, Hashable, Sendable {
        public let block: TrainingBlock
        public let depth: Int
        public let isEnd: Bool
        public var id: String { block.id.uuidString + (isEnd ? "-fin" : "") }
    }

    public static func rows(_ blocks: [TrainingBlock], depth: Int = 0) -> [Row] {
        blocks.flatMap { block -> [Row] in
            guard block.role == .group else { return [Row(block: block, depth: depth, isEnd: false)] }
            return [Row(block: block, depth: depth, isEnd: false)] + rows(block.children, depth: depth + 1)
                + [Row(block: block, depth: depth, isEnd: true)]
        }
    }

    /// Déplace une ligne, avec toute la série s'il s'agit d'un début de série. Les positions sont
    /// celles d'une liste SwiftUI (`onMove`). Un déplacement impossible ne change rien.
    public static func moving(_ blocks: [TrainingBlock], from: Int, to: Int) -> [TrainingBlock] {
        let lines = Self.rows(blocks)
        guard lines.indices.contains(from), (0...lines.count).contains(to), !lines[from].isEnd else { return blocks }
        let moved = lines[from].block
        let last = moved.role == .group ? lines.firstIndex { $0.block.id == moved.id && $0.isEnd } ?? from : from
        guard to < from || to > last + 1 else { return blocks }
        let previous = to > 0 ? lines[to - 1] : nil
        let result = inserting(moved, after: previous, in: removing(moved.id, from: blocks))
        return depth(result) <= 4 ? result : blocks
    }

    /// Monte ou descend un bloc d'un cran, en entrant dans les séries rencontrées ou en en sortant.
    public static func stepping(_ blocks: [TrainingBlock], _ id: UUID, down: Bool) -> [TrainingBlock] {
        let lines = Self.rows(blocks)
        guard let first = lines.firstIndex(where: { $0.block.id == id && !$0.isEnd }),
              let last = lines.lastIndex(where: { $0.block.id == id }) else { return blocks }
        return moving(blocks, from: first, to: down ? last + 2 : first - 1)
    }

    /// Copie un bloc juste après lui, au même niveau.
    public static func duplicating(_ id: UUID, in blocks: [TrainingBlock]) -> [TrainingBlock] {
        guard let row = Self.rows(blocks).last(where: { $0.block.id == id }) else { return blocks }
        return inserting(row.block.duplicate(), after: row, in: blocks)
    }

    public static func removing(_ id: UUID, from blocks: [TrainingBlock]) -> [TrainingBlock] {
        blocks.filter { $0.id != id }.map { block in
            var copy = block
            copy.children = removing(id, from: block.children)
            return copy
        }
    }

    /// Après un début de série, le bloc devient le premier de la série ; après une fin de série,
    /// il se place à côté d'elle.
    public static func inserting(_ block: TrainingBlock, after row: Row?, in blocks: [TrainingBlock]) -> [TrainingBlock] {
        guard let row else { return [block] + blocks }
        var result: [TrainingBlock] = []
        for item in blocks {
            var copy = item
            if item.id == row.block.id {
                if item.role == .group, !row.isEnd {
                    copy.children.insert(block, at: 0)
                    result.append(copy)
                } else { result += [copy, block] }
            } else {
                copy.children = inserting(block, after: row, in: item.children, nested: true)
                result.append(copy)
            }
        }
        return result
    }

    private static func inserting(_ block: TrainingBlock, after row: Row, in blocks: [TrainingBlock], nested: Bool) -> [TrainingBlock] {
        blocks.isEmpty ? [] : inserting(block, after: Optional(row), in: blocks)
    }

    public static func replacing(_ block: TrainingBlock, in blocks: [TrainingBlock]) -> [TrainingBlock] {
        blocks.map { item in
            if item.id == block.id { return block }
            var copy = item
            copy.children = replacing(block, in: item.children)
            return copy
        }
    }

    public static func appending(_ block: TrainingBlock, to group: UUID?, in blocks: [TrainingBlock]) -> [TrainingBlock] {
        guard let group else { return blocks + [block] }
        return blocks.map { item in
            var copy = item
            if item.id == group { copy.children.append(block) } else { copy.children = appending(block, to: group, in: item.children, nested: true) }
            return copy
        }
    }

    private static func appending(_ block: TrainingBlock, to group: UUID, in blocks: [TrainingBlock], nested: Bool) -> [TrainingBlock] {
        blocks.isEmpty ? [] : appending(block, to: Optional(group), in: blocks)
    }

    private static func depth(_ blocks: [TrainingBlock]) -> Int {
        blocks.map { $0.role == .group ? 1 + depth($0.children) : 0 }.max() ?? 0
    }
}

/// Les occurrences conservent une copie datée du modèle. Toute modification
/// ultérieure de celui-ci est indépendante des séances déjà programmées.
public struct TrainingEvent: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let program: TrainingProgram
    public let zones: HeartRateZones
    public var sessionID: UUID?
    public var raceGoalID: UUID?
    public var watchScheduled = false
    public var watchCompleted = false

    public init(date: Date, program: TrainingProgram, zones: HeartRateZones, sessionID: UUID? = nil) {
        self.id = UUID()
        self.date = date
        self.program = program
        self.zones = zones
        self.sessionID = sessionID
    }

    public static func series(program: TrainingProgram, zones: HeartRateZones, first: Date,
                              everyDays: Int, count: Int, calendar: Calendar = .current) -> [Self] {
        guard (1...90).contains(everyDays), (1...52).contains(count) else { return [] }
        return (0..<count).compactMap { i in
            calendar.date(byAdding: .day, value: i * everyDays, to: first)
                .map { Self(date: $0, program: program, zones: zones) }
        }
    }
}
