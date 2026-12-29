import Foundation
import HealthKit
import iWorkoutShared

/// Lecture des activités récentes depuis l'app Santé (sources autres que cette
/// application, par exemple l'application native de l'Apple Watch).
/// Aucune lecture ni conversion ne passe par le fil de l'interface.
public final class HealthKitActivityReader: Sendable {

    typealias Progress = @MainActor @Sendable (WorkoutReading) -> Void

    let store = HKHealthStore()

    /// Unité canonique du VO2max : millilitres par kilogramme par minute (unité stockée par Apple).
    static let vo2max_unit = HKUnit(from: "mL/(kg*min)")

    /// Une page d'activités Santé lue par la requête HealthKit paginée :
    /// résumés (statistiques embarquées) et bornes pour la page suivante.
    public struct ActivityPage: Sendable {
        /// Activités lisibles de la page (sources autres que cette app), plus récentes d'abord.
        public let workouts: [HealthWorkout]
        /// Échantillons HKWorkout réellement lus (avant filtrage des sources).
        public let rawCount: Int
        /// Borne de la page suivante : échantillon le plus ancien lu sur la page
        /// (nil si la page était vide).
        public let nextCursor: Date?

        public init(workouts: [HealthWorkout], rawCount: Int, nextCursor: Date?) {
            self.workouts = workouts
            self.rawCount = rawCount
            self.nextCursor = nextCursor
        }
    }

