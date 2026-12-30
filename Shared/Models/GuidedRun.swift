import Foundation

/// Déroulé d'une séance structurée pendant la course. Aucune horloge ni aucun capteur ici : la
/// montre ou l'iPhone fournit ses mesures, le modèle décide du passage à l'étape suivante.
///
/// Une étape se termine à l'instant exact où son objectif est atteint, interpolé entre deux
/// mesures : quinze répétitions n'accumulent pas de retard sur le programme.
public struct GuidedRun: Codable, Hashable, Sendable {
    /// Mesures cumulées depuis le départ (hors pauses) et valeurs instantanées.
    public struct Reading: Codable, Hashable, Sendable {
        public var seconds: Double
        public var meters: Double
        public var calories: Double
        public var ascent: Double
        public var heartRate: Double?
        public var pace: Double?
        public var power: Double?
        public var cadence: Double?

        public init(seconds: Double = 0, meters: Double = 0, calories: Double = 0, ascent: Double = 0,
                    heartRate: Double? = nil, pace: Double? = nil, power: Double? = nil, cadence: Double? = nil) {
            self.seconds = seconds
            self.meters = meters
            self.calories = calories
            self.ascent = ascent
            self.heartRate = heartRate
            self.pace = pace
            self.power = power
            self.cadence = cadence
        }

        fileprivate func moving(to end: Self, _ f: Double) -> Self {
            var result = end
            result.seconds = seconds + f * (end.seconds - seconds)
            result.meters = meters + f * (end.meters - meters)
            result.calories = calories + f * (end.calories - calories)
            result.ascent = ascent + f * (end.ascent - ascent)
            return result
        }

        public func value(for target: TrainingBlock.Target) -> Double? {
            switch target {
            case .none: nil
            case .pace: pace
            case .speed: pace.flatMap { $0 > 0 ? 3_600 / $0 : nil }
            case .heart, .heartZone: heartRate
            case .watts, .powerZone: power
            case .cadence: cadence
            }
        }
    }

    /// Étape réellement courue, en secondes actives et en mètres depuis le départ.
    public struct Lap: Codable, Hashable, Sendable, Identifiable {
        public let step: Int
        public let start: Double
        public let end: Double
        public let startMeters: Double
        public let endMeters: Double
        /// Temps passé dans la cible, et temps pendant lequel elle a pu être mesurée.
        public let targetSeconds: Double
        public let measuredSeconds: Double
        /// Étape quittée avant d'avoir atteint son objectif.
        public let isCut: Bool
        public var id: Int { step }
    }

    /// Effort en dessous ou au-dessus de la cible (une allure plus rapide est « au-dessus »).
    public enum Gap: String, Codable, Sendable { case under, over }

    public enum Event: Hashable, Sendable {
        case step(Int), countdown(Int), near, gap(Gap), back, finished
    }

    /// Le cardio réagit avec retard : aucune alerte pendant la première minute d'une étape.
    static let heartDelay = 60.0
    static let delay = 15.0
    static let patience = 8.0
    static let repeatDelay = 30.0

    public let name: String
    public let steps: [TrainingBlock]
    public let zones: HeartRateZones
    /// Occurrence du calendrier d'où vient la séance.
    public let eventID: UUID?
    public private(set) var index = 0
    public private(set) var laps: [Lap] = []
    public private(set) var gap: Gap?
    private var origin = Reading()
    private var last = Reading()
    private var targetSeconds = 0.0
    private var measuredSeconds = 0.0
    private var lastCount = 0
    private var isNear = false
    private var outsideSince: Double?
    private var alertedAt: Double?

    public init?(_ program: TrainingProgram, zones: HeartRateZones, eventID: UUID? = nil, from start: Reading = Reading()) {
        guard let steps = try? program.expanded(zones: zones), !steps.isEmpty else { return nil }
        name = program.name
        self.steps = steps
        self.zones = zones
        self.eventID = eventID
        origin = start
        last = start
    }

    public var isFinished: Bool { index >= steps.count }
    public var current: TrainingBlock? { isFinished ? nil : steps[index] }
    public var next: TrainingBlock? { index + 1 < steps.count ? steps[index + 1] : nil }

    /// Part accomplie de l'étape ; nil pour une étape à valider soi-même.
    public func progress(_ now: Reading) -> Double? {
        guard let current, current.goal != .open, current.value > 0 else { return nil }
        return min(1, max(0, done(now, current.goal) / current.value))
    }

    /// Ce qu'il reste (secondes, mètres, kcal ou D+), ou le temps écoulé d'une étape libre.
    public func remaining(_ now: Reading) -> Double {
        guard let current else { return 0 }
        return current.goal == .open ? max(0, now.seconds - origin.seconds) : max(0, current.value - done(now, current.goal))
    }

