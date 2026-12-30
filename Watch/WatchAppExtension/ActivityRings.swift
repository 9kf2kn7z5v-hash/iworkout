import HealthKit
import SwiftUI
import WatchKit
import iWorkoutShared

/// Les anneaux d'Apple, dessinés par watchOS, à partir du résumé du jour dans Santé.
struct ActivityRingsPage: View {
    static let move = Color(red: 0.98, green: 0.15, blue: 0.36)
    static let exercise = Color(red: 0.65, green: 1, blue: 0)
    static let stand = Color(red: 0, green: 0.93, blue: 0.93)
    let reader: ActivitySummaryReader

    var body: some View {
        let summary = reader.summary
        GeometryReader { area in
            VStack(spacing: 4) {
                ActivityRing(summary: summary)
                    .frame(width: area.size.height * 0.68, height: area.size.height * 0.68)
                    .accessibilityHidden(true)
                if let summary {
                    HStack(alignment: .top, spacing: 2) {
                        let time = summary.activityMoveMode == .appleMoveTime
                        goal(tr("Bouger"), time ? summary.appleMoveTime : summary.activeEnergyBurned,
                             time ? summary.appleMoveTimeGoal : summary.activeEnergyBurnedGoal,
                             time ? .minute() : .kilocalorie(), time ? "min" : "kcal", Self.move)
                        goal(tr("Exercice"), summary.appleExerciseTime, summary.exerciseTimeGoal ?? summary.appleExerciseTimeGoal,
                             .minute(), "min", Self.exercise)
                        goal(tr("Debout"), summary.appleStandHours, summary.standHoursGoal ?? summary.appleStandHoursGoal,
                             .count(), "h", Self.stand)
                    }
                } else if reader.searched {
                    Text(tr("Aucun résumé d’activité aujourd’hui. Vérifie l’accès « Activité » dans Santé."))
                        .font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            }
            .frame(width: area.size.width, height: area.size.height)
        }
    }

    private func goal(_ name: String, _ done: HKQuantity, _ target: HKQuantity, _ unit: HKUnit, _ text: String, _ color: Color) -> some View {
        let value = Int(done.doubleValue(for: unit)), aim = Int(target.doubleValue(for: unit))
        return VStack(spacing: 0) {
            Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            Text("\(value)/\(aim)").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
            Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
        }
        .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(grouped: "\(name) : \(value) sur \(aim) \(text)"))
    }
}

/// Résumé d'activité du jour, tenu à jour par Santé et partagé par les deux cadrans.
@MainActor
@Observable
final class ActivitySummaryReader {
    private(set) var summary: HKActivitySummary?
    private(set) var searched = false

    /// Anneau Bouger du jour, en calories, ou en minutes si c'est l'objectif choisi.
    var move: (done: Double, goal: Double)? {
        guard let summary else { return nil }
        let time = summary.activityMoveMode == .appleMoveTime, unit: HKUnit = time ? .minute() : .kilocalorie()
        let goal = (time ? summary.appleMoveTimeGoal : summary.activeEnergyBurnedGoal).doubleValue(for: unit)
        return goal > 0 ? ((time ? summary.appleMoveTime : summary.activeEnergyBurned).doubleValue(for: unit), goal) : nil
    }

    /// Suit le résumé du jour : HealthKit renvoie une valeur à chaque progression.
    func follow() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--watch-preview") {
            let sample = HKActivitySummary()
            sample.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 412)
            sample.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 600)
            sample.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 34)
            sample.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
            sample.appleStandHours = HKQuantity(unit: .count(), doubleValue: 7)
            sample.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)
            summary = sample
            return
        }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else { searched = true; return }
        var day = Calendar.current.dateComponents([.era, .year, .month, .day], from: Date())
        day.calendar = .current
        let query = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: day))
        do {
            for try await result in query.results(for: HKHealthStore()) {
                summary = result.last
                searched = true
            }
        } catch { searched = true }
    }
}

/// Anneau rouge seul, puis « 412/600 (68 %) », à la taille d'une ligne de mesure.
struct MoveRingLine: View {
    let move: (done: Double, goal: Double)?
    let size: CGFloat

    var body: some View {
        let part = move.map { $0.done / $0.goal } ?? 0, percent = Int((part * 100).rounded(.down))
        HStack(alignment: .center, spacing: size * 0.2) {
            ZStack {
                Circle().stroke(ActivityRingsPage.move.opacity(0.28), lineWidth: size * 0.15)
                Circle().trim(from: 0, to: min(1, part)).rotation(.degrees(-90))
                    .stroke(ActivityRingsPage.move, style: StrokeStyle(lineWidth: size * 0.15, lineCap: .round))
            }
            .padding(size * 0.075).frame(width: size * 0.72, height: size * 0.72)
            HStack(alignment: .firstTextBaseline, spacing: size * 0.14) {
                Text(move.map { "\(Int($0.done))/\(Int($0.goal))" } ?? "--/--").font(.system(size: size * 0.86, weight: .medium, design: .rounded))
                if move != nil { Text("(\(percent) %)").font(.system(size: size * 0.5, weight: .medium, design: .rounded)) }
            }
            .monospacedDigit().foregroundStyle(ActivityRingsPage.move).lineLimit(1).fixedSize()
        }
        .animation(.smooth, value: part)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(move.map { tr("Anneau Bouger, \(Int($0.done)) sur \(Int($0.goal)), \(percent) pour cent") } ?? tr("Anneau Bouger indisponible"))
    }
}

/// Les trois anneaux natifs et, à leur droite, « fait/objectif » pour chacun, dans sa couleur.
struct ActivityRingsRow: View {
    let summary: HKActivitySummary?

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.height, area.size.width * 0.5), size = side * 0.27
            HStack(spacing: side * 0.12) {
                ActivityRing(summary: summary).frame(width: side, height: side).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: side * 0.02) {
                    let time = summary?.activityMoveMode == .appleMoveTime
                    value(tr("Bouger"), time ? summary?.appleMoveTime : summary?.activeEnergyBurned,
                          time ? summary?.appleMoveTimeGoal : summary?.activeEnergyBurnedGoal, time ? .minute() : .kilocalorie(), ActivityRingsPage.move, size)
                    value(tr("Exercice"), summary?.appleExerciseTime, summary?.exerciseTimeGoal ?? summary?.appleExerciseTimeGoal, .minute(), ActivityRingsPage.exercise, size)
                    value(tr("Debout"), summary?.appleStandHours, summary?.standHoursGoal ?? summary?.appleStandHoursGoal, .count(), ActivityRingsPage.stand, size)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func value(_ name: String, _ done: HKQuantity?, _ goal: HKQuantity?, _ unit: HKUnit, _ color: Color, _ size: CGFloat) -> some View {
        let text = done.flatMap { done in goal.map { "\(Int(done.doubleValue(for: unit)))/\(Int($0.doubleValue(for: unit)))" } }
        return Text(text ?? "--/--").font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel(text.map { "\(name) : \($0.replacingOccurrences(of: "/", with: " sur "))" } ?? tr("\(name) indisponible"))
    }
}

struct ActivityRing: WKInterfaceObjectRepresentable {
    let summary: HKActivitySummary?
    func makeWKInterfaceObject(context: Context) -> WKInterfaceActivityRing { WKInterfaceActivityRing() }
    func updateWKInterfaceObject(_ ring: WKInterfaceActivityRing, context: Context) {
        ring.setActivitySummary(summary, animated: true)
    }
}
