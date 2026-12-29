import Foundation
import HealthKit
import iWorkoutShared

/// Lecture groupée de l'historique.
///
/// Lue seule, une séance demande une trentaine de requêtes à Santé. Pour un lot, chaque type de mesure est
/// demandé une fois pour toutes les séances, puis réparti sur l'iPhone. Mêmes données, mêmes calculs.
extension HealthKitActivityReader {
    /// Activités d'un lot sans séances voisines (`ReadingBatches`). Une séance absente du résultat doit être
    /// lue seule. Une requête en échec fait échouer le lot : aucune mesure manquante ne passe inaperçue.
    func read_batch(_ ids: [UUID]) async throws -> [UUID: HealthWorkout] {
        let workouts = try await HKSampleQueryDescriptor<HKWorkout>(predicates: [.workout(HKQuery.predicateForObjects(with: Set(ids)))],
                                                         sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        guard !workouts.isEmpty else { return [:] }
        async let heart = series(.heartRate, "count/min", workouts)
        async let power = series(.runningPower, "W", workouts)
        async let speed = series(.runningSpeed, "m/s", workouts)
        async let stride = series(.runningStrideLength, "m", workouts)
        async let contact = series(.runningGroundContactTime, "ms", workouts)
        async let oscillation = series(.runningVerticalOscillation, "cm", workouts)
        async let distance = intervals(.distanceWalkingRunning, unit: .meter(), workouts)
        async let steps = intervals(.stepCount, unit: .count(), workouts)
        async let routes = route_points(workouts)
        async let oxygen = vo2max(workouts)

        var results = workouts.map { make_summary($0) }
        let hearts = try await heart, powers = try await power, speeds = try await speed, strides = try await stride
        let contacts = try await contact, oscillations = try await oscillation, tracks = try await routes, values = try await oxygen
        let meters = try await counters(.distanceWalkingRunning, unit: .meter(), workouts, try await distance, totals: results.map(\.distanceMeters))
        let counts = try await counters(.stepCount, unit: .count(), workouts, try await steps, totals: results.map(\.totalSteps))
        for index in results.indices {
            results[index].heartRateSamples = hearts[index]
            results[index].powerSamples = powers[index]
            results[index].runningSpeedSamples = speeds[index]
            results[index].strideLengthSamples = strides[index]
            results[index].groundContactTimeMsSamples = contacts[index]
            results[index].verticalOscillationCmSamples = oscillations[index]
            results[index].distanceSamples = meters[index]
            results[index].stepCountSamples = counts[index]
            Self.apply_route(tracks[index], of: workouts[index], to: &results[index])
            let measure = VO2maxSelector.select(samples: values, reference: workouts[index].endDate)
            results[index].vo2maxMlPerKgMin = measure?.valueMlPerKgMin
            results[index].vo2maxSampleDate = measure?.date
        }
        try Task.checkCancellation()
        return Dictionary(zip(workouts.map(\.uuid), results), uniquingKeysWith: { first, _ in first })
    }

    private func series(_ identifier: HKQuantityTypeIdentifier, _ unit: String, _ workouts: [HKWorkout]) async throws -> [[MetricSample]] {
        try await intervals(identifier, unit: HKUnit(from: unit), workouts).map(SampleSeriesMath.flatten_intervals)
    }

    /// Mesures de chaque séance du lot. Mêmes règles que pour une séance seule : celles que Santé lui rattache,
    /// plus celles du même producteur entièrement comprises entre son départ et son arrivée.
    private func intervals(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, _ workouts: [HKWorkout]) async throws -> [[SampleSeriesMath.RawIntervalSample]] {
        let type = HKQuantityType(identifier)
        func read(_ predicates: [NSPredicate]) async throws -> [HKQuantitySample] {
            try await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: type, predicate: NSCompoundPredicate(orPredicateWithSubpredicates: predicates))],
                                              sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        }
        async let linked = read(workouts.map { HKQuery.predicateForObjects(from: $0) })
        async let nearby = read(workouts.map { HKQuery.predicateForSamples(withStart: $0.startDate, end: $0.endDate, options: [.strictStartDate, .strictEndDate]) })
        let associated = try await linked, around = try await nearby
        try Task.checkCancellation()

