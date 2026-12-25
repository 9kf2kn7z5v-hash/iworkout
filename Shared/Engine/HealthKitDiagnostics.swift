import Foundation
import HealthKit
import CoreLocation

/// Diagnostic des autorisations et requêtes HealthKit sur appareil.
/// Activé par l'argument de lancement « --healthkit-diag » (comme --demo-screen) :
/// produit un rapport JSON dans Application Support/iWorkout/ et l'affiche sur stdout.
/// Sert à prouver l'état réel des autorisations et le contenu effectif des requêtes
/// (un résultat vide ne prouve pas à lui seul un refus d'autorisation — IW-01-C01).
public enum HealthKitDiagnostics {

    /// Nom du marqueur de déclenchement dans Application Support/iWorkout/.
    /// Les arguments de lancement ne sont pas toujours transmis aux apps watchOS
    /// via devicectl : le marqueur fichier reste le chemin fiable (IW-01-C01).
    public static let flag_file_name = "run-healthkit-diag.flag"

    /// Vrai si le diagnostic est demandé (argument de lancement OU marqueur fichier).
    public static var is_requested: Bool {
        if ProcessInfo.processInfo.arguments.contains("--healthkit-diag") {
            return true
        }
        return FileManager.default.fileExists(atPath: flag_url().path)
    }

    /// Chemin du marqueur : Application Support/iWorkout/run-healthkit-diag.flag.
    private static func flag_url() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("iWorkout", isDirectory: true)
        return directory.appendingPathComponent(flag_file_name)
    }

    /// Chemin du rapport : Application Support/iWorkout/diagnostics-healthkit.json.
    public static func report_url() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("iWorkout", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("diagnostics-healthkit.json")
    }

    /// Nom lisible d'un statut d'autorisation HealthKit (valeurs brutes de la doc Apple).
    private static func status_name(_ status: HKAuthorizationStatus) -> String {
        switch status.rawValue {
        case 0:
            return "notDetermined"
        case 1:
            return "denied"
        case 2:
            return "unavailable"
        case 3:
            return "authorized"
        default:
            return "unknown(\(status.rawValue))"
        }
    }

    /// Vrai si l'activité provient d'une autre source que iWorkout (même règle que le lecteur).
    private static func is_foreign(workout: HKWorkout, mainBundleID: String) -> Bool {
        let watchBundleID = mainBundleID + ".watchapp"
        let source = workout.sourceRevision.source
        let bundleID = source.bundleIdentifier
        let name = source.name.lowercased()
        if bundleID == mainBundleID || bundleID == watchBundleID || name == "iworkout" {
            return false
        }
        return true
    }

    /// Exécute le diagnostic ; renvoie le rapport encodé (nil si HealthKit indisponible).
    public static func run_diagnostics() async -> Data? {
        var report: [String: Any] = [:]
        #if os(watchOS)
        report["platform"] = "watchos"
        #else
        report["platform"] = "ios"
        #endif
        report["generatedAt"] = ISO8601DateFormatter().string(from: Date())
        report["bundleID"] = Bundle.main.bundleIdentifier ?? ""
        let store = HKHealthStore()
        report["healthKitAvailable"] = HKHealthStore.isHealthDataAvailable()

        // Statuts d'autorisation réels : chaque type lu + l'écriture des séances.
        var statuses: [String: String] = [:]
        for objectType in HealthKitAuthorization.read_types() {
            statuses[objectType.identifier + ".read"] = status_name(store.authorizationStatus(for: objectType))
        }
        statuses["workout.write"] = status_name(store.authorizationStatus(for: HKQuantityType.workoutType()))
        report["authorizationStatuses"] = statuses

        // Requête workouts réelle (mêmes paramètres que le lecteur : 30 j, 60 max).
        let start = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        var workoutsResult: [String: Any] = [:]
        do {
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [HKSamplePredicate.workout(nil)],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                limit: 60
            )
            let workouts = try await descriptor.result(for: store)
            var inWindow: [HKWorkout] = []
            for workout in workouts {
                if workout.startDate >= start {
                    inWindow.append(workout)
                }
            }
            let mainBundleID = Bundle.main.bundleIdentifier ?? ""
            var foreignCount = 0
            var samples: [[String: Any]] = []
            for workout in inWindow {
                if is_foreign(workout: workout, mainBundleID: mainBundleID) {
                    foreignCount += 1
                }
                if samples.count < 5 {
                    samples.append([
                        "uuid": workout.uuid.uuidString,
                        "sourceName": workout.sourceRevision.source.name,
                        "sourceBundleID": workout.sourceRevision.source.bundleIdentifier,
                        "startDate": ISO8601DateFormatter().string(from: workout.startDate),
                        "durationSeconds": workout.duration
                    ])
                }
            }
            workoutsResult["totalReturned"] = workouts.count
            workoutsResult["inWindow30Days"] = inWindow.count
            workoutsResult["foreignCount"] = foreignCount
            workoutsResult["firstFive"] = samples
        } catch {
            workoutsResult["error"] = error.localizedDescription
        }
        report["workoutsQuery"] = workoutsResult

        #if os(iOS)
        report["rings"] = await rings(store)
        #endif

        // Autorisation localisation (CoreLocation).
        let locationManager = CLLocationManager()
        report["locationAuthorizationStatus"] = String(describing: locationManager.authorizationStatus)

        var encoded: Data?
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]) {
            try? data.write(to: report_url(), options: .atomic)
            print(String(data: data, encoding: .utf8) ?? "{}")
            encoded = data
        }
        // Le marqueur est consommé : un seul diagnostic par pose de marqueur.
        try? FileManager.default.removeItem(at: flag_url())
        return encoded
    }

    #if os(iOS)
    /// Résumé d'activité : demande d'accès, puis lecture du jour et des sept derniers jours.
    private static func rings(_ store: HKHealthStore) async -> [String: Any] {
        var result: [String: Any] = [:]
        let type = HKObjectType.activitySummaryType(), calendar = Calendar.current, now = Date()
        result["requestStatus"] = (try? await store.statusForAuthorizationRequest(toShare: [], read: [type])).map { $0 == .shouldRequest ? "shouldRequest" : $0 == .unnecessary ? "unnecessary" : "unknown" } ?? "error"
        func day(_ date: Date) -> DateComponents {
            var value = calendar.dateComponents([.era, .year, .month, .day], from: date)
            value.calendar = calendar
            return value
        }
        let queries = ["today": HKQuery.predicateForActivitySummary(with: day(now)),
                       "week": HKQuery.predicate(forActivitySummariesBetweenStart: day(now.addingTimeInterval(-7 * 86_400)), end: day(now))]
        for (name, predicate) in queries {
            do {
                let found = try await HKActivitySummaryQueryDescriptor(predicate: predicate).result(for: store)
                result[name] = found.map { "mode \($0.activityMoveMode.rawValue), \($0.activeEnergyBurned) / \($0.activeEnergyBurnedGoal), \($0.appleExerciseTime), \($0.appleStandHours)" }
            } catch { result[name] = String(describing: error) }
        }
        return result
    }
    #endif
}