    /// Requête paginée de résumés. La borne suivante est strictement antérieure ;
    /// toutes les activités partageant la date limite sont incluses une seule
    /// fois, même si cela agrandit exceptionnellement la page.
    public func fetch_activity_page(before: Date?, limit: Int) async throws -> ActivityPage {
        guard limit > 0 else {
            return ActivityPage(workouts: [], rawCount: 0, nextCursor: nil)
        }
        let predicate: HKSamplePredicate<HKWorkout>
        if let before {
            let timePredicate = NSPredicate(format: "startDate < %@", argumentArray: [before])
            predicate = HKSamplePredicate.workout(timePredicate)
        } else {
            predicate = HKSamplePredicate.workout(nil)
        }
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [predicate],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )
        let raw = try await descriptor.result(for: store)
        var page = raw
        if raw.count == limit, let boundary = raw.last?.startDate {
            let sameDate = NSPredicate(format: "startDate == %@", argumentArray: [boundary])
            let ties = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [HKSamplePredicate.workout(sameDate)],
                sortDescriptors: [],
                limit: nil
            )
            let matching = try await ties.result(for: store)
            var seen = Set(raw.map(\.uuid))
            for workout in matching where seen.insert(workout.uuid).inserted {
                page.append(workout)
            }
        }
        let result = page.filter { Self.is_foreign_source($0) }.map { make_summary($0) }
        return ActivityPage(workouts: result, rawCount: raw.count, nextCursor: raw.last?.startDate)
    }

    /// Tout ce que Santé contient, en une seule requête.
    struct Catalog: Sendable {
        /// Résumés des activités enregistrées par d'autres apps.
        let running: [HealthWorkout]
        let others: [HealthWorkout]
        /// Identifiants de toutes les activités, celles d'iWorkout comprises.
        let present: Set<UUID>
    }

    func fetch_catalog() async throws -> Catalog {
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [HKSamplePredicate.workout()],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: nil
        )
        let workouts = try await descriptor.result(for: store)
        let foreign = workouts.filter { Self.is_foreign_source($0) }
        return Catalog(running: await with_vo2max(foreign.filter { $0.workoutActivityType == .running }.map { make_summary($0) }),
                       others: foreign.filter { $0.workoutActivityType != .running }.map { make_summary($0) },
                       // Une séance corrigée reste présente par sa copie, même si l'originale a été effacée.
                       present: Set(workouts.map(\.uuid) + workouts.compactMap { ($0.metadata?[HealthSessionDeleter.originKey] as? String).flatMap(UUID.init(uuidString:)) }))
    }

    /// Associe à chaque course la mesure de VO2max la plus proche.
    private func with_vo2max(_ runs: [HealthWorkout]) async -> [HealthWorkout] {
        var summaries = runs
        if let earliest = summaries.map(\.endDate).min(), let latest = summaries.map(\.endDate).max() {
            let window = VO2maxSelector.defaultWindowSeconds
            let samples = await fetch_vo2max_samples(from: earliest.addingTimeInterval(-window), to: latest.addingTimeInterval(window))
            for index in summaries.indices {
                let reference = summaries[index].endDate
                var lower = 0
                var upper = samples.count
                while lower < upper {
                    let middle = (lower + upper) / 2
                    if samples[middle].date < reference { lower = middle + 1 } else { upper = middle }
                }
                let candidates = [lower - 1, lower].filter { samples.indices.contains($0) }.map { samples[$0] }
                if let sample = VO2maxSelector.select(samples: candidates, reference: reference) {
                    summaries[index].vo2maxMlPerKgMin = sample.valueMlPerKgMin
                    summaries[index].vo2maxSampleDate = sample.date
                }
            }
        }
        return summaries
    }

    struct MonthlyDistance: Identifiable, Equatable, Sendable {
        let month: Date
        let meters: Double
        var id: Date { month }
    }

    /// Distance à pied de Santé, marche et course, séance enregistrée ou non. Santé retire
    /// lui-même les doublons entre l'iPhone et la montre.
    func fetch_monthly_foot_distance(now: Date = Date(), calendar: Calendar = .current) async throws -> [MonthlyDistance] {
        let year = calendar.dateInterval(of: .year, for: now)?.start ?? now
        guard let start = calendar.date(byAdding: .year, value: -1, to: year) else { return [] }
        let predicate = NSPredicate(format: "startDate >= %@ AND startDate <= %@", argumentArray: [start, now])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.distanceWalkingRunning), predicate: predicate),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(month: 1)
        )
        let collection = try await descriptor.result(for: store)
        var result: [MonthlyDistance] = []
        collection.enumerateStatistics(from: start, to: now) { item, _ in
            result.append(MonthlyDistance(month: item.startDate, meters: HealthKitSafeUnits.double_value(item.sumQuantity(), in: .meter()) ?? 0))
        }
        return result.contains { $0.meters > 0 } ? result : []
    }

    private func fetch_vo2max_samples(from start: Date, to end: Date) async -> [VO2maxSelector.Sample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .vo2Max) else { return [] }
        let predicate = NSPredicate(format: "startDate >= %@ AND startDate <= %@", argumentArray: [start, end])
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.compactMap { sample in
            guard let value = HealthKitSafeUnits.double_value(sample.quantity, in: Self.vo2max_unit),
                  value.isFinite, value > 0 else { return nil }
            return VO2maxSelector.Sample(date: sample.startDate, valueMlPerKgMin: value)
        }
    }

    /// Lecture complète d'une activité PRÉCISE par identifiant HealthKit. Chaque section
    /// est publiée dès qu'elle est lue. Nil si l'activité n'existe plus dans Santé ; une
    /// lecture impossible (iPhone verrouillé, accès non demandé) est signalée par une erreur.
    func read_workout(uuid: String, progress: Progress? = nil) async throws -> WorkoutReading? {
        guard let workout = try await find_workout(uuid) else { return nil }
        return await read(workout, progress: progress)
    }

    /// Sections utiles à l'empreinte d'une séance : tout, sauf le détail minute par minute de l'énergie.
    static let digestSections = Set(WorkoutSection.allCases).subtracting([.energy])

    /// Activité lue pour son empreinte. Nil si une mesure manque : l'empreinte serait fausse.
    func read_for_digest(uuid: String) async -> HealthWorkout? {
        guard let workout = try? await find_workout(uuid) else { return nil }
        let reading = await read(workout, sections: Self.digestSections, progress: nil)
        return reading.failed.isEmpty && reading.loaded == Self.digestSections ? reading.workout : nil
    }

    /// Détail complet pour l'import et l'enrichissement. Nil si une section n'a pas pu être
    /// lue : une séance enregistrée ne doit jamais l'être avec des mesures manquantes.
    public func fetch_workout(uuid: String) async -> HealthWorkout? {
        guard let reading = try? await read_workout(uuid: uuid), reading.failed.isEmpty, !Task.isCancelled else { return nil }
        return reading.workout
    }

    private func find_workout(_ uuid: String) async throws -> HKWorkout? {
        guard HealthKitAuthorization.is_available() else { throw WorkoutError.healthUnavailable }
        guard let id = UUID(uuidString: uuid) else { return nil }
        try Task.checkCancellation()
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [HKSamplePredicate.workout(HKQuery.predicateForObject(with: id))],
            sortDescriptors: [], limit: 1
        )
        return try await descriptor.result(for: store).first
    }

    /// Lieu déclaré par la source, sans lire aucune série.
    func indoor_flag(uuid: String) async -> Bool? {
        (try? await find_workout(uuid)).flatMap { $0 }.flatMap(Self.indoor)
    }

    private static func indoor(_ workout: HKWorkout) -> Bool? {
        (workout.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue
    }

    /// Parcours simplifié pour la miniature d'une activité Santé. Vide si elle n'en a pas,
    /// nil si la lecture a échoué (à retenter).
    func fetch_route_shape(uuid: String) async -> RouteShape? {
        guard let workout = try? await find_workout(uuid), let points = try? await fetch_route_points(for: workout) else { return nil }
        return RouteShape(points: points, activityTypeName: Self.activity_type_name(workout.workoutActivityType))
    }

    /// Résumé d'une activité pour la liste paginée : statistiques embarquées
    /// sur le HKWorkout (distance, énergie, FC) sans aucune requête
    /// complémentaire — courbe cardio, tracé GPS et séries sont chargés à
    /// l'ouverture de la fiche (fetch_workout).
    func make_summary(_ workout: HKWorkout) -> HealthWorkout {
        let statistics = workout.allStatistics
        let distance = sum_meters(in: statistics, activity: workout.workoutActivityType)
        let energy = sum_kcal(in: statistics)
        let hrStats = heart_rate_statistics(in: statistics)
        var avgPace: Double?
        if let distance, distance > 0, workout.duration > 0 {
            avgPace = workout.duration / (distance / 1000.0)
        }
        // Métadonnées déclarées par la source ; nil si absentes. Les clés non exposées
        // par le SDK sont des littéraux officiels.
        let metadata = workout.metadata ?? [:]
        var summary = HealthWorkout(
            id: workout.uuid.uuidString,
            startDate: workout.startDate,
            duration: workout.duration,
            activityTypeName: Self.activity_type_name(workout.workoutActivityType),
            sourceName: workout.sourceRevision.source.name,
            distanceMeters: distance,
            avgPaceSecPerKm: avgPace,
            minHeartRate: hrStats.min,
            avgHeartRate: hrStats.avg,
            maxHeartRate: hrStats.max,
            activeEnergyKcal: energy,
            routePoints: [],
            heartRateSamples: [],
            vo2maxMlPerKgMin: nil,
            gpsMeanAccuracyMeters: nil,
            gpsWorstAccuracyMeters: nil,
            elevationGainMeters: Self.metadata_number(metadata, key: HKMetadataKeyElevationAscended, unit: .meter()),
            elevationLossMeters: Self.metadata_number(metadata, key: HKMetadataKeyElevationDescended, unit: .meter()),
            name: Self.metadata_string(metadata, key: "activityName"),
            comment: Self.metadata_string(metadata, key: "comments"),
            recordedEndDate: workout.endDate,
            pauseIntervals: Self.pause_intervals(for: workout),
            totalSteps: HKQuantityType.quantityType(forIdentifier: .stepCount).flatMap {
                HealthKitSafeUnits.double_value(statistics[$0]?.sumQuantity(), in: .count())
            },
            totalEnergyKcal: total_energy(in: statistics)
        )
        summary.isIndoor = Self.indoor(workout)
        return summary
    }

    /// Vrai si l'activité a été enregistrée par une autre source que cette application
    /// (l'app iOS ou son app watch écrivent toutes deux des HKWorkout).
    private static func is_foreign_source(_ workout: HKWorkout) -> Bool {
        var foreign = true
        let mainBundleID = Bundle.main.bundleIdentifier ?? ""
        // L'app watch est en cible unique : son bundle ID est « <main>.watchapp ».
        // Avec l'ancien suffixe (.watchkitapp.watchkit-extension) les séances iWorkout
        // étaient réimportées comme activités externes → doublons (IW-01-C01).
        let watchBundleID = mainBundleID + ".watchapp"
        let source = workout.sourceRevision.source
        let bundleID = source.bundleIdentifier
        let name = source.name.lowercased()
        if bundleID == mainBundleID || bundleID == watchBundleID || name == "iworkout" {
            foreign = false
        }
        return foreign
    }

    /// Rassemble les sections au fur et à mesure et les publie une par une.
    private actor Assembly {
        private(set) var reading: WorkoutReading
        private let publish: Progress?

        init(_ workout: HealthWorkout, publish: Progress?) {
            reading = WorkoutReading(workout: workout)
            self.publish = publish
        }

        func finish(_ section: WorkoutSection, _ apply: @Sendable (inout HealthWorkout) -> Void) async {
            guard !Task.isCancelled else { return }
            apply(&reading.workout)
            reading.loaded.insert(section)
            await publish?(reading)
        }

        func fail(_ section: WorkoutSection) async {
            guard !Task.isCancelled else { return }
            reading.failed.insert(section)
            await publish?(reading)
        }
    }

    /// Lit toutes les séries en parallèle. Une série absente reste vide ; une série dont la
    /// lecture échoue est signalée comme telle et n'interrompt pas les autres.
    private func read(_ workout: HKWorkout, sections: Set<WorkoutSection> = Set(WorkoutSection.allCases), progress: Progress?) async -> WorkoutReading {
        let summary = make_summary(workout)
        let assembly = Assembly(summary, publish: progress)
        await progress?(WorkoutReading(workout: summary))

        func section<Value: Sendable>(_ section: WorkoutSection, _ load: @escaping @Sendable () async throws -> Value,
                                      _ apply: @escaping @Sendable (inout HealthWorkout, Value) -> Void) -> @Sendable () async -> Void {
            guard sections.contains(section) else { return {} }
            return {
                do {
                    let value = try await load()
                    await assembly.finish(section) { apply(&$0, value) }
                } catch {
                    await assembly.fail(section)
                }
            }
        }
        func samples(_ identifier: HKQuantityTypeIdentifier, _ unit: String) -> @Sendable () async throws -> [MetricSample] {
            { SampleSeriesMath.flatten_intervals(try await self.fetch_quantity_intervals(identifier, unit: HKUnit(from: unit), workout: workout)) }
        }

        let jobs: [@Sendable () async -> Void] = [
            section(.heart, samples(.heartRate, "count/min")) { $0.heartRateSamples = $1 },
            section(.route, { try await self.fetch_route_points(for: workout) }) { result, points in
                Self.apply_route(points, of: workout, to: &result)
            },
            section(.distance, {
                try await self.reconciled_cumulative_series(.distanceWalkingRunning, unit: .meter(),
                                                            workout: workout, declaredTotal: summary.distanceMeters)
            }) { $0.distanceSamples = $1 },
            section(.steps, {
                try await self.reconciled_cumulative_series(.stepCount, unit: .count(), workout: workout, declaredTotal: summary.totalSteps)
            }) { $0.stepCountSamples = $1 },
            section(.power, samples(.runningPower, "W")) { $0.powerSamples = $1 },
            section(.speed, samples(.runningSpeed, "m/s")) { $0.runningSpeedSamples = $1 },
            section(.stride, samples(.runningStrideLength, "m")) { $0.strideLengthSamples = $1 },
            section(.contact, samples(.runningGroundContactTime, "ms")) { $0.groundContactTimeMsSamples = $1 },
            // Stockée en centimètres dans l'app, comme dans Santé et Fitness.
            section(.oscillation, samples(.runningVerticalOscillation, "cm")) { $0.verticalOscillationCmSamples = $1 },
            section(.energy, {
                try await self.fetch_quantity_intervals(.activeEnergyBurned, unit: .kilocalorie(), workout: workout)
            }) { result, raw in
                var intervals: [EnergyInterval] = []
                var last = workout.startDate
                for item in raw.sorted(by: { $0.start < $1.start }) {
                    guard item.value.isFinite, item.value >= 0, item.start >= last, item.end >= item.start, item.end <= workout.endDate else { continue }
                    intervals.append(EnergyInterval(start: item.start, end: item.end, kilocalories: item.value))
                    last = item.end
                }
                result.activeEnergyIntervals = intervals.isEmpty ? nil : intervals
            },
            section(.vo2max, { try await self.fetch_vo2max(for: workout) }) { result, value in
                result.vo2maxMlPerKgMin = value?.valueMlPerKgMin
                result.vo2maxSampleDate = value?.date
            }
        ]
        await withTaskGroup(of: Void.self) { group in
            for job in jobs { group.addTask { await job() } }
        }
        return await assembly.reading
    }

    /// Tracé et ce qui en découle : précision et météo déclarée par la source.
    static func apply_route(_ points: [GPSSample], of workout: HKWorkout, to result: inout HealthWorkout) {
        result.routePoints = points
        let quality = points.count >= 2 ? GPSQualityAssessor.assess(points: points, rejectedCount: 0, gaps: []) : nil
        result.gpsMeanAccuracyMeters = quality?.meanAccuracy
        result.gpsWorstAccuracyMeters = quality?.worstAccuracy
        result.weatherMetadata = weather_from_metadata(workout.metadata ?? [:], start: workout.startDate, routePoints: points)
    }

    // MARK: - Métadonnées et séries étendues (IW-UI-01-C02)

    /// Valeur numérique d'une métadonnée d'activité (nil si absente ou non numérique).
    static func metadata_number(_ metadata: [String: Any], key: String, unit: HKUnit) -> Double? {
        if let quantity = metadata[key] as? HKQuantity {
            return HealthKitSafeUnits.double_value(quantity, in: unit)
        }
        if let number = metadata[key] as? NSNumber, number.doubleValue.isFinite {
            return number.doubleValue
        }
        return nil
    }

    /// Les événements système portent les dates réelles des pauses.
    static func pause_intervals(for workout: HKWorkout) -> [PauseInterval] {
        var result: [PauseInterval] = []
        var pausedSince: Date?
        let events = (workout.workoutEvents ?? []).sorted { $0.dateInterval.start < $1.dateInterval.start }
        for event in events {
            let time = max(workout.startDate, min(workout.endDate, event.dateInterval.start))
            switch event.type {
            case .pause, .motionPaused:
                if pausedSince == nil { pausedSince = time }
            case .resume, .motionResumed:
                if let start = pausedSince, time > start {
                    result.append(PauseInterval(start: start, end: time))
                }
                pausedSince = nil
            default:
                break
            }
        }
        if let start = pausedSince, workout.endDate > start {
            result.append(PauseInterval(start: start, end: workout.endDate))
        }
        return result
    }

    /// Valeur texte d'une métadonnée d'activité (nil si absente).
    static func metadata_string(_ metadata: [String: Any], key: String) -> String? {
        var result: String?
        if let value = metadata[key] as? String {
            result = value
        }
        return result
    }

    /// Météo déclarée dans les métadonnées de l'activité (IW-UI-01-C02).
    /// IW-UI-01-C04 §12 : les clés officielles HealthKit
    /// (HKMetadataKeyWeatherTemperature / HKMetadataKeyWeatherHumidity, écrites par
    /// l'app Exercice d'Apple) sont lues en priorité ; les clés tierces restent
    /// en repli. Sans température ni position, renvoie nil : jamais un zéro fictif.
    static func weather_from_metadata(_ metadata: [String: Any], start: Date, routePoints: [GPSSample]) -> WeatherSnapshot? {
        var result: WeatherSnapshot?
        let location = routePoints.first
        let temperatureKeys = [HKMetadataKeyWeatherTemperature, "temperature", "Temperature", "temperatureCelsius", "temp_c"]
        let humidityKeys = [HKMetadataKeyWeatherHumidity, "humidity", "Humidity", "relativeHumidity", "humidityPercent"]
        if let location, let temperature = first_number(metadata, keys: temperatureKeys, unit: .degreeCelsius()) {
            var humidity: Double?
            if let quantity = metadata[HKMetadataKeyWeatherHumidity] as? HKQuantity {
                if let fraction = HealthKitSafeUnits.double_value(quantity, in: .percent()), (0...1).contains(fraction) {
                    humidity = fraction
                }
            } else if let rawHumidity = first_number(metadata, keys: humidityKeys, unit: .percent()) {
                // Certaines sources tierces déclarent un nombre 0...100.
                let fraction = rawHumidity <= 1 ? rawHumidity : rawHumidity / 100.0
                if (0...1).contains(fraction) { humidity = fraction }
            }
            let conditionName = first_string(metadata, keys: ["condition", "conditions", "weatherCondition", "conditionCode"])
            result = WeatherSnapshot(
                observedAt: start,
                fetchedAt: Date(),
                latitude: location.latitude,
                longitude: location.longitude,
                temperatureCelsius: temperature,
                apparentTemperatureCelsius: temperature,
                humidity: humidity,
                conditionCode: conditionName ?? "unknown",
                symbolName: symbol_for_condition(conditionName),
                source: .healthKitMetadata
            )
        }
        return result
    }

    private static func first_number(_ metadata: [String: Any], keys: [String], unit: HKUnit) -> Double? {
        for key in keys {
            if let value = metadata_number(metadata, key: key, unit: unit) {
                return value
            }
        }
        return nil
    }

    private static func first_string(_ metadata: [String: Any], keys: [String]) -> String? {
        var result: String?
        for key in keys {
            if let value = metadata[key] as? String {
                result = value
                break
            }
        }
        return result
    }

    /// Symbole SF correspondant à une condition déclarée (texte libre, insensible à la casse).
    static func symbol_for_condition(_ conditionName: String?) -> String {
        var symbol = "cloud"
        if let conditionName {
            let normalized = conditionName.lowercased()
            if normalized.contains("rain") || normalized.contains("pluie") {
                symbol = "cloud.rain"
            } else if normalized.contains("snow") || normalized.contains("neige") {
                symbol = "cloud.snow"
            } else if normalized.contains("thunder") || normalized.contains("orage") || normalized.contains("éclair") {
                symbol = "cloud.bolt.rain"
            } else if normalized.contains("fog") || normalized.contains("brouillard") || normalized.contains("brume") {
                symbol = "cloud.fog"
            } else if normalized.contains("clear") || normalized.contains("soleil") || normalized.contains("dégagé") || normalized.contains("dégage") {
                symbol = "sun.max"
            } else if normalized.contains("partly") || normalized.contains("nuageux") || normalized.contains("partiel") {
                symbol = "cloud.sun"
            }
        }
        return symbol
    }

    /// Échantillons bruts (début, fin, valeur) d'un type quantité sur une fenêtre.
    /// Les échantillons condensés (endDate > startDate) sont conservés comme intervalles.
    /// Une erreur est transmise à l'appelant : elle ne doit pas passer pour une absence de mesure.
    private func fetch_quantity_intervals(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout) async throws -> [SampleSeriesMath.RawIntervalSample] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let predicate = HKQuery.predicateForObjects(from: workout)
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: quantityType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        try Task.checkCancellation()
        // Des producteurs associent seulement une partie des quantités au
        // workout. Compléter aussi les associations partielles avec les
        // échantillons du même producteur dans la fenêtre de cette séance.
        let range = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate,
                                                options: [.strictStartDate, .strictEndDate])
        let fallback = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: quantityType, predicate: range)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        // Les deux lectures ne dépendent pas l'une de l'autre : elles partent ensemble.
        async let nearby = try? fallback.result(for: store)
        var samples = try await descriptor.result(for: store)
        let associatedIDs = Set(samples.map(\.uuid))
        let extra = (await nearby ?? []).filter {
            !associatedIDs.contains($0.uuid) &&
            $0.sourceRevision.source.bundleIdentifier == workout.sourceRevision.source.bundleIdentifier
        }
        try Task.checkCancellation()
        samples.append(contentsOf: extra)
        samples.sort { $0.startDate < $1.startDate }
        // Un HKQuantitySample condensé contient une série de quantités.
        // Sa quantity seule représente un agrégat. Lire les quantités internes
        // avant de préparer les courbes et les compteurs.
        let condensed = samples.filter { $0.endDate > $0.startDate }
        var expanded: [UUID: [SampleSeriesMath.RawIntervalSample]] = [:]
        if !condensed.isEmpty {
            let ids = condensed.map { HKQuery.predicateForObject(with: $0.uuid) }
            let series = HKQuantitySeriesSampleQueryDescriptor(
                predicate: .quantitySample(type: quantityType, predicate: NSCompoundPredicate(orPredicateWithSubpredicates: ids)),
                options: [.includeSample]
            )
            do {
                for try await item in series.results(for: store) {
                    try Task.checkCancellation()
                    if let id = item.sample?.uuid, let value = HealthKitSafeUnits.double_value(item.quantity, in: unit) {
                        expanded[id, default: []].append(.init(start: item.dateInterval.start, end: item.dateInterval.end, value: value))
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Une série illisible conserve son échantillon agrégé.
            }
        }
        var result: [SampleSeriesMath.RawIntervalSample] = []
        for sample in samples {
            if let values = expanded[sample.uuid], !values.isEmpty {
                result.append(contentsOf: values)
            } else if let value = HealthKitSafeUnits.double_value(sample.quantity, in: unit) {
                result.append(.init(start: sample.startDate, end: sample.endDate, value: value))
            }
        }
        return result
    }

    private func reconciled_cumulative_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout, declaredTotal: Double?) async throws -> [MetricSample] {
        async let detailed = cumulative_series(identifier, unit: unit, workout: workout)
        let minutes = await minute_totals(HKQuantityType(identifier), unit: unit, workout: workout)
        return Self.best_counter(identifier, minutes: minutes, detailed: try await detailed, declared: declaredTotal)
    }

    /// HealthKit résout les séries condensées et les chevauchements lors du calcul
    /// des sommes. Une somme par minute conserve les intervalles réellement mesurés.
    func minute_totals(_ type: HKQuantityType, unit: HKUnit, workout: HKWorkout) async -> [MetricSample] {
        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: HKQuery.predicateForObjects(from: workout),
            options: .cumulativeSum,
            anchorDate: workout.startDate,
            intervalComponents: DateComponents(minute: 1)
        )
        let start = workout.startDate
        let end = workout.endDate
        return await withCheckedContinuation { continuation in
            query.initialResultsHandler = { _, collection, _ in
                var result: [MetricSample] = []
                var count = 0.0
                collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                    guard statistics.startDate < end,
                          let value = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: unit),
                          value.isFinite, value >= 0 else { return }
                    if result.isEmpty && statistics.startDate <= start {
                        result.append(MetricSample(timestamp: start, value: 0))
                    }
                    count += value
                    result.append(MetricSample(timestamp: min(end, statistics.endDate), value: count))
                }
                continuation.resume(returning: result)
            }
            store.execute(query)
        }
    }

    /// Un import peut contenir des associations partielles. Retenir la série
    /// dont le total est le plus proche de celui déclaré par la séance.
    static func best_counter(_ identifier: HKQuantityTypeIdentifier, minutes: [MetricSample], detailed: [MetricSample], declared: Double?) -> [MetricSample] {
        guard let total = declared, total.isFinite, total > 0 else { return minutes.isEmpty ? detailed : minutes }
        return [minutes, detailed].filter { !$0.isEmpty }.min { lhs, rhs in
            let a = abs((lhs.last?.value ?? 0) - total)
            let b = abs((rhs.last?.value ?? 0) - total)
            // À total équivalent, préserver les points datés au lieu d'imposer
            // des moyennes à la minute, notamment sur 100 et 200 mètres.
            if identifier == .distanceWalkingRunning && abs(a - b) < 0.01 { return lhs.count > rhs.count }
            return a < b
        } ?? []
    }

    /// HealthKit fournit la somme des quantités cumulatives de chaque intervalle,
    /// pas un compteur absolu. Intégrer ces incréments à leur date de fin.
    private func cumulative_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout) async throws -> [MetricSample] {
        let intervals = try await fetch_quantity_intervals(identifier, unit: unit, workout: workout)
        return SampleSeriesMath.cumulative_count_series(intervals, includeInitialZero: true)
    }

    /// VO2max calculé par la source pour cette activité, en mL/(kg·min) (nil si absent).
    private func fetch_vo2max(for workout: HKWorkout) async throws -> VO2maxSelector.Sample? {
        guard let type = HKQuantityType.quantityType(forIdentifier: .vo2Max) else { return nil }
        let reference = workout.endDate
        let window = VO2maxSelector.defaultWindowSeconds
        let predicate = NSPredicate(format: "startDate >= %@ AND startDate <= %@",
                                    argumentArray: [reference.addingTimeInterval(-window), reference.addingTimeInterval(window)])
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: nil
        )
        let values = try await descriptor.result(for: store).compactMap { sample -> VO2maxSelector.Sample? in
            guard let value = HealthKitSafeUnits.double_value(sample.quantity, in: Self.vo2max_unit) else { return nil }
            return VO2maxSelector.Sample(date: sample.startDate, valueMlPerKgMin: value)
        }
        return VO2maxSelector.select(samples: values, reference: reference)
    }

    // MARK: - Statistiques embarquées sur le HKWorkout

    /// Somme des distances enregistrées sur l'activité (mètres).
    /// Les identifiants HealthKit sont préfixés (« HKQuantityTypeIdentifierDistance… »).
    private func sum_meters(in statistics: [HKQuantityType : HKStatistics], activity: HKWorkoutActivityType) -> Double? {
        let preferred: HKQuantityTypeIdentifier?
        switch activity {
        case .running, .walking, .hiking: preferred = .distanceWalkingRunning
        case .cycling: preferred = .distanceCycling
        case .swimming: preferred = .distanceSwimming
        default: preferred = nil
        }
        if let preferred, let type = HKQuantityType.quantityType(forIdentifier: preferred),
           let quantity = statistics[type]?.sumQuantity() {
            return HealthKitSafeUnits.double_value(quantity, in: .meter())
        }
        // Ne pas choisir arbitrairement l'une de plusieurs distances différentes.
        let values = statistics.compactMap { type, stats -> Double? in
            guard type.identifier.lowercased().contains("distance") else { return nil }
            return HealthKitSafeUnits.double_value(stats.sumQuantity(), in: .meter())
        }
        return values.count == 1 ? values.first : nil
    }

    /// L'énergie totale exige les deux composantes mesurées sur le workout.
    private func total_energy(in statistics: [HKQuantityType: HKStatistics]) -> Double? {
        guard let active = sum_kcal(in: statistics),
              let basalType = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned),
              let basal = HealthKitSafeUnits.double_value(statistics[basalType]?.sumQuantity(), in: .kilocalorie()),
              active.isFinite, basal.isFinite, active >= 0, basal >= 0 else { return nil }
        return active + basal
    }

    /// Énergie active enregistrée sur l'activité (kcal).
    private func sum_kcal(in statistics: [HKQuantityType : HKStatistics]) -> Double? {
        var result: Double?
        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           let stats = statistics[energyType],
           let value = stats.sumQuantity() {
            result = HealthKitSafeUnits.double_value(value, in: .kilocalorie())
        }
        return result
    }

    /// Fréquence cardiaque (min/moy/max) enregistrée sur l'activité.
    private func heart_rate_statistics(in statistics: [HKQuantityType : HKStatistics]) -> (min: Double?, avg: Double?, max: Double?) {
        var minBpm: Double?
        var avgBpm: Double?
        var maxBpm: Double?
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
           let stats = statistics[hrType] {
            let unit = HKUnit.count().unitDivided(by: .minute())
            if let value = stats.minimumQuantity() {
                minBpm = HealthKitSafeUnits.double_value(value, in: unit)
            }
            if let value = stats.averageQuantity() {
                avgBpm = HealthKitSafeUnits.double_value(value, in: unit)
            }
            if let value = stats.maximumQuantity() {
                maxBpm = HealthKitSafeUnits.double_value(value, in: unit)
            }
        }
        return (minBpm, avgBpm, maxBpm)
    }

    // MARK: - Requêtes complémentaires

    /// Tracé GPS enregistré sur la route de l'activité (vide si aucune route).
    private func fetch_route_points(for workout: HKWorkout) async throws -> [GPSSample] {
        let descriptor = HKSampleQueryDescriptor<HKWorkoutRoute>(
            predicates: [HKSamplePredicate.workoutRoute(HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [], limit: nil
        )
        var points: [GPSSample] = []
        for route in try await descriptor.result(for: store) { points += try await locations(route) }
        return TrackSeries.normalized_points(points)
    }

    func locations(_ route: HKWorkoutRoute) async throws -> [GPSSample] {
        var points: [GPSSample] = []
        for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
            try Task.checkCancellation()
            points.append(GPSSample(
                timestamp: location.timestamp,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                altitude: location.altitude,
                horizontalAccuracy: location.horizontalAccuracy,
                speedMs: location.speed,
                verticalAccuracy: location.verticalAccuracy
            ))
        }
        return points
    }

    // MARK: - Noms d'activité

    /// Nom français courant du type d'activité (l'enum SDK ne fournit pas de nom localisé).
    static func activity_type_name(_ type: HKWorkoutActivityType) -> String {
        var name = "Activité"
        switch type {
        case .running:
            name = "Course"
        case .walking:
            name = "Marche"
        case .cycling:
            name = "Cyclisme"
        case .swimming:
            name = "Natation"
        case .hiking:
            name = "Randonnée"
        case .climbing:
            name = "Escalade"
        case .traditionalStrengthTraining:
            name = "Renforcement musculaire"
        case .functionalStrengthTraining:
            name = "Entraînement fonctionnel"
        case .coreTraining:
            name = "Renforcement du centre"
        case .crossTraining:
            name = "Cross-training"
        case .yoga:
            name = "Yoga"
        case .elliptical:
            name = "Elliptique"
        case .rowing:
            name = "Aviron"
        case .stairClimbing:
            name = "Montée d'escaliers"
        case .trackAndField:
            name = "Athlétisme"
        default:
            name = "Activité"
        }
        return name
    }
}
