import CoreLocation
import Foundation
import HealthKit
import Observation
import iWorkoutShared

/// Répare dans Santé les séances d'iWorkout dont une mesure commence avant le départ.
///
/// D'autres apps lisent mal ces séances. Santé ne permet pas de modifier une séance : une copie corrigée est
/// créée, avec les mêmes mesures à partir du départ. Santé ne rattache pas à une séance d'iWorkout les mesures
/// écrites par la montre : elles sont donc réécrites une à une, avec leurs dates et leurs valeurs.
/// L'originale n'est jamais effacée sans une demande explicite.
@MainActor
@Observable
final class WorkoutRepair {
    struct Item: Identifiable, Sendable, Equatable {
        let id: UUID
        let start: Date
        let activity: String
        let meters: Double?
        /// Avance de la première mesure sur le départ, en secondes.
        let lead: TimeInterval
        /// Copie corrigée déjà présente dans Santé.
        var copy: UUID?
    }

    private(set) var items: [Item] = []
    private(set) var checked = 0
    private(set) var isWorking = false
    private(set) var hasSearched = false
    private(set) var hasFailed = false
    var message: String?

    nonisolated private static let originKey = HealthSessionDeleter.originKey
    nonisolated private static var quantities: [HKQuantityTypeIdentifier] { HealthKitAuthorization.repaired_measures }
    nonisolated private static let runningMeasures: Set<HKQuantityTypeIdentifier> = [
        .runningPower, .runningSpeed, .runningStrideLength, .runningGroundContactTime, .runningVerticalOscillation
    ]

    // MARK: - Recherche (lecture seule)

