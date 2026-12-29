import Foundation
import iWorkoutShared

/// Mesure la préparation de l'historique sur l'iPhone, selon le nombre de séances traitées en même temps.
/// Lecture seule : aucune empreinte n'est conservée. Activé par « --history-benchmark ».
@MainActor
enum HistoryBenchmark {
    static var is_requested: Bool { ProcessInfo.processInfo.arguments.contains("--history-benchmark") }

    /// Retient la préparation normale pendant les mesures.
    static var holds = is_requested

    static func run(_ model: PhoneAppModel) async {
        var report: [String: Any] = ["cores": ProcessInfo.processInfo.activeProcessorCount]
        func save(_ note: String) {
            report["note"] = note
            report["thermal"] = ProcessInfo.processInfo.thermalState.rawValue
            guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
            try? data.write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-history.json"), options: .atomic)
        }
        save("attente du catalogue")
        while !model.statistics_catalog_loaded { try? await Task.sleep(for: .milliseconds(300)) }
        let source = (model.statistics_sessions + model.other_activities).filter { $0.dataSource == "healthkit-summary" }.sorted { $0.startDate > $1.startDate }
        report["catalog"] = source.count
        let reader = HealthKitActivityReader()
        if ProcessInfo.processInfo.arguments.contains("--costs") {
            for (name, from) in [("récentes", 0), ("anciennes", source.count / 2)] {
                report[name] = await reader.batch_costs(source.dropFirst(from).prefix(20).map(\.id))
                save("coûts")
            }
            report["pending"] = model.digests.total
            save("terminé")
            return
        }
        // Tranches voisines de l'historique, jamais lues deux fois : une séance à la fois, puis par lots.
        let trials: [(name: String, size: Int, width: Int)] = [("une par une", 1, 6), ("lots de 10 ×3", 10, 3), ("lots de 20 ×3", 20, 3), ("lots de 40 ×2", 40, 2), ("lots de 20 ×5", 20, 5)]
        func span(_ item: RunningSession) -> DateInterval { DateInterval(start: item.startDate, end: max(item.startDate, item.endDate)) }
        var cursor = 0
        for trial in trials {
            let count = trial.size == 1 ? 12 : 100
            let items = Array(source.dropFirst(cursor).prefix(count))
            cursor += count
            let lots = ReadingBatches.make(items, size: trial.size, interval: span)
            var iterator = lots.makeIterator(), read = 0
            let begin = Date(), single = trial.size == 1
            await withTaskGroup(of: Int.self) { group in
                func add() {
                    guard let lot = iterator.next() else { return }
                    group.addTask(priority: .userInitiated) {
                        if !single { return ((try? await reader.read_batch(lot.map(\.id))) ?? [:]).count }
                        return await reader.read_for_digest(uuid: lot[0].id.uuidString) == nil ? 0 : 1
                    }
                }
                for _ in 0..<trial.width { add() }
                for await count in group { read += count; add() }
            }
            let seconds = Date().timeIntervalSince(begin)
            report[trial.name] = ["seconds": seconds, "read": read, "of": items.count, "lots": lots.count, "perSecond": Double(read) / seconds] as [String: Any]
            save("en cours")
        }
        // La lecture par lots doit donner exactement les mêmes mesures que la lecture d'une séance seule.
        var same = 0, different: [String] = []
        let checked = stride(from: 0, to: source.count, by: max(1, source.count / 24)).map { source[$0] }
        for lot in ReadingBatches.make(checked, size: 12, interval: span) {
            let batch = (try? await reader.read_batch(lot.map(\.id))) ?? [:]
            for item in lot {
                guard var a = batch[item.id], var b = await reader.read_for_digest(uuid: item.id.uuidString) else {
                    different.append("illisible " + item.id.uuidString)
                    continue
                }
                // La météo porte l'heure de lecture.
                a.weatherMetadata = nil
                b.weatherMetadata = nil
                if a == b { same += 1; continue }
                let parts: [(String, Bool)] = [
                    ("cardio", a.heartRateSamples == b.heartRateSamples), ("tracé", a.routePoints == b.routePoints),
                    ("distance", a.distanceSamples == b.distanceSamples), ("pas", a.stepCountSamples == b.stepCountSamples),
                    ("puissance", a.powerSamples == b.powerSamples), ("vitesse", a.runningSpeedSamples == b.runningSpeedSamples),
                    ("foulée", a.strideLengthSamples == b.strideLengthSamples), ("contact", a.groundContactTimeMsSamples == b.groundContactTimeMsSamples),
                    ("oscillation", a.verticalOscillationCmSamples == b.verticalOscillationCmSamples), ("vo2max", a.vo2maxMlPerKgMin == b.vo2maxMlPerKgMin)]
                different.append(item.activityTypeName + " : " + parts.filter { !$0.1 }.map(\.0).joined(separator: ", "))
            }
            report["same"] = same
            report["different"] = different
            save("comparaison")
        }
        // Préparation réelle, de bout en bout.
        holds = false
        let begin = Date()
        model.digests.refresh(catalog: model.statistics_sessions + model.other_activities, complete: true)
        try? await Task.sleep(for: .seconds(1))
        let total = model.digests.total
        while model.digests.isWorking {
            report["real"] = "\(model.digests.done)/\(total) en \(Int(Date().timeIntervalSince(begin))) s"
            save("préparation réelle")
            try? await Task.sleep(for: .milliseconds(500))
        }
        report["real"] = "\(total) en \(Int(Date().timeIntervalSince(begin))) s, illisibles \(model.digests.unreadable)"
        save("terminé")
    }
}
