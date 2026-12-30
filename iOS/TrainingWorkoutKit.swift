import HealthKit
import SwiftUI
import WorkoutKit
import iWorkoutShared

enum TrainingWorkoutKit {
    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// Une séance aplatie garde les séparations entre séries et n'ajoute pas
    /// de récupération après la dernière répétition.
    static func plan(_ program: TrainingProgram, zones: HeartRateZones, id: UUID) throws -> WorkoutPlan {
        var steps = try program.expanded(zones: zones)
        let activity: HKWorkoutActivityType = switch program.activity {
        case .run, .treadmill: .running
        case .walk: .walking
        case .strength: .traditionalStrengthTraining
        }
        let location: HKWorkoutSessionLocationType = program.activity.isOutdoor ? .outdoor : .indoor
        let sport = program.activity.title.lowercased()
        guard CustomWorkout.supportsActivity(activity) else {
            throw Problem(tr("Exercice n’accepte pas de programme de ce type · \(sport). Envoie-le à iWorkout sur la montre."))
        }
        func step(_ block: TrainingBlock) throws -> WorkoutStep {
            let goal: WorkoutGoal
            switch block.goal {
            case .time: goal = .time(block.value, .seconds)
            case .meters: goal = .distance(block.value, .meters)
            case .calories: goal = .energy(block.value, .kilocalories)
            case .open: goal = .open
            case .ascent: throw Problem(tr("Exercice ne gère pas le D+. Remplace-le par une validation manuelle pour envoyer le plan."))
            }
            guard CustomWorkout.supportsGoal(goal, activity: activity, location: location) else {
                throw Problem(tr("Objectif incompatible avec Exercice (\(sport)) · \(block.goalText)."))
            }
            var alert: (any WorkoutAlert)?
            if let range = block.envelope(zones) {
                switch block.target {
                case .none: break
                case .heart, .heartZone: alert = HeartRateRangeAlert.heartRate(range)
                case .speed: alert = SpeedRangeAlert.speed(range, unit: .kilometersPerHour)
                case .pace:
                    let speeds = (1000 / range.upperBound)...(1000 / range.lowerBound)
                    alert = SpeedRangeAlert.speed(speeds, unit: .metersPerSecond)
                case .cadence: alert = CadenceRangeAlert.cadence(range)
                case .watts, .powerZone: alert = PowerRangeAlert.power(range, unit: .watts)
                }
            }
            if let alert, !CustomWorkout.supportsAlert(alert, activity: activity, location: location) {
                throw Problem(tr("Alerte incompatible avec Exercice (\(sport)) · \(block.targetText)."))
            }
            if #available(iOS 18, *) {
                return WorkoutStep(goal: goal, alert: alert, displayName: block.title)
            }
            return WorkoutStep(goal: goal, alert: alert)
        }

        var warmup: WorkoutStep?, cooldown: WorkoutStep?
        if steps.count > 1, steps.first?.role == .warmup { warmup = try step(steps.removeFirst()) }
        if steps.count > 1, steps.last?.role == .cooldown { cooldown = try step(steps.removeLast()) }
        let intervals = try steps.map {
            IntervalStep($0.role.recovery || $0.role == .stretch ? .recovery : .work, step: try step($0))
        }
        let workout = CustomWorkout(activity: activity, location: location, displayName: program.name,
            warmup: warmup, blocks: [IntervalBlock(steps: intervals)], cooldown: cooldown)
        return WorkoutPlan(.custom(workout), id: id)
    }

    private static func scheduler() async throws -> WorkoutScheduler {
        guard WorkoutScheduler.isSupported else {
            throw Problem(tr("La synchronisation nécessite une Apple Watch compatible jumelée à cet iPhone."))
        }
        let scheduler = WorkoutScheduler.shared
        guard await scheduler.requestAuthorization() == .authorized else {
            throw Problem(tr("Accès à Exercice refusé. Vérifie les autorisations dans les réglages de la montre."))
        }
        return scheduler
    }

    static func send(_ event: TrainingEvent) async throws {
        let workout = try plan(event.program, zones: event.zones, id: event.id)
        let scheduler = try await scheduler()
        let current = await scheduler.scheduledWorkouts
        if current.contains(where: { $0.plan.id == event.id }) { return }
        guard current.count < WorkoutScheduler.maxAllowedScheduledWorkoutCount else {
            throw Problem(tr("Le calendrier de la montre est plein. Le programme reste sur l’iPhone."))
        }
        let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: event.date)
        await scheduler.schedule(workout, at: date)
        guard await scheduler.scheduledWorkouts.contains(where: { $0.plan.id == event.id }) else {
            throw Problem(tr("Exercice n’a pas confirmé la programmation. Réessaie depuis le calendrier local."))
        }
    }

    static func remove(_ event: TrainingEvent) async throws {
        let scheduler = try await scheduler()
        if let match = await scheduler.scheduledWorkouts.first(where: { $0.plan.id == event.id }) {
            await scheduler.remove(match.plan, at: match.date)
            if await scheduler.scheduledWorkouts.contains(where: { $0.plan.id == event.id }) {
                throw Problem(tr("Le retrait dans Exercice n’a pas été confirmé."))
            }
        }
    }
}

struct TrainingWatchPreview: View {
    let program: TrainingProgram
    let zones: HeartRateZones
    @State private var presenting = false

    @ViewBuilder var body: some View {
        if WorkoutScheduler.isSupported {
            switch Result(catching: { try TrainingWorkoutKit.plan(program, zones: zones, id: program.id) }) {
            case .success(let workout):
                Button(tr("Aperçu dans Exercice"), systemImage: "applewatch") { presenting = true }
                    .workoutPreview(workout, isPresented: $presenting)
            case .failure(let issue):
                Text(issue.localizedDescription).font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        } else {
            Label(tr("Associe une Apple Watch compatible pour utiliser Exercice."), systemImage: "applewatch.slash")
                .font(.footnote).foregroundStyle(IWTheme.textSecondary)
        }
    }
}