    func search() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await HealthKitAuthorization.request_access()
            (items, checked) = try await Self.find()
            (hasSearched, hasFailed) = (true, false)
        } catch {
            #if DEBUG
            print("REPAIR \(error)")
            #endif
            hasFailed = true
            message = (error as? Problem)?.text ?? tr("Santé n’a pas pu être lue. Déverrouille l’iPhone et réessaie.")
        }
    }

    nonisolated private static func find() async throws -> ([Item], Int) {
        let store = HKHealthStore()
        let own = try await workouts(nil, store).filter { $0.sourceRevision.source.bundleIdentifier.hasPrefix(Bundle.main.bundleIdentifier ?? "fr.belmokhtar.iworkout") }
        var copies: [UUID: UUID] = [:]
        for workout in own { if let origin = origin(of: workout) { copies[origin] = workout.uuid } }
        var found: [Item] = []
        for workout in own where origin(of: workout) == nil {
            var first = workout.startDate, isAffected = false
            for identifier in quantities {
                guard let sample = try await samples(identifier, of: workout, limit: 1, store).first, sample.startDate < workout.startDate else { continue }
                first = min(first, sample.startDate)
                // Une énergie qui déborde existe aussi dans les séances d'Apple : seules les mesures de course comptent.
                if runningMeasures.contains(identifier) { isAffected = true }
            }
            // La montre mesure toujours la puissance dehors : rien de lisible signale un droit de lecture absent.
            if workout.workoutActivityType == .running {
                var readable: [HKQuantityTypeIdentifier] = []
                for identifier in [HKQuantityTypeIdentifier.runningPower, .heartRate, .distanceWalkingRunning] {
                    if try await !samples(identifier, of: workout, limit: 1, store).isEmpty { readable.append(identifier) }
                }
                if !readable.contains(.runningPower), readable.count < 2 {
                    throw Problem(text: tr("Santé ne laisse pas iWorkout lire toutes les mesures de tes courses. \(howToAllow)"))
                }
            }
            guard isAffected else { continue }
            found.append(Item(id: workout.uuid, start: workout.startDate, activity: workout.workoutActivityType == .running ? tr("Course") : tr("Activité"),
                              meters: workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()),
                              lead: workout.startDate.timeIntervalSince(first), copy: copies[workout.uuid]))
        }
        return (found, own.count)
    }

    // MARK: - Copie corrigée

    /// Ajoute dans Santé une copie corrigée. L'originale reste en place.
    func make_copy(_ item: Item) async {
        guard !isWorking, item.copy == nil else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let copy = try await Self.build(item)
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].copy = copy }
        } catch let problem as Problem {
            message = problem.text
        } catch {
            message = tr("La copie n’a pas pu être créée : \(error.localizedDescription) Rien n’a changé dans Santé.")
        }
    }

    private struct Problem: Error { let text: String }

    nonisolated private static var howToAllow: String { tr("Ouvre Réglages > Confidentialité et sécurité > Santé > iWorkout et active tout, en lecture et en écriture.") }

    nonisolated private static func build(_ item: Item) async throws -> UUID {
        let store = HKHealthStore()
        guard let original = try await workouts(HKQuery.predicateForObject(with: item.id), store).first else { throw Problem(text: tr("Cette séance n’est plus dans Santé.")) }
        func read() async throws -> [HKQuantitySample] {
            var found: [HKQuantitySample] = []
            for identifier in quantities { found += try await samples(identifier, of: original, limit: nil, store) }
            return found
        }
        var linked = try await read()
        let types = HealthKitAuthorization.write_types()
        // Toujours la même demande que le reste de l'app : une autre liste ferait perdre à iWorkout ses droits de lecture.
        if types.contains(where: { store.authorizationStatus(for: $0) != .sharingAuthorized }) {
            try await HealthKitAuthorization.request_access()
            let after = try await read()
            guard after.count >= linked.count else { throw Problem(text: tr("Santé ne laisse plus iWorkout lire toutes les mesures. \(howToAllow) Rien n’a changé dans Santé.")) }
            linked = after
        }
        guard types.allSatisfy({ store.authorizationStatus(for: $0) == .sharingAuthorized }) else {
            throw Problem(text: tr("iWorkout n’a pas le droit d’écrire toutes les mesures. \(howToAllow) Rien n’a changé dans Santé."))
        }
        // Une course sans cardio ni distance lisible signale un droit de lecture absent, pas une course vide.
        guard original.workoutActivityType != .running || [HKQuantityTypeIdentifier.heartRate, .distanceWalkingRunning, .runningPower].allSatisfy({ id in linked.contains { $0.quantityType.identifier == id.rawValue } }) else {
            throw Problem(text: tr("Santé ne laisse pas iWorkout lire toutes les mesures de cette course. \(howToAllow) Rien n’a changé dans Santé."))
        }
        let routes = try await HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: original))], sortDescriptors: []).result(for: store)
        var locations: [CLLocation] = []
        for route in routes { for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) { locations.append(location) } }

        let configuration = original.workoutActivities.first?.workoutConfiguration ?? {
            let value = HKWorkoutConfiguration()
            value.activityType = original.workoutActivityType
            return value
        }()
        // iWorkout n'écrit de mesures que dans ces copies : s'il n'y en a aucune, celles qui restent viennent d'un essai interrompu.
        if try await workouts(HKQuery.predicateForObjects(withMetadataKey: originKey), store).isEmpty {
            for identifier in quantities where store.authorizationStatus(for: HKQuantityType(identifier)) == .sharingAuthorized {
                _ = try await store.deleteObjects(of: HKQuantityType(identifier), predicate: HKQuery.predicateForObjects(from: HKSource.default()))
            }
        }
        let before = await day_totals(original, store)
        // Tout ce qu'iWorkout écrit ici est retiré si la copie n'aboutit pas.
        var created: [HKQuantitySample] = []
        var expected: [HKQuantityTypeIdentifier: Int] = [:]
        do {
            var single: [HKQuantitySample] = []
            for sample in linked {
                let (copies, count) = try await rewrite(sample, of: original.uuid, from: original.startDate, to: original.endDate, device: original.device, store)
                // Les mesures isolées (cardio) s'enregistrent en une fois ; les séries le sont déjà.
                if sample.count > 1 { created += copies } else { single += copies }
                expected[HKQuantityTypeIdentifier(rawValue: sample.quantityType.identifier), default: 0] += count
            }
            if !single.isEmpty { try await store.save(single) }
            created += single
        } catch {
            await HealthSessionDeleter.erase_measures(of: original.uuid, store)
            throw error
        }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: original.device)
        let saved: HKWorkout
        do {
            try await builder.beginCollection(at: original.startDate)
            for start in stride(from: 0, to: created.count, by: 500) { try await builder.addSamples(Array(created[start..<min(start + 500, created.count)])) }
            // Seules la pause et la reprise se copient : les autres repères sont posés par Santé.
            let events = (original.workoutEvents ?? []).filter { [.pause, .resume, .lap, .segment, .marker].contains($0.type) }
            if !events.isEmpty { try await builder.addWorkoutEvents(events) }
            var metadata = original.metadata ?? [:]
            metadata = metadata.filter { !$0.key.hasPrefix("_HK") }
            metadata[originKey] = original.uuid.uuidString
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: original.endDate)
            guard let workout = try await builder.finishWorkout() else { throw Problem(text: tr("Santé n’a pas enregistré la copie. L’originale est intacte.")) }
            saved = workout
        } catch {
            builder.discardWorkout()
            await HealthSessionDeleter.erase_measures(of: original.uuid, store)
            throw error
        }
        do {
            if locations.count >= 2 {
                let route = HKWorkoutRouteBuilder(healthStore: store, device: original.device)
                for start in stride(from: 0, to: locations.count, by: 500) { try await route.insertRouteData(Array(locations[start..<min(start + 500, locations.count)])) }
                try await route.finishRoute(with: saved, metadata: nil)
            }
            try await verify(saved, against: original, linked: linked, expected: expected, points: locations.count, before: before, store)
        } catch {
            // Une copie incomplète ne reste pas dans Santé.
            try? await remove(saved, store)
            await HealthSessionDeleter.erase_measures(of: original.uuid, store)
            throw error
        }
        return saved.uuid
    }

    /// Réécrit une mesure de la montre entre le départ et l'arrivée. Renvoie aussi le nombre de valeurs attendues.
    nonisolated private static func rewrite(_ sample: HKQuantitySample, of origin: UUID, from start: Date, to end: Date, device: HKDevice?,
                                            _ store: HKHealthStore) async throws -> ([HKQuantitySample], Int) {
        let type = sample.quantityType, isCounter = type.aggregationStyle == .cumulative
        /// Valeur dans les bornes. Un compteur à cheval sur le départ garde sa part ; une puissance d'avant le départ est écartée.
        func inside(_ quantity: HKQuantity, _ interval: DateInterval) -> (HKQuantity, DateInterval)? {
            if interval.start >= start && interval.end <= end { return (quantity, interval) }
            guard isCounter, interval.duration > 0, let common = interval.intersection(with: DateInterval(start: start, end: end)), common.duration > 0,
                  let unit = units.first(where: { quantity.is(compatibleWith: $0) }) else { return nil }
            return (HKQuantity(unit: unit, doubleValue: quantity.doubleValue(for: unit) * common.duration / interval.duration), common)
        }
        // Les clés privées d'Apple ne peuvent pas être réécrites.
        var metadata = (sample.metadata ?? [:]).filter { !$0.key.hasPrefix("_HK") && $0.key != HKMetadataKeySyncIdentifier && $0.key != HKMetadataKeySyncVersion }
        metadata[originKey] = origin.uuidString
        guard sample.count > 1 else {
            guard let (quantity, interval) = inside(sample.quantity, DateInterval(start: sample.startDate, end: sample.endDate)) else { return ([], 0) }
            let copy = HKQuantitySample(type: type, quantity: quantity, start: interval.start, end: interval.end, device: device, metadata: metadata)
            return ([copy], 1)
        }
        var values: [(HKQuantity, DateInterval)] = []
        var read = 0
        for try await item in HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForObject(with: sample.uuid)), options: []).results(for: store) {
            read += 1
            if let value = inside(item.quantity, item.dateInterval) { values.append(value) }
        }
        guard read >= sample.count else { throw Problem(text: tr("Santé n’a pas rendu toutes les mesures. \(howToAllow) L’originale est intacte.")) }
        guard let first = values.map(\.1.start).min(), let last = values.map(\.1.end).max() else { return ([], 0) }
        let series = HKQuantitySeriesSampleBuilder(healthStore: store, quantityType: type, startDate: first, device: device)
        do {
            for (quantity, interval) in values { try series.insert(quantity, for: interval) }
            // Santé ne garde qu'une valeur par date de début.
            return (try await series.finishSeries(metadata: metadata, endDate: last), Set(values.map(\.1.start)).count)
        } catch {
            series.discard()
            throw error
        }
    }

    /// Mètres, pas et calories actives du jour de la séance, toutes sources réunies, comme dans Santé.
    nonisolated private static func day_totals(_ workout: HKWorkout, _ store: HKHealthStore) async -> [Double] {
        let day = Calendar.current.startOfDay(for: workout.startDate)
        let predicate = HKQuery.predicateForSamples(withStart: day, end: Calendar.current.date(byAdding: .day, value: 1, to: day), options: .strictStartDate)
        var totals: [Double] = []
        for (identifier, unit) in [(HKQuantityTypeIdentifier.distanceWalkingRunning, HKUnit.meter()), (.stepCount, .count()), (.activeEnergyBurned, .kilocalorie())] {
            let value = try? await HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate), options: .cumulativeSum).result(for: store)
            totals.append(value?.sumQuantity()?.doubleValue(for: unit) ?? 0)
        }
        return totals
    }

    nonisolated private static let units: [HKUnit] = [.meter(), .kilocalorie(), .count()]

    /// Relit la copie : autant de valeurs que l'originale depuis le départ, même tracé, et plus rien avant. Le relevé reste sur l'iPhone.
    nonisolated private static func verify(_ copy: HKWorkout, against original: HKWorkout, linked: [HKQuantitySample],
                                           expected: [HKQuantityTypeIdentifier: Int], points: Int, before: [Double], _ store: HKHealthStore) async throws {
        let after = await day_totals(original, store)
        var report: [String: Any] = ["départ": copy.startDate.timeIntervalSince(original.startDate), "arrivée": copy.endDate.timeIntervalSince(original.endDate),
                                     "durée": [original.duration, copy.duration], "repères": [original.workoutEvents?.count ?? 0, copy.workoutEvents?.count ?? 0]]
        func total(_ workout: HKWorkout, _ identifier: HKQuantityTypeIdentifier) -> String {
            let value = workout.statistics(for: HKQuantityType(identifier))
            return (value?.sumQuantity() ?? value?.averageQuantity()).map { String(describing: $0) } ?? "vide"
        }
        var missing = 0, early = 0
        for identifier in quantities {
            let kept = try await samples(identifier, of: copy, limit: nil, store), wanted = expected[identifier] ?? 0
            guard wanted > 0 || !kept.isEmpty else { continue }
            let found = kept.reduce(0) { $0 + $1.count }
            missing += max(0, wanted - found)
            early += kept.filter { $0.startDate < copy.startDate }.count
            report[identifier.rawValue] = ["valeurs": [linked.filter { $0.quantityType.identifier == identifier.rawValue }.reduce(0) { $0 + $1.count }, wanted, found],
                                           "échantillons": kept.count, "premier": kept.first.map { $0.startDate.timeIntervalSince(copy.startDate) } ?? -1,
                                           "total": [total(original, identifier), total(copy, identifier)]] as [String: Any]
        }
        let routes = try await HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: copy))], sortDescriptors: []).result(for: store)
        let kept = routes.reduce(0) { $0 + $1.count }
        report["tracé"] = [points, kept]
        report["totaux du jour"] = [before, after]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-repair.json"), options: .atomic)
        }
        guard before[0] > 0 || !linked.contains(where: { $0.quantityType.identifier == HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue }) else {
            throw Problem(text: tr("Les totaux de la journée n’ont pas pu être contrôlés, la copie a été retirée. L’originale est intacte."))
        }
        guard early == 0 else { throw Problem(text: tr("La copie gardait le défaut, elle a été retirée. L’originale est intacte.")) }
        // Santé écarte les doublons entre deux sources. Un total de la journée qui gonfle montrerait le contraire.
        guard zip(before, after).allSatisfy({ $1 <= $0 * 1.02 + 1 }) else { throw Problem(text: tr("La copie aurait compté deux fois tes kilomètres dans Santé, elle a été retirée. L’originale est intacte.")) }
        guard missing == 0 else { throw Problem(text: tr("Il manquait \(missing) valeur\(missing > 1 ? "s" : "") dans la copie, elle a été retirée. L’originale est intacte.")) }
        guard points < 2 || kept == points else { throw Problem(text: tr("Il manquait des points du parcours (\(kept) sur \(points)) dans la copie, elle a été retirée. L’originale est intacte.")) }
    }

    /// Séances et mesures d'iWorkout présentes dans Santé, en lecture seule : « --repair-list ».
    func list_from_launch() async {
        guard ProcessInfo.processInfo.arguments.contains("--repair-list") else { return }
        let store = HKHealthStore()
        var lines = ["\(Date())"]
        do {
            try await HealthKitAuthorization.request_access()
            let recent = Date().addingTimeInterval(-3 * 86_400)
            for workout in try await Self.workouts(HKQuery.predicateForSamples(withStart: recent, end: nil), store) {
                lines.append("SÉANCE \(workout.uuid) \(workout.workoutActivityType.rawValue) \(workout.startDate) durée \(workout.duration) \(workout.sourceRevision.source.bundleIdentifier) copie de \(Self.origin(of: workout)?.uuidString ?? "-")")
                guard workout.sourceRevision.source.bundleIdentifier.hasPrefix("fr.belmokhtar") else { continue }
                for identifier in Self.quantities {
                    let found = try await Self.samples(identifier, of: workout, limit: nil, store)
                    guard let first = found.first else { continue }
                    lines.append("  \(identifier.rawValue.dropFirst(24)) \(found.count) éch. \(found.reduce(0) { $0 + $1.count }) val. premier \(first.startDate.timeIntervalSince(workout.startDate)) \(Set(found.map { $0.sourceRevision.source.bundleIdentifier }))")
                }
                let routes = try await HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: []).result(for: store)
                lines.append("  tracé \(routes.map(\.count))")
            }
            lines.append("ÉCRITURE (2 = permise, 1 = refusée) séance \(store.authorizationStatus(for: HKQuantityType.workoutType()).rawValue) tracé \(store.authorizationStatus(for: HKSeriesType.workoutRoute()).rawValue)")
            for identifier in Self.quantities {
                let type = HKQuantityType(identifier)
                // Toutes sources, sans lien avec une séance : distingue une mesure détachée d'un droit de lecture absent.
                var counts: [Int] = []
                for days in [3.0, 30, 400] {
                    let start = Date().addingTimeInterval(-days * 86_400)
                    let predicate = HKQuery.predicateForSamples(withStart: start, end: start.addingTimeInterval(3 * 86_400), options: .strictStartDate)
                    counts.append((try? await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: type, predicate: predicate)], sortDescriptors: [], limit: 5_000).result(for: store).count) ?? -1)
                }
                let asked = (try? await store.statusForAuthorizationRequest(toShare: [type], read: [type]))?.rawValue ?? -1
                lines.append("LECTURE \(identifier.rawValue.dropFirst(24)) 3 j, il y a 30 j, il y a 400 j : \(counts) écriture \(store.authorizationStatus(for: type).rawValue) demande \(asked)")
            }
            for identifier in Self.quantities {
                let mine = try await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: HKQuery.predicateForObjects(from: HKSource.default()))], sortDescriptors: []).result(for: store)
                if !mine.isEmpty { lines.append("ÉCRIT PAR IWORKOUT \(identifier.rawValue.dropFirst(24)) \(mine.count)") }
            }
        } catch { lines.append("ERREUR \(error)") }
        try? Data(lines.joined(separator: "\n").utf8).write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-repair-list.txt"), options: .atomic)
    }

    /// Retire les copies corrigées et toute mesure écrite par iWorkout : « --repair-undo ». iWorkout n'en écrit que dans ces copies.
    func undo_from_launch() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--repair-undo") else { return }
        let store = HKHealthStore(), begin = Date()
        var lines = ["\(begin)"]
        func note(_ text: String) {
            lines.append(String(format: "%5.1f ", Date().timeIntervalSince(begin)) + text)
            try? Data(lines.joined(separator: "\n").utf8).write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-repair-watch.txt"), options: .atomic)
        }
        if arguments.contains("--repair-undo") {
            for copy in (try? await Self.workouts(HKQuery.predicateForObjects(withMetadataKey: Self.originKey), store)) ?? [] {
                do { try await Self.remove(copy, store); note("copie retirée \(copy.uuid)") } catch { note("copie NON retirée \(error)") }
            }
        }
        for identifier in Self.quantities where store.authorizationStatus(for: HKQuantityType(identifier)) == .sharingAuthorized {
            do {
                let count = try await store.deleteObjects(of: HKQuantityType(identifier), predicate: HKQuery.predicateForObjects(from: HKSource.default()))
                note("\(identifier.rawValue.dropFirst(24)) : \(count) effacées")
            } catch { note("\(identifier.rawValue.dropFirst(24)) : \(error)") }
        }
        note("fin")
    }

    /// Relance la création de la copie sans passer par l'écran : « --repair-copy ».
    func retry_from_launch() async {
        guard ProcessInfo.processInfo.arguments.contains("--repair-copy") else { return }
        await search()
        for item in items where item.copy == nil { await make_copy(item) }
        let text = (message ?? (items.isEmpty ? "aucune séance à corriger sur \(checked)" : "copie créée")) + "\n" + items.map { "\($0.id) \($0.copy?.uuidString ?? "sans copie")" }.joined(separator: "\n")
        try? Data(text.utf8).write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-repair.txt"), options: .atomic)
    }

    // MARK: - Choix final

    /// Garde la copie et efface l'originale. La copie porte son identifiant : iWorkout la retrouve.
    func keep_copy(_ item: Item) async {
        guard !isWorking, item.copy != nil else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await Self.remove(id: item.id)
            items.removeAll { $0.id == item.id }
        } catch { message = tr("L’originale n’a pas pu être effacée. La copie reste en place, réessaie iPhone déverrouillé.") }
    }

    func remove_copy(_ item: Item) async {
        guard !isWorking, let copy = item.copy else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await Self.remove(id: copy)
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].copy = nil }
        } catch { message = tr("La copie n’a pas pu être effacée. Réessaie iPhone déverrouillé.") }
    }

    // MARK: - Santé

    nonisolated private static func origin(of workout: HKWorkout) -> UUID? { (workout.metadata?[originKey] as? String).flatMap(UUID.init(uuidString:)) }

    nonisolated private static func workouts(_ predicate: NSPredicate?, _ store: HKHealthStore) async throws -> [HKWorkout] {
        try await HKSampleQueryDescriptor<HKWorkout>(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]).result(for: store)
    }

    nonisolated private static func samples(_ identifier: HKQuantityTypeIdentifier, of workout: HKWorkout, limit: Int?, _ store: HKHealthStore) async throws -> [HKQuantitySample] {
        try await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: HKQuery.predicateForObjects(from: workout))],
                                                            sortDescriptors: [SortDescriptor(\.startDate)], limit: limit).result(for: store)
    }

    nonisolated private static func remove(id: UUID) async throws {
        let store = HKHealthStore()
        guard let workout = try await workouts(HKQuery.predicateForObject(with: id), store).first else { return }
        try await remove(workout, store)
    }

    /// Efface la séance et son tracé. Les mesures écrites par la montre (cardio, distance…) restent dans Santé.
    nonisolated private static func remove(_ workout: HKWorkout, _ store: HKHealthStore) async throws {
        let routes = (try? await HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: []).result(for: store)) ?? []
        if !routes.isEmpty { try? await store.delete(routes) }
        // Une copie a ses propres mesures : elles partent avec elle.
        if let origin = origin(of: workout) { await HealthSessionDeleter.erase_measures(of: origin, store) }
        try await store.delete(workout)
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Course fictive avec le même défaut, dans le Santé du simulateur : « --repair-seed ».
    static func seed() async {
        guard ProcessInfo.processInfo.arguments.contains("--repair-seed") else { return }
        let store = HKHealthStore(), start = Date().addingTimeInterval(-7_200), end = start.addingTimeInterval(1_800)
        let power = HKQuantityType(.runningPower), heart = HKQuantityType(.heartRate), distance = HKQuantityType(.distanceWalkingRunning)
        do {
            try await store.requestAuthorization(toShare: [power, heart, distance, HKQuantityType.workoutType(), HKSeriesType.workoutRoute()], read: HealthKitAuthorization.read_types())
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .running
            configuration.locationType = .outdoor
            let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
            try await builder.beginCollection(at: start)
            var samples: [HKSample] = []
            for step in stride(from: 0.0, to: 1_800, by: 10) {
                let from = start.addingTimeInterval(step)
                samples.append(HKQuantitySample(type: heart, quantity: HKQuantity(unit: HKUnit(from: "count/min"), doubleValue: 150), start: from, end: from))
                samples.append(HKQuantitySample(type: distance, quantity: HKQuantity(unit: .meter(), doubleValue: 30), start: from, end: from.addingTimeInterval(10)))
                samples.append(HKQuantitySample(type: power, quantity: HKQuantity(unit: .watt(), doubleValue: 240), start: from, end: from.addingTimeInterval(10)))
            }
            try await builder.addSamples(samples)
            try await builder.addWorkoutEvents([HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: start.addingTimeInterval(600), duration: 0), metadata: nil),
                                                HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: start.addingTimeInterval(700), duration: 0), metadata: nil)])
            try await builder.addMetadata([HKMetadataKeyIndoorWorkout: false])
            try await builder.endCollection(at: end)
            guard let workout = try await builder.finishWorkout() else { return }
            let early = HKQuantitySample(type: power, quantity: HKQuantity(unit: .watt(), doubleValue: 120), start: start.addingTimeInterval(-1.9), end: start)
            try await store.addSamples([early], to: workout)
            let route = HKWorkoutRouteBuilder(healthStore: store, device: .local())
            try await route.insertRouteData((0..<1_200).map { index in
                CLLocation(coordinate: CLLocationCoordinate2D(latitude: 48.85 + Double(index) * 0.00003, longitude: 2.35), altitude: 40, horizontalAccuracy: 5,
                           verticalAccuracy: 5, course: 0, speed: 3, timestamp: start.addingTimeInterval(Double(index)))
            })
            try await route.finishRoute(with: workout, metadata: nil)
            print("REPAIR-SEED ok")
        } catch { print("REPAIR-SEED \(error)") }
    }
    #endif
}