    /// Plage visée à cet instant, qui se déplace pendant une étape progressive.
    public func range(_ now: Reading) -> ClosedRange<Double>? {
        current?.range(zones, at: progress(now) ?? 0)
    }

    public mutating func update(_ now: Reading) -> [Event] {
        guard !isFinished, now.seconds >= last.seconds, now.meters >= last.meters else { return [] }
        measure(now)
        var events: [Event] = []
        while let boundary = boundary(now) { events += close(at: boundary, cut: false) }
        if !isFinished { events += cues(now) }
        last = now
        return events
    }

    /// Passage à l'étape suivante demandé par le coureur.
    public mutating func skip(_ now: Reading) -> [Event] {
        guard let current else { return [] }
        measure(now)
        let events = close(at: now, cut: current.goal != .open)
        last = now
        return events
    }

    /// Clôt l'étape en cours quand la séance s'arrête avant la fin du programme.
    public mutating func stop(_ now: Reading) {
        guard let current, now.seconds > origin.seconds else { return }
        _ = close(at: now, cut: current.goal != .open)
        index = max(index, laps.count)
    }

    // MARK: - Interne

    private func done(_ now: Reading, _ goal: TrainingBlock.Goal) -> Double {
        switch goal {
        case .time: now.seconds - origin.seconds
        case .meters: now.meters - origin.meters
        case .calories: now.calories - origin.calories
        case .ascent: now.ascent - origin.ascent
        case .open: 0
        }
    }

    private func boundary(_ now: Reading) -> Reading? {
        guard let current, current.goal != .open else { return nil }
        let reached = done(now, current.goal), before = done(last, current.goal)
        // Un arrondi de capteur ne doit pas laisser une étape à un dixième de seconde de sa fin.
        guard reached >= current.value - 1e-6 else { return nil }
        let f = reached > before ? min(1, max(0, (current.value - before) / (reached - before))) : 1
        return last.moving(to: now, f)
    }

    private mutating func measure(_ now: Reading) {
        let elapsed = now.seconds - last.seconds
        guard let current, elapsed > 0, elapsed <= 10, let value = now.value(for: current.target),
              let range = range(now) else { return }
        measuredSeconds += elapsed
        if range.contains(value) { targetSeconds += elapsed }
    }

    private mutating func close(at end: Reading, cut: Bool) -> [Event] {
        laps.append(Lap(step: index, start: origin.seconds, end: end.seconds, startMeters: origin.meters,
                        endMeters: end.meters, targetSeconds: min(targetSeconds, end.seconds - origin.seconds),
                        measuredSeconds: min(measuredSeconds, end.seconds - origin.seconds), isCut: cut))
        index += 1
        origin = end
        last = end
        targetSeconds = 0
        measuredSeconds = 0
        lastCount = 0
        isNear = false
        gap = nil
        outsideSince = nil
        alertedAt = nil
        return [isFinished ? .finished : .step(index)]
    }

    private mutating func cues(_ now: Reading) -> [Event] {
        guard let current else { return [] }
        var events: [Event] = []
        let left = remaining(now)
        if current.goal == .time, current.value >= 10 {
            let count = Int(left.rounded(.up))
            if (1...3).contains(count), count != lastCount {
                lastCount = count
                events.append(.countdown(count))
            }
        }
        if current.goal == .meters, current.value >= 200, left <= 50, !isNear {
            isNear = true
            events.append(.near)
        }
        let isHeart = current.target == .heart || current.target == .heartZone
        guard now.seconds - origin.seconds >= (isHeart ? Self.heartDelay : Self.delay),
              let value = now.value(for: current.target), let range = range(now) else { return events }
        guard !range.contains(value) else {
            outsideSince = nil
            alertedAt = nil
            if gap != nil {
                gap = nil
                events.append(.back)
            }
            return events
        }
        let since = outsideSince ?? now.seconds
        outsideSince = since
        let isHigh = value > range.upperBound
        let direction: Gap = (current.target == .pace ? !isHigh : isHigh) ? .over : .under
        if now.seconds - since >= Self.patience, alertedAt.map({ now.seconds - $0 >= Self.repeatDelay }) ?? true {
            alertedAt = now.seconds
            gap = direction
            events.append(.gap(direction))
        }
        return events
    }
}

/// Textes affichés et prononcés pendant une séance guidée.
public enum GuidedWords {
    public static func advice(_ gap: GuidedRun.Gap, _ target: TrainingBlock.Target) -> String {
        switch (target, gap) {
        case (.cadence, .under): tr("Augmente la cadence")
        case (.cadence, .over): tr("Allonge un peu la foulée")
        case (.heart, .over), (.heartZone, .over): tr("Cœur trop haut, ralentis")
        case (.heart, .under), (.heartZone, .under): tr("Cœur trop bas, accélère un peu")
        case (_, .over): tr("Trop vite, ralentis")
        case (_, .under): tr("Trop lent, accélère")
        }
    }

