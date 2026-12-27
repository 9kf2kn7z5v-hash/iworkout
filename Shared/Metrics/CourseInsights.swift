import Foundation

/// Relief d'un parcours : profil lissé, cumuls, pentes et montées.
/// Les altitudes viennent du fichier, du GPS ou d'un modèle de terrain ; rien n'est inventé
/// quand un point n'en a pas.
public struct CourseProfile: Sendable {
    public struct Sample: Hashable, Sendable {
        public let meters: Double
        public let altitude: Double
    }

    /// Pas du profil : 25 m, plus large sur un très long parcours.
    public let samples: [Sample]
    public let ascent: Double
    public let descent: Double
    public let uphillMeters: Double
    public let downhillMeters: Double
    /// Plus fortes pentes tenues sur environ 100 m.
    public let steepestClimb: Double
    public let steepestDescent: Double
    public let climbs: [Climb]
    /// Distance plate demandant le même effort, cumulée à chaque échantillon.
    private let equivalents: [Double]

    /// Altitudes de `samples`, à part : lues à chaque position pendant une course suivie.
    private let altitudes: [Double]
    public var total: Double { samples.last?.meters ?? 0 }
    public var equivalentMeters: Double { equivalents.last ?? 0 }
    public var flatMeters: Double { max(0, total - uphillMeters - downhillMeters) }

    public init?(_ plan: CoursePlan) {
        let altitudes = plan.pins.compactMap(\.elevation)
        guard altitudes.count >= 2, altitudes.count == plan.pins.count, plan.total >= 50 else { return nil }
        let count = max(2, min(4_000, Int((plan.total / 25).rounded(.up))))
        let step = plan.total / Double(count)
        var raw: [Double] = [], cursor = 0
        for index in 0...count {
            let at = min(plan.total, Double(index) * step)
            while cursor < plan.meters.count - 2, plan.meters[cursor + 1] <= at { cursor += 1 }
            let share = (at - plan.meters[cursor]) / (plan.meters[cursor + 1] - plan.meters[cursor])
            raw.append(altitudes[cursor] + min(1, max(0, share)) * (altitudes[cursor + 1] - altitudes[cursor]))
        }
        // Moyenne sur une centaine de mètres : le bruit d'altitude ne crée pas de fausses côtes.
        let reach = max(1, Int((50 / step).rounded()))
        let smooth = raw.indices.map { index -> Double in
            let near = min(reach, index, raw.count - 1 - index)
            let window = raw[(index - near)...(index + near)]
            return window.reduce(0, +) / Double(window.count)
        }
        self.altitudes = smooth
        samples = smooth.enumerated().map { Sample(meters: min(plan.total, Double($0.offset) * step), altitude: $0.element) }

        // Cumuls avec un seuil de 2 m : une ondulation plus faible n'est pas du dénivelé.
        var up = 0.0, down = 0.0, reference = smooth[0]
        for altitude in smooth.dropFirst() where abs(altitude - reference) >= 2 {
            if altitude > reference { up += altitude - reference } else { down += reference - altitude }
            reference = altitude
        }
        ascent = up
        descent = down

        let span = max(1, Int((100 / step).rounded()))
        var climbing = 0.0, dropping = 0.0, steepUp = 0.0, steepDown = 0.0, flat = [0.0]
        for index in 1..<samples.count {
            let low = max(0, index - (span + 1) / 2), high = min(samples.count - 1, low + span)
            let grade = (smooth[high] - smooth[low]) / max(1, samples[high].meters - samples[low].meters)
            let length = samples[index].meters - samples[index - 1].meters
            if grade >= 0.015 { climbing += length } else if grade <= -0.015 { dropping += length }
            steepUp = max(steepUp, grade)
            steepDown = min(steepDown, grade)
            flat.append(flat[index - 1] + length * GradeAdjustment.factor(grade))
        }
        uphillMeters = climbing
        downhillMeters = dropping
        steepestClimb = steepUp
        steepestDescent = steepDown
        equivalents = flat
        climbs = ClimbDetector.climbs(samples.map { .init(meters: $0.meters, altitude: $0.altitude) })
    }

