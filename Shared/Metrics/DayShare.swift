import Foundation

/// Ce que l'app transmet au widget : les résultats de l'analyse, que le widget ne peut pas refaire
/// lui-même faute de mémoire. Le widget lit le reste directement dans Santé.
public struct DayShare: Codable, Equatable, Sendable {
    public var computed: Date
    public let energy: DayEnergy?
    /// Fatigue sur sept jours et rapport fatigue / fond, à la date du calcul.
    public let fatigue: Double?
    public let ratio: Double?
    public let form: Double?
    /// De quoi recalculer la récupération d'un nouveau matin sans ouvrir l'app.
    public let wellness: [WellnessDay]
    public let imperial: Bool

    public init(_ athlete: AthleteSnapshot, imperial: Bool) {
        self.init(computed: athlete.computed, energy: athlete.energy, fatigue: athlete.load.today?.fatigue, ratio: athlete.load.ratio,
                  form: athlete.load.today?.form, wellness: athlete.wellness.filter { athlete.computed.timeIntervalSince($0.day) < 70 * 86_400 }, imperial: imperial)
    }

    public init(computed: Date, energy: DayEnergy?, fatigue: Double?, ratio: Double?, form: Double?, wellness: [WellnessDay], imperial: Bool) {
        self.computed = computed
        self.energy = energy
        self.fatigue = fatigue
        self.ratio = ratio
        self.form = form
        self.wellness = wellness
        self.imperial = imperial
    }

    /// Même contenu, même jour : rien à réécrire.
    public func matches(_ other: DayShare, calendar: Calendar = .current) -> Bool {
        var copy = other
        copy.computed = computed
        return copy == self && calendar.isDate(computed, inSameDayAs: other.computed)
    }

    private func age(_ now: Date, _ calendar: Calendar) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: computed), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// Fatigue du jour : sans nouvelle séance connue, elle s'estompe comme dans l'app. Nil après une semaine.
    public func fatigue(now: Date, calendar: Calendar = .current) -> (value: Double, ratio: Double?)? {
        let days = age(now, calendar)
        guard let fatigue, days <= 7 else { return nil }
        let quick = exp(-Double(days) / TrainingLoad.fatigueDays), slow = exp(-Double(days) / TrainingLoad.fitnessDays)
        return (fatigue * quick, ratio.map { $0 * quick / slow })
    }

    /// Énergie du jour. `fresh` : nuits lues dans Santé depuis ; une nuit nouvelle donne un nouveau départ.
    public func energy(fresh: [WellnessDay], now: Date, calendar: Calendar = .current) -> DayEnergy? {
        var days = Dictionary(wellness.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        // Une lecture partielle ne remplace pas une journée déjà connue.
        for day in fresh where day.sleepSeconds != nil || days[day.day] == nil { days[day.day] = day }
        let merged = days.values.sorted { $0.day < $1.day }
        let wake = merged.compactMap(\.wokeAt).filter { $0 <= now }.max().flatMap { now.timeIntervalSince($0) < 20 * 3_600 ? $0 : nil }
        if let energy, age(now, calendar) == 0 {
            guard let wake, wake.timeIntervalSince(energy.wokeAt ?? .distantPast) > 900 else { return energy }
        }
        guard age(now, calendar) <= 7, wake != nil || fresh.contains(where: { calendar.isDate($0.day, inSameDayAs: now) }) else { return nil }
        let form = fatigue == nil ? nil : self.form
        guard let score = Readiness(merged, ratio: fatigue(now: now, calendar: calendar)?.ratio, form: form, now: now).score else { return nil }
        let start = wake ?? calendar.startOfDay(for: now)
        return DayEnergy(morning: score, wokeAt: wake, efforts: energy?.efforts.filter { $0.end > start } ?? [],
                         measuredAt: merged.compactMap(\.measuredAt).filter { $0 <= now }.max())
    }
}

/// Mesures du jour montrées par le widget. Une valeur absente reste absente.
public struct DayBoard: Codable, Equatable, Sendable {
    public struct Ring: Codable, Equatable, Sendable {
        public let value: Double, goal: Double
        public init(value: Double, goal: Double) { self.value = value; self.goal = goal }
        public var share: Double { goal > 0 ? value / goal : 0 }
    }

    public var read: Date
    public var move: Ring?
    /// Anneau « Bouger » réglé en minutes plutôt qu'en calories.
    public var moveIsTime = false
    public var exercise: Ring?
    public var stand: Ring?
    public var meters: Double?
    public var steps: Double?
    public var heart: MetricSample?
    public var stress: StressEstimate?
    public var sleep: SleepNight?
    /// Santé ne donne aucun anneau : l'accès « Activité » est absent ou refusé.
    public var needsRings: Bool?
    public var energy: DayEnergy?
    public var fatigue: Double?
    public var fatigueRatio: Double?
    public var imperial = false

    public init(read: Date) { self.read = read }

    /// Même repère que dans l'app : fatigue rapportée au fond.
    public var fatigueWord: String? { fatigueRatio.map { $0 < 0.8 ? "légère" : $0 <= 1.3 ? "habituelle" : "élevée" } }
}
