import HealthKit
import SwiftUI
import WatchKit
import iWorkoutShared

/// Les anneaux d'Apple, dessinés par watchOS, à partir du résumé du jour dans Santé.
struct ActivityRingsPage: View {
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
                        goal("Bouger", time ? summary.appleMoveTime : summary.activeEnergyBurned,
                             time ? summary.appleMoveTimeGoal : summary.activeEnergyBurnedGoal,
                             time ? .minute() : .kilocalorie(), time ? "min" : "kcal", Color(red: 0.98, green: 0.15, blue: 0.36))
                        goal("Exercice", summary.appleExerciseTime, summary.exerciseTimeGoal ?? summary.appleExerciseTimeGoal,
                             .minute(), "min", Color(red: 0.65, green: 1, blue: 0))
                        goal("Debout", summary.appleStandHours, summary.standHoursGoal ?? summary.appleStandHoursGoal,
                             .count(), "h", Color(red: 0, green: 0.93, blue: 0.93))
                    }
                } else if reader.searched {
                    Text("Aucun résumé d’activité aujourd’hui. Vérifie l’accès « Activité » dans Santé.")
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
        .accessibilityLabel("\(name) : \(value) sur \(aim) \(text)")
    }
}

/// Résumé d'activité du jour, tenu à jour par Santé et partagé par les deux cadrans.
@MainActor
@Observable
final class ActivitySummaryReader {
    private(set) var summary: HKActivitySummary?
    private(set) var searched = false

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

struct ActivityRing: WKInterfaceObjectRepresentable {
    let summary: HKActivitySummary?
    func makeWKInterfaceObject(context: Context) -> WKInterfaceActivityRing { WKInterfaceActivityRing() }
    func updateWKInterfaceObject(_ ring: WKInterfaceActivityRing, context: Context) {
        ring.setActivitySummary(summary, animated: true)
    }
}