    private func value(_ series: [Double], at meters: Double) -> Double {
        guard samples.count > 1 else { return 0 }
        let position = min(Double(samples.count - 1), max(0, meters / total * Double(samples.count - 1)))
        let low = min(samples.count - 2, Int(position))
        return series[low] + (position - Double(low)) * (series[low + 1] - series[low])
    }

    public func altitude(at meters: Double) -> Double { value(altitudes, at: meters) }

    /// Mètres plats demandant le même effort entre deux positions.
    public func equivalent(from start: Double, to end: Double) -> Double {
        max(0, value(equivalents, at: end) - value(equivalents, at: start))
    }

    /// Montée en cours ou suivante.
    public func nextClimb(after meters: Double) -> UpcomingClimb? {
        guard let climb = climbs.first(where: { $0.endMeters > meters + 10 }) else { return nil }
        let inside = meters >= climb.startMeters
        let gain = inside ? max(0, altitude(at: climb.endMeters) - altitude(at: meters)) : climb.gain
        return UpcomingClimb(climb: climb, distance: max(0, climb.startMeters - meters), toSummit: climb.endMeters - meters, remainingGain: gain)
    }

    public struct UpcomingClimb: Sendable {
        public let climb: Climb
        /// Mètres avant le pied, 0 quand la montée a commencé.
        public let distance: Double
        public let toSummit: Double
        public let remainingGain: Double
        public var started: Bool { distance == 0 }
    }
}

// MARK: - Estimations personnelles

/// Temps, énergie et boisson estimés à partir de l'historique du coureur.
public struct CourseNeeds: Sendable {
    /// Rythme habituel et meilleur temps plausible, sur la distance d'effort du parcours.
    public let usualSeconds: Double?
    public let raceSeconds: Double?
    /// Kilocalories actives, d'après la dépense mesurée au kilomètre dans les sorties récentes.
    public let kilocalories: Double?
    public let energyRuns: Int
    public let paceRuns: Int

    public init(meters: Double, equivalentMeters: Double?, runs: [RunningSession], projections: [RaceProjection]) {
        let effort = equivalentMeters ?? meters
        let recent = runs.filter { $0.distanceMeters >= 2_000 && $0.activeDuration > 0 }.prefix(20)
        let paces = recent.compactMap(\.avgPaceSecPerKm)
        paceRuns = paces.count
        usualSeconds = paces.count >= 3 ? RunningMath.median(paces).map { $0 * effort / 1000 } : nil
        raceSeconds = Self.projected(effort, projections)
        let costs = recent.compactMap { run in run.activeEnergyKcal.flatMap { $0 > 0 ? $0 / (run.distanceMeters / 1000) : nil } }
        energyRuns = costs.count
        kilocalories = costs.count >= 3 ? RunningMath.median(costs).map { $0 * effort / 1000 } : nil
    }

    /// Entre deux distances projetées, le temps suit une loi de puissance. Rien hors de 5 à 42,2 km.
    static func projected(_ meters: Double, _ projections: [RaceProjection]) -> Double? {
        let known = projections.sorted { $0.target < $1.target }
        guard let first = known.first, let last = known.last, meters >= first.target * 0.98, meters <= last.target * 1.02 else { return nil }
        if known.count == 1 { return first.realistic * meters / first.target }
        let index = known.indices.dropLast().last { known[$0].target <= meters } ?? 0
        let a = known[index], b = known[index + 1]
        let slope = log(b.realistic / a.realistic) / log(b.target / a.target)
        return a.realistic * pow(meters / a.target, slope)
    }

    /// Repères généraux de l'American College of Sports Medicine : 0,4 à 0,8 L par heure, davantage
    /// quand il fait chaud. Nil sous 45 minutes.
    public static func water(seconds: Double, temperature: Double?) -> ClosedRange<Double>? {
        guard seconds >= 45 * 60 else { return nil }
        let hours = seconds / 3600
        if let temperature, temperature >= 22 { return 0.6 * hours...0.8 * hours }
        if let temperature, temperature <= 10 { return 0.4 * hours...0.5 * hours }
        return 0.4 * hours...0.8 * hours
    }

