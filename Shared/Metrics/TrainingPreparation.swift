import Foundation

/// Objectif choisi par le coureur, sans prédiction implicite du chrono réalisable.
public struct TrainingRaceGoal: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var meters: Double
    public var seconds: Double
    public var date: Date
    public var daysPerWeek: Int
    public var pace: Double { seconds * 1000 / meters }

    public init(name: String, meters: Double, seconds: Double, date: Date, daysPerWeek: Int = 3) {
        self.name = name
        self.meters = meters
        self.seconds = seconds
        self.date = date
        self.daysPerWeek = daysPerWeek
    }
}

public enum TrainingPreparation {
    public struct Proposal: Sendable {
        public let events: [TrainingEvent]
        public let recentCount: Int
        public let weeklySeconds: Double
        public let notice: String
    }

    /// Générateur de calendrier, non prédictif. Le volume prévu hors course
    /// n'excède ni la semaine passée ni la médiane des quatre semaines révolues.
    public static func propose(goal: TrainingRaceGoal, runs: [RunningSession], otherEvents: [TrainingEvent],
                               zones: HeartRateZones, now: Date, calendar: Calendar = .current) -> Proposal? {
        guard goal.date > now, (100...100_000).contains(goal.meters), (65...3595).contains(goal.pace),
              !goal.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...3).contains(goal.daysPerWeek) else { return nil }
        let today = calendar.startOfDay(for: now)
        let race = calendar.startOfDay(for: goal.date)
        func dayOffset(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        }

        let recent = runs.filter { run in
            (-28 ... -1).contains(dayOffset(run.startDate)) && run.activeDuration >= 60 && run.activeDuration.isFinite &&
            run.distanceMeters >= 100 && (60...3600).contains(run.avgPaceSecPerKm ?? 0) && !run.isInterrupted
        }
        var totals = Array(repeating: 0.0, count: 4)
        for run in recent { totals[(-dayOffset(run.startDate) - 1) / 7] += run.activeDuration }
        let recentVolume = min(RunningMath.median(totals) ?? 0, totals[0])
        let typical = RunningMath.median(recent.map(\.activeDuration)) ?? 0
        let referencePace = RunningMath.median(recent.compactMap(\.avgPaceSecPerKm)) ?? goal.pace
        let slots = min(goal.daysPerWeek, recent.count / 4)
        let budget = min(typical, recentVolume / Double(max(1, slots)), 5400)
        let raceBlock = TrainingBlock(.work, .meters, goal.meters, name: tr("Objectif"), target: .pace,
                                      lower: goal.pace - 5, upper: goal.pace + 5)
        var events: [TrainingEvent] = []
        func add(_ date: Date, _ name: String, _ steps: [TrainingBlock]) {
            let program = TrainingProgram(name: name, blocks: steps, easyPace: referencePace.rounded())
            var event = TrainingEvent(date: date, program: program, zones: zones)
            event.raceGoalID = goal.id
            events.append(event)
        }
        let occupied = otherEvents.map { dayOffset($0.date) }
        let raceBusy = occupied.contains(dayOffset(race))
        if !raceBusy { add(goal.date, goal.name, [raceBlock]) }
        func proposal(_ note: String) -> Proposal {
            Proposal(events: events.sorted { $0.date < $1.date }, recentCount: recent.count,
                     weeklySeconds: recentVolume,
                     notice: note + (raceBusy ? tr(" Jour de course déjà occupé, aucune seconde séance ajoutée.") : ""))
        }
        guard slots > 0, budget >= 900, totals.filter({ $0 > 0 }).count >= 3 else {
            return proposal(tr("Historique insuffisant pour proposer des séances. Seul l’objectif choisi est conservé."))
        }
        let evidence = recent.contains { ($0.avgPaceSecPerKm ?? .infinity) <= goal.pace + 5 && $0.activeDuration >= 1200 }
        let offsets = slots == 3 ? [2, 4, 6] : slots == 2 ? [3, 6] : [4]
        for week in 0..<12 {
            for (index, offset) in offsets.enumerated() {
                let distanceInDays = week * 7 + offset
                guard let date = calendar.date(byAdding: .day, value: -distanceInDays, to: goal.date),
                      dayOffset(date) > 0, !occupied.contains(where: { abs($0 - dayOffset(date)) < 2 }),
                      !runs.contains(where: { abs(dayOffset($0.startDate) - dayOffset(date)) < 2 }) else { continue }
                let duration = floor(budget * (week == 0 ? 0.6 : 1))
                if week > 0 && index == 0 && evidence && duration >= 1800 {
                    let reps = goal.meters >= 15_000 ? 3 : 4
                    let effortTime = goal.meters >= 15_000 ? 180.0 : 90
                    let step = TrainingBlock(.work, .time, effortTime, target: .pace,
                                             lower: goal.pace - 5, upper: goal.pace + 5)
                    let group = TrainingBlock(.group, children: [step], iterations: reps, recoverySeconds: 90)
                    let work = Double(reps) * effortTime + Double(reps - 1) * 90
                    add(date, tr("Rappel d’allure · \(goal.name)"),
                        [.init(.warmup, .time, 600), group, .init(.cooldown, .time, duration - work - 600)])
                } else {
                    add(date, tr("Sortie facile · \(goal.name)"), [.init(.free, .time, duration, name: tr("Allure confortable"))])
                }
            }
        }
        return proposal(evidence ? tr("Rappels d’allure possibles si le créneau atteint 30 min. La cible a déjà été observée sur une sortie d’au moins 20 min.")
                                 : tr("Aucune sortie récente de 20 min à cette allure. Seules des sorties faciles sont proposées avant la compétition."))
    }
}