        let starts = workouts.map(\.startDate), ends = workouts.map(\.endDate)
        let sources = workouts.map { $0.sourceRevision.source.bundleIdentifier }
        var samples: [[HKQuantitySample]] = Array(repeating: [], count: workouts.count)
        for sample in associated {
            if let owner = ReadingBatches.owner(from: sample.startDate, to: sample.endDate, starts: starts, ends: ends) { samples[owner].append(sample) }
        }
        let known = Set(associated.map(\.uuid))
        for sample in around where !known.contains(sample.uuid) {
            guard let owner = ReadingBatches.owner(from: sample.startDate, to: sample.endDate, starts: starts, ends: ends),
                  sample.sourceRevision.source.bundleIdentifier == sources[owner] else { continue }
            samples[owner].append(sample)
        }

        // Un échantillon condensé contient une série de quantités : toutes sont lues en une requête.
        let condensed = Set(samples.joined().filter { $0.endDate > $0.startDate }.map(\.uuid))
        var expanded: [UUID: [SampleSeriesMath.RawIntervalSample]] = [:]
        if !condensed.isEmpty {
            let query = HKQuantitySeriesSampleQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForObjects(with: condensed)), options: [.includeSample])
            for try await item in query.results(for: store) {
                if let id = item.sample?.uuid, let value = HealthKitSafeUnits.double_value(item.quantity, in: unit) {
                    expanded[id, default: []].append(.init(start: item.dateInterval.start, end: item.dateInterval.end, value: value))
                }
            }
            try Task.checkCancellation()
        }
        return samples.map { list in
            list.sorted { $0.startDate < $1.startDate }.flatMap { sample -> [SampleSeriesMath.RawIntervalSample] in
                if let values = expanded[sample.uuid], !values.isEmpty { return values }
                return HealthKitSafeUnits.double_value(sample.quantity, in: unit).map { [.init(start: sample.startDate, end: sample.endDate, value: $0)] } ?? []
            }
        }
    }

    /// Compteurs (distance, pas). La somme par minute de Santé n'est demandée que si elle peut l'emporter.
    private func counters(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, _ workouts: [HKWorkout],
                          _ raw: [[SampleSeriesMath.RawIntervalSample]], totals: [Double?]) async throws -> [[MetricSample]] {
        var result = raw.map { SampleSeriesMath.cumulative_count_series($0, includeInitialZero: true) }
        try await withThrowingTaskGroup(of: (Int, [MetricSample]).self) { group in
            for (index, workout) in workouts.enumerated() {
                let detailed = result[index], total = totals[index]
                if identifier == .distanceWalkingRunning, let total, total.isFinite, total > 0, let last = detailed.last,
                   abs(last.value - total) < 0.01, Double(detailed.count) > workout.endDate.timeIntervalSince(workout.startDate) / 60 + 2 { continue }
                group.addTask {
                    let minutes = await self.minute_totals(HKQuantityType(identifier), unit: unit, workout: workout)
                    return (index, Self.best_counter(identifier, minutes: minutes, detailed: detailed, declared: total))
                }
            }
            for try await (index, series) in group { result[index] = series }
        }
        return result
    }

    private func route_points(_ workouts: [HKWorkout]) async throws -> [[GPSSample]] {
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: workouts.map { HKQuery.predicateForObjects(from: $0) })
        let routes = try await HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [.workoutRoute(predicate)], sortDescriptors: []).result(for: store)
        let starts = workouts.map(\.startDate), ends = workouts.map(\.endDate)
        var points: [[GPSSample]] = Array(repeating: [], count: workouts.count)
        try await withThrowingTaskGroup(of: (Int, [GPSSample]).self) { group in
            for route in routes {
                guard let owner = ReadingBatches.owner(from: route.startDate, to: route.endDate, starts: starts, ends: ends) else { continue }
                group.addTask { (owner, try await self.locations(route)) }
            }
            for try await (owner, found) in group { points[owner] += found }
        }
        return points.map(TrackSeries.normalized_points)
    }

    private func vo2max(_ workouts: [HKWorkout]) async throws -> [VO2maxSelector.Sample] {
        let window = VO2maxSelector.defaultWindowSeconds
        let windows = workouts.map { HKQuery.predicateForSamples(withStart: $0.endDate.addingTimeInterval(-window), end: $0.endDate.addingTimeInterval(window + 1), options: .strictStartDate) }
        return try await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: HKQuantityType(.vo2Max), predicate: NSCompoundPredicate(orPredicateWithSubpredicates: windows))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store).compactMap { sample in
            HealthKitSafeUnits.double_value(sample.quantity, in: Self.vo2max_unit).map { .init(date: sample.startDate, valueMlPerKgMin: $0) }
        }
    }

    /// Durée de chaque type de lecture sur un lot, l'un après l'autre. Sert au banc de mesure.
    func batch_costs(_ ids: [UUID]) async -> [String: String] {
        var costs: [String: String] = [:]
        func time(_ name: String, _ work: () async throws -> Int) async {
            let begin = Date()
            let count = (try? await work()) ?? -1
            costs[name] = "\(Int(Date().timeIntervalSince(begin) * 1_000)) ms, \(count)"
        }
        let workouts = (try? await HKSampleQueryDescriptor<HKWorkout>(predicates: [.workout(HKQuery.predicateForObjects(with: Set(ids)))],
                                                                      sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)) ?? []
        await time("cardio") { try await series(.heartRate, "count/min", workouts).joined().count }
        await time("puissance") { try await series(.runningPower, "W", workouts).joined().count }
        await time("vitesse") { try await series(.runningSpeed, "m/s", workouts).joined().count }
        await time("contact") { try await series(.runningGroundContactTime, "ms", workouts).joined().count }
        await time("distance") { try await intervals(.distanceWalkingRunning, unit: .meter(), workouts).joined().count }
        await time("pas") { try await intervals(.stepCount, unit: .count(), workouts).joined().count }
        await time("tracés") { try await route_points(workouts).joined().count }
        await time("vo2max") { try await vo2max(workouts).count }
        await time("minutes distance") { await withTaskGroup(of: Int.self) { group in
            for workout in workouts { group.addTask { await self.minute_totals(HKQuantityType(.distanceWalkingRunning), unit: .meter(), workout: workout).count } }
            return await group.reduce(0, +)
        } }
        // Détail d'un seul type : échantillons rattachés, échantillons voisins, puis contenu des séries.
        for identifier in [HKQuantityTypeIdentifier.heartRate, .stepCount, .distanceWalkingRunning] {
            let type = HKQuantityType(identifier), name = identifier.rawValue.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "")
            func read(_ predicate: NSPredicate) async throws -> [HKQuantitySample] {
                try await HKSampleQueryDescriptor<HKQuantitySample>(predicates: [.quantitySample(type: type, predicate: predicate)], sortDescriptors: []).result(for: store)
            }
            var linked: [HKQuantitySample] = []
            await time(name + " rattachés") {
                linked = try await read(NSCompoundPredicate(orPredicateWithSubpredicates: workouts.map { HKQuery.predicateForObjects(from: $0) }))
                return linked.count
            }
            await time(name + " voisins") {
                try await read(NSCompoundPredicate(orPredicateWithSubpredicates: workouts.map {
                    HKQuery.predicateForSamples(withStart: $0.startDate, end: $0.endDate, options: [.strictStartDate, .strictEndDate]) })).count
            }
            let condensed = linked.filter { $0.endDate > $0.startDate }
            for options: HKQuantitySeriesSampleQueryDescriptor.Options in [[.includeSample], []] {
                await time(name + (options.isEmpty ? " séries nues" : " séries + échantillon")) {
                    guard !condensed.isEmpty else { return 0 }
                    var count = 0
                    for try await _ in HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForObjects(with: Set(condensed.map(\.uuid)))),
                                                                             options: options).results(for: store) { count += 1 }
                    return count
                }
            }
        }
        return costs
    }
}