    /// Glucides par heure : 30 à 60 g au-delà d'une heure, jusqu'à 90 g au-delà de deux heures et demie.
    public static func carbohydrates(seconds: Double) -> ClosedRange<Double>? {
        guard seconds >= 3600 else { return nil }
        let hours = seconds / 3600
        return hours > 2.5 ? 60 * hours...90 * hours : 30 * hours...60 * hours
    }
}

// MARK: - Vent sur le parcours

/// Répartition du parcours selon le côté d'où arrive le vent prévu.
public struct CourseWind: Sendable {
    public let meters: [WindRelativeMath.Side: Double]
    /// Plus longue portion face au vent.
    public let longestHeadwind: ClosedRange<Double>?
    /// Mètres face au vent dans chaque moitié.
    public let headwindHalves: (first: Double, second: Double)

    /// Inverser fait passer davantage de vent de face au début, quand les jambes sont fraîches.
    public var reversalHelps: Bool {
        let total = meters.values.reduce(0, +), back = meters[.back] ?? 0, front = meters[.front] ?? 0
        guard total > 0 else { return false }
        // Une fois inversé, le vent de dos devient un vent de face.
        return front > back * 1.25 && front - back > total * 0.1
            || headwindHalves.second > headwindHalves.first * 1.5 && headwindHalves.second - headwindHalves.first > total * 0.1
    }

    public init?(_ plan: CoursePlan, from degrees: Double) {
        guard plan.pins.count >= 2, degrees.isFinite else { return nil }
        var totals: [WindRelativeMath.Side: Double] = [:]
        var start: Double?, best: ClosedRange<Double>?, halves = (first: 0.0, second: 0.0)
        func close(_ end: Double) {
            if let start, end - start > (best.map { $0.upperBound - $0.lowerBound } ?? 0) { best = start...end }
            start = nil
        }
        // Direction moyenne par tronçon d'environ 60 m : un point GPS isolé ne change pas le cap.
        var cursor = 0
        while cursor < plan.pins.count - 1 {
            var next = cursor + 1
            while next < plan.pins.count - 1, plan.meters[next] - plan.meters[cursor] < 60 { next += 1 }
            let a = plan.pins[cursor], b = plan.pins[next], low = plan.meters[cursor], high = plan.meters[next]
            let heading = WindRelativeMath.initial_bearing_degrees(from_lat: a.latitude, from_lon: a.longitude, to_lat: b.latitude, to_lon: b.longitude)
            if let side = WindRelativeMath.side(wind_from: degrees, runner_heading: heading) {
                totals[side, default: 0] += high - low
                if side == .front {
                    if start == nil { start = low }
                    let middle = plan.total / 2
                    halves.first += max(0, min(high, middle) - low)
                    halves.second += max(0, high - max(low, middle))
                } else { close(low) }
            }
            cursor = next
        }
        close(plan.total)
        meters = totals
        longestHeadwind = best
        headwindHalves = halves
    }
}

// MARK: - Boucles automatiques

public enum LoopPlanner {
    /// Étapes d'une boucle partant du départ vers `heading`. `scale` compense les détours des rues.
    public static func waypoints(from start: CoursePin, meters: Double, heading: Double, scale: Double = 0.78) -> [CoursePin]? {
        guard start.valid, abs(start.latitude) < 80, (500...100_000).contains(meters), heading.isFinite, scale > 0 else { return nil }
        let radius = meters * scale / (2 * .pi)
        let center = offset(start, meters: radius, heading: heading)
        let around = (1...3).map { offset(center, meters: radius, heading: heading + 180 + Double($0) * 90) }
        return [CoursePin(start.latitude, start.longitude)] + around + [CoursePin(start.latitude, start.longitude)]
    }

