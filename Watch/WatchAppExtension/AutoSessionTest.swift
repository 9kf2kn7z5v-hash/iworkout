import SwiftUI
import iWorkoutShared

/// Test automatique du cycle de vie d'une séance sur appareil physique.
/// Activé par l'argument de lancement « --auto-test-session » (comme --demo-screen) :
/// démarre une vraie séance HealthKit, pause, reprise, arrêt, puis écrit un rapport
/// JSON dans Application Support/iWorkout/auto-test-report.json.
/// Sert à valider la correction du crash IW-01-C01 sans interaction manuelle sur la montre.
@MainActor
enum AutoSessionTest {

    /// Nom du marqueur de déclenchement dans Application Support/iWorkout/.
    /// Les arguments de lancement ne sont pas toujours transmis aux apps watchOS
    /// via devicectl : le marqueur fichier reste le chemin fiable (IW-01-C01).
    static let flag_file_name = "run-auto-test.flag"

    /// Vrai si le test automatique est demandé (argument de lancement OU marqueur fichier).
    static var is_requested: Bool {
        if ProcessInfo.processInfo.arguments.contains("--auto-test-session") {
            return true
        }
        return FileManager.default.fileExists(atPath: flag_url().path)
    }

    /// Chemin du marqueur : Application Support/iWorkout/run-auto-test.flag.
    private static func flag_url() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("iWorkout", isDirectory: true)
        return directory.appendingPathComponent(flag_file_name)
    }

    /// Chemin du rapport : Application Support/iWorkout/auto-test-report.json.
    private static func report_url() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("iWorkout", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("auto-test-report.json")
    }

    /// Séquence : démarrage → 10 s → pause 8 s → reprise 8 s → arrêt.
    /// Chaque étape est consignée dans le rapport (état du moteur + métriques réelles).
    static func run(engine: WorkoutEngine) {
        Task { @MainActor in
            var steps: [[String: Any]] = []
            var finalState = ""
            let discards = ProcessInfo.processInfo.arguments.contains("--discard")
            var published: [String] = []
            let publish = engine.on_live_snapshot
            engine.on_live_snapshot = { published.append($0.state); publish?($0) }

            // 1. Démarrage de la séance (autorisation HealthKit incluse).
            let sport = WorkoutSport.allCases.first { ProcessInfo.processInfo.arguments.contains("--" + $0.rawValue) } ?? .run
            await engine.start_session(sport)
            try? await Task.sleep(for: .seconds(10))
            steps.append(step("start", engine: engine))

            // 2. Pause.
            engine.pause_session()
            try? await Task.sleep(for: .seconds(8))
            steps.append(step("pause", engine: engine))

            // 3. Reprise.
            engine.resume_session()
            try? await Task.sleep(for: .seconds(8))
            steps.append(step("resume", engine: engine))

            // 4. Arrêt et finalisation (session HealthKit + persistance locale).
            if discards { await engine.discard_session() } else { await engine.end_session() }
            try? await Task.sleep(for: .seconds(20))
            steps.append(step("end", engine: engine))
            finalState = describe_state(engine.state)

            var report: [String: Any] = [
                "generatedAt": ISO8601DateFormatter().string(from: Date()),
                "finalState": finalState,
                "publishedStates": published,
                "steps": steps
            ]
            if let session = engine.lastCompletedSession {
                report["sessionID"] = session.id.uuidString
                report["activity"] = session.activityTypeName
                report["place"] = session.locationTypeName
                report["distanceMeters"] = session.distanceMeters
                report["energy"] = session.activeEnergyKcal ?? -1
                report["activeDuration"] = session.activeDuration
                report["heartRateSampleCount"] = session.heartRateSamples.count
                report["gpsPointCount"] = session.gpsPoints.count
                report["healthRoutePointCount"] = await HealthRouteWriter.shared.saved_points(session)
                if let uuid = session.healthKitUUID.flatMap(UUID.init(uuidString:)) {
                    let running = await HealthKitWorkoutService.running_samples(of: uuid)
                    report["runningSampleCount"] = running.linked
                    report["runningSamplesBeforeStart"] = running.beforeStart
                }
                if ProcessInfo.processInfo.arguments.contains("--delete-after"), let copy = session.healthKitUUID.flatMap(UUID.init(uuidString:)) {
                    let deleter = HealthSessionDeleter.shared
                    report["healthBeforeDeletion"] = await deleter.present([copy]).count
                    report["healthDeletion"] = "\(await deleter.erase([copy])[copy] ?? .failed)"
                    report["healthAfterDeletion"] = await deleter.present([copy]).count
                    report["pendingAfterDeletion"] = PendingHealthDeletions().ids.count
                }
                report["isInterrupted"] = session.isInterrupted
                report["completedAtPresent"] = session.completedAt != nil
            }
            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]) {
                try? data.write(to: report_url(), options: .atomic)
                print(String(data: data, encoding: .utf8) ?? "{}")
            }
            // Le marqueur est consommé : un seul auto-test par pose de marqueur.
            try? FileManager.default.removeItem(at: flag_url())
        }
    }

    /// Instantané d'une étape : état du moteur + métriques réellement acquises.
    private static func step(_ name: String, engine: WorkoutEngine) -> [String: Any] {
        var entry: [String: Any] = [
            "step": name,
            "state": describe_state(engine.state),
            "elapsedActiveSeconds": engine.liveMetrics.elapsedActiveSeconds,
            "heartRateBpm": engine.liveMetrics.heartRateBpm ?? NSNull(),
            "distanceMeters": engine.liveMetrics.distanceMeters
        ]
        if case .error(let message) = engine.state {
            entry["errorMessage"] = message
        }
        return entry
    }

    /// Nom lisible de l'état du moteur (pour le rapport).
    private static func describe_state(_ state: WorkoutState) -> String {
        switch state {
        case .idle:
            return "idle"
        case .preparing:
            return "preparing"
        case .running:
            return "running"
        case .paused:
            return "paused"
        case .resuming:
            return "resuming"
        case .ending:
            return "ending"
        case .completed:
            return "completed"
        case .interrupted:
            return "interrupted"
        case .error:
            return "error"
        }
    }
}