    public static func phrase(_ event: GuidedRun.Event, in run: GuidedRun) -> String? {
        switch event {
        case .step:
            guard let step = run.current else { return nil }
            var words = step.title
            if let place = step.place?.components(separatedBy: " · ").last?.replacingOccurrences(of: "/", with: tr(" sur ")) {
                words += " " + place
            }
            words += ". " + goal(step)
            if let target = target(step, zones: run.zones) { words += ", " + target }
            return words + "."
        case .near: return tr("Plus que cinquante mètres.")
        case .gap(let gap): return run.current.map { advice(gap, $0.target) + "." }
        case .finished: return tr("Séance terminée. Bravo.")
        case .countdown, .back: return nil
        }
    }

    public static func goal(_ step: TrainingBlock) -> String {
        switch step.goal {
        case .time: time(step.value)
        case .meters: step.value >= 1_000
            ? Formatters.number_string(step.value / 1_000, decimals: step.value.truncatingRemainder(dividingBy: 1_000) == 0 ? 0 : 1) + tr(" kilomètres")
            : Formatters.number_string(step.value, decimals: 0) + tr(" mètres")
        case .calories: Formatters.number_string(step.value, decimals: 0) + tr(" kilocalories")
        case .ascent: Formatters.number_string(step.value, decimals: 0) + tr(" mètres de dénivelé")
        case .open: tr("touche Suivant quand tu es prêt")
        }
    }

    public static func target(_ step: TrainingBlock, zones: HeartRateZones) -> String? {
        guard let range = step.range(zones) else { return nil }
        let middle = (range.lowerBound + range.upperBound) / 2
        switch step.target {
        case .none: return nil
        case .heartZone: return tr("zone \(step.zone)")
        case .powerZone: return tr("zone de puissance \(step.zone)")
        case .pace:
            let start = tr("à ") + pace(middle)
            guard step.isProgressive, let a = step.endLower, let b = step.endUpper else { return start + tr(" au kilomètre") }
            return tr("de ") + pace(middle) + tr(" à ") + pace((a + b) / 2) + tr(" au kilomètre")
        case .speed: return tr("à \(Formatters.number_string(middle, decimals: 1)) kilomètres-heure")
        case .heart: return tr("entre \(Int(range.lowerBound)) et \(Int(range.upperBound)) battements")
        case .watts: return tr("entre \(Int(range.lowerBound)) et \(Int(range.upperBound)) watts")
        case .cadence: return tr("entre \(Int(range.lowerBound)) et \(Int(range.upperBound)) pas par minute")
        }
    }

    public static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3_600, minutes = total % 3_600 / 60, rest = total % 60
        return [hours > 0 ? Plural.text(hours, "heure") : nil, minutes > 0 ? Plural.text(minutes, "minute") : nil,
                rest > 0 || total == 0 ? Plural.text(rest, "seconde") : nil].compactMap { $0 }.joined(separator: " ")
    }

    private static func pace(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return total % 60 == 0 ? tr("\(total / 60) minutes") : tr("\(total / 60) minutes \(total % 60)")
    }
}

/// Séances envoyées à la montre : celles du calendrier et la bibliothèque.
public struct WatchPrograms: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public let id: UUID
        /// Date prévue ; nil pour un modèle de la bibliothèque.
        public let date: Date?
        public let program: TrainingProgram
        public let zones: HeartRateZones
        public init(id: UUID, date: Date?, program: TrainingProgram, zones: HeartRateZones) {
            self.id = id
            self.date = date
            self.program = program
            self.zones = zones
        }
    }

    public let updated: Date
    public let items: [Item]

    public init(items: [Item], updated: Date = Date()) {
        self.items = items
        self.updated = updated
    }

    /// Les deux prochaines semaines du calendrier puis la bibliothèque, favoris d'abord.
    public init(programs: [TrainingProgram], events: [TrainingEvent], zones: HeartRateZones, now: Date = Date(),
                calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let planned = events.filter { $0.sessionID == nil && $0.date >= today && $0.date < today.addingTimeInterval(14 * 86_400) }
            .sorted { $0.date < $1.date }.prefix(20)
            .map { Item(id: $0.id, date: $0.date, program: $0.program, zones: $0.zones) }
        let library = programs.sorted { $0.favorite && !$1.favorite }.prefix(20)
            .map { Item(id: $0.id, date: nil, program: $0, zones: zones) }
        self.init(items: planned + library, updated: now)
    }
}

public enum WatchProgramStorage {
    public static let changed = Notification.Name("iWorkoutProgramsUpdated")
    private static var url: URL { StorageLocation.support.appendingPathComponent("iWorkout/watch-programs.json") }

    public static func load() -> WatchPrograms? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WatchPrograms.self, from: $0) }
    }

    public static func save(_ programs: WatchPrograms) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(programs).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
