import Foundation
import HealthKit
import iWorkoutShared

/// Décrit ce que Santé contient réellement pour les courses et les marches récentes, toutes sources confondues.
/// Lecture seule. Sert à comparer une séance iWorkout à une séance de l'app Exercice.
/// Activé par « --workout-comparison » ; le rapport reste sur l'iPhone.
enum WorkoutComparison {
    static var is_requested: Bool { ProcessInfo.processInfo.arguments.contains("--workout-comparison") }

    static var report_url: URL {
        HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-workouts.json")
    }

    static func run() async {
        let store = HKHealthStore()
        var report: [[String: Any]] = []
        /// Écrit après chaque séance : un arrêt en cours de route laisse un rapport utilisable.
        func save(_ note: String) {
            let content: [String: Any] = ["note": note, "workouts": report]
            guard JSONSerialization.isValidJSONObject(content),
                  let data = try? JSONSerialization.data(withJSONObject: content, options: [.prettyPrinted, .sortedKeys]) else { return }
            try? data.write(to: report_url, options: .atomic)
        }
        save("début")
        for activity in [HKWorkoutActivityType.running, .walking] {
            let found: [HKWorkout]
            do {
                found = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForWorkouts(with: activity))],
                                                          sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 60).result(for: store)
            } catch { save("lecture impossible : \(error)"); continue }
            save("\(found.count) séances trouvées")
            // Trois séances par source : assez pour comparer sans lire tout l'historique.
            let sources = Dictionary(grouping: found) { $0.sourceRevision.source.bundleIdentifier }
            for name in sources.keys.sorted() {
                for workout in (sources[name] ?? []).prefix(3) {
                    report.append(await describe(workout, store))
                    save("en cours")
                }
            }
        }
        save("terminé")
    }

    private static func describe(_ workout: HKWorkout, _ store: HKHealthStore) async -> [String: Any] {
        func offset(_ date: Date?) -> Double { date.map { $0.timeIntervalSince(workout.startDate) } ?? -1e9 }
        func text(_ metadata: [String: Any]?) -> [String: String] { (metadata ?? [:]).mapValues { String(describing: $0) } }
        func events(_ list: [HKWorkoutEvent]?) -> [String] {
            (list ?? []).map { "\($0.type.rawValue) \(offset($0.dateInterval.start)) +\($0.dateInterval.duration) \(text($0.metadata))" }
        }
        var result: [String: Any] = [
            "uuid": workout.uuid.uuidString, "activity": workout.workoutActivityType == .running ? "course" : "marche",
            "source": workout.sourceRevision.source.bundleIdentifier, "version": workout.sourceRevision.version ?? "",
            "product": workout.sourceRevision.productType ?? "", "device": workout.device.map { String(describing: $0) } ?? "aucun",
            "start": ISO8601DateFormatter().string(from: workout.startDate), "elapsed": offset(workout.endDate), "duration": workout.duration,
            "metadata": text(workout.metadata), "events": events(workout.workoutEvents)
        ]
        result["statistics"] = workout.allStatistics.map { type, value -> String in
            let quantity = value.sumQuantity() ?? value.averageQuantity()
            return "\(type.identifier): \(quantity.map { String(describing: $0) } ?? "vide")"
        }.sorted()
        result["activities"] = workout.workoutActivities.map { activity -> [String: Any] in
            ["type": activity.workoutConfiguration.activityType.rawValue, "location": activity.workoutConfiguration.locationType.rawValue,
             "start": offset(activity.startDate), "end": offset(activity.endDate), "duration": activity.duration,
             "metadata": text(activity.metadata), "events": events(activity.workoutEvents).count, "statistics": activity.allStatistics.count]
        }
        var series: [String: Any] = [:]
        for type in HealthKitAuthorization.read_types().compactMap({ $0 as? HKQuantityType }) {
            let linked = await samples(type, HKQuery.predicateForObjects(from: workout), store)
            let around = await samples(type, HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate), store)
            guard !linked.isEmpty || !around.isEmpty else { continue }
            let durations = linked.map { $0.endDate.timeIntervalSince($0.startDate) }
            let pairs = Array(zip(linked, linked.dropFirst()))
            var entry: [String: Any] = [:]
            entry["linked"] = linked.count
            entry["inInterval"] = around.count
            entry["first"] = offset(linked.first?.startDate)
            entry["last"] = offset(linked.last?.endDate)
            entry["before"] = linked.filter { $0.startDate < workout.startDate }.count
            entry["after"] = linked.filter { $0.endDate > workout.endDate }.count
            entry["minDuration"] = durations.min() ?? -1
            entry["maxDuration"] = durations.max() ?? -1
            entry["values"] = linked.reduce(0) { $0 + $1.count }
            entry["maxValues"] = linked.map(\.count).max() ?? 0
            entry["overlaps"] = pairs.filter { $0.0.endDate > $0.1.startDate }.count
            entry["sameStart"] = pairs.filter { $0.0.startDate == $0.1.startDate }.count
            entry["sources"] = Array(Set(linked.map { $0.sourceRevision.source.bundleIdentifier }))
            entry["sample"] = linked.first.map { String(describing: $0) } ?? ""
            series[type.identifier] = entry
        }
        result["series"] = series
        let routes = (try? await HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: []).result(for: store)) ?? []
        result["routes"] = routes.map { ["points": $0.count, "start": offset($0.startDate), "end": offset($0.endDate), "metadata": text($0.metadata),
                                         "source": $0.sourceRevision.source.bundleIdentifier] as [String: Any] }
        return result
    }

    private static func samples(_ type: HKQuantityType, _ predicate: NSPredicate, _ store: HKHealthStore) async -> [HKQuantitySample] {
        (try? await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)) ?? []
    }
}