    static func offset(_ pin: CoursePin, meters: Double, heading: Double) -> CoursePin {
        let angle = heading * .pi / 180, degree = 111_195.0
        return CoursePin(pin.latitude + meters * cos(angle) / degree,
                         pin.longitude + meters * sin(angle) / (degree * cos(pin.latitude * .pi / 180)))
    }

    /// Retire les antennes : aller jusqu'à une étape dans une impasse puis revenir par le même chemin.
    public static func withoutSpurs(_ pins: [CoursePin], tolerance: Double = 3) -> [CoursePin] {
        var result: [CoursePin] = []
        for pin in pins {
            if let last = result.last, last.distance(to: pin) < 0.5 { continue }
            result.append(pin)
            while result.count >= 4, result[result.count - 1].distance(to: result[result.count - 3]) < tolerance {
                result.removeLast(2)
            }
        }
        return result.count >= 3 ? result : pins
    }

    public static func length(_ pins: [CoursePin]) -> Double { zip(pins, pins.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }
}

// MARK: - Partenaire virtuel

/// Écart au partenaire au fil des mètres : dit si le dernier kilomètre a fait gagner ou perdre du temps.
public struct PartnerLog: Sendable {
    private var marks: [(along: Double, lead: Double)] = []
    public init() {}

    public mutating func add(along: Double, lead: Double) {
        guard along.isFinite, lead.isFinite else { return }
        if let last = marks.last {
            // Retour en arrière net : nouvelle séance ou recalage sur le tracé.
            if along < last.along - 200 { marks = [] } else if along < last.along + 5 { return }
        }
        marks.append((along, lead))
        if let first = marks.firstIndex(where: { $0.along >= along - 1_100 }), first > 1 { marks.removeFirst(first - 1) }
    }

    /// Secondes gagnées (positif) ou perdues sur le dernier kilomètre. Nil avant un kilomètre observé.
    public var lastKilometer: Double? {
        guard let last = marks.last, let start = marks.last(where: { $0.along <= last.along - 1_000 }),
              last.along - start.along <= 1_150 else { return nil }
        return last.lead - start.lead
    }
}

/// Effort nécessaire pour tenir l'objectif, relief compris quand il est connu.
public struct PartnerEffort: Sendable {
    public enum Level: String, Sendable {
        case easy = "Rythme actuel suffisant", steady = "Garde ce rythme", more = "Accélère un peu"
        case hard = "Effort nettement plus élevé", unlikely = "Objectif hors de portée à ce rythme"
    }
    /// Allures plates équivalentes, en secondes par kilomètre.
    public let current: Double
    public let required: Double
    public var change: Double { required - current }
    public var level: Level {
        switch current / required {
        case ..<0.98: .easy
        case ..<1.01: .steady
        case ..<1.05: .more
        case ..<1.15: .hard
        default: .unlikely
        }
    }

    public init?(_ plan: CoursePlan, progress: CoursePlan.Progress, elapsed: Double, profile: CourseProfile?) {
        guard progress.along >= 400, progress.remaining >= 100, elapsed > 0 else { return nil }
        let done = profile?.equivalent(from: 0, to: progress.along) ?? progress.along
        let left = profile?.equivalent(from: progress.along, to: plan.total) ?? progress.remaining
        guard done > 0, left > 0 else { return nil }
        current = elapsed * 1000 / done
        let time = plan.duration - elapsed
        // Temps épuisé : une allure immense garde le bon verdict sans division par zéro.
        required = time > 0 ? time * 1000 / left : 1
    }
}

/// Distance et cap à vol d'oiseau vers le point de départ.
public struct WayBack: Sendable {
    public let meters: Double
    public let bearing: Double
    public init?(from position: CoursePin, to start: CoursePin) {
        guard position.valid, start.valid else { return nil }
        meters = position.distance(to: start)
        guard meters >= 20 else { return nil }
        bearing = WindRelativeMath.initial_bearing_degrees(from_lat: position.latitude, from_lon: position.longitude,
                                                           to_lat: start.latitude, to_lon: start.longitude)
    }
}
