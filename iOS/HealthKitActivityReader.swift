import Foundation
import HealthKit
import iWorkoutShared

/// Lecture des activités récentes depuis l'app Santé (sources autres que cette
/// application, par exemple l'application native de l'Apple Watch).
@MainActor
public final class HealthKitActivityReader {

    private let store = HKHealthStore()

    /// Unité canonique du VO2max : millilitres par kilogramme par minute (unité stockée par Apple).
    private static let vo2max_unit = HKUnit(from: "mL/(kg*min)")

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

    /// Catalogue léger de toutes les courses, indépendamment de la pagination.
    /// Aucune requête de route/FC détaillée ni écriture de séance.
    public func fetch_running_summaries() async throws -> [HealthWorkout] {
        let predicate = HKQuery.predicateForWorkouts(with: .running)
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [HKSamplePredicate.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: nil
        )
        let workouts = try await descriptor.result(for: store)
        var summaries = workouts.filter { Self.is_foreign_source($0) }.map { make_summary($0) }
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

    /// Ré-import d'une activité PRÉCISE par identifiant HealthKit (backfill des
    /// séances importées, IW-UI-01-C04 §10) : fenêtre étroite autour de la date
    /// de la séance, correspondance sur l'identifiant exact (nil si absente).
    public func fetch_workout(uuid: String, near date: Date) async -> HealthWorkout? {
        guard HealthKitAuthorization.is_available(), let id = UUID(uuidString: uuid) else { return nil }
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [HKSamplePredicate.workout(HKQuery.predicateForObject(with: id))],
            sortDescriptors: [],
            limit: 1
        )
        do {
            if let workout = try await descriptor.result(for: store).first {
                return await make_health_workout(workout)
            }
        } catch {
            // Activité non lisible : ne pas importer le résumé comme détail complet.
        }
        return nil
    }

    /// Lit uniquement le parcours pour la miniature d'une activité Santé.
    public func fetch_route(uuid: String) async -> [GPSSample] {
        guard HealthKitAuthorization.is_available(), let id = UUID(uuidString: uuid) else { return [] }
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [HKSamplePredicate.workout(HKQuery.predicateForObject(with: id))],
            sortDescriptors: [], limit: 1
        )
        guard let workout = try? await descriptor.result(for: store).first else { return [] }
        return await fetch_route_points(for: workout)
    }

    /// Résumé d'une activité pour la liste paginée : statistiques embarquées
    /// sur le HKWorkout (distance, énergie, FC) sans aucune requête
    /// complémentaire — courbe cardio, tracé GPS et séries sont chargés à
    /// l'ouverture de la fiche (fetch_workout).
    private func make_summary(_ workout: HKWorkout) -> HealthWorkout {
        let statistics = workout.allStatistics
        let distance = sum_meters(in: statistics, activity: workout.workoutActivityType)
        let energy = sum_kcal(in: statistics)
        let hrStats = heart_rate_statistics(in: statistics)
        var avgPace: Double?
        if let distance, distance > 0, workout.duration > 0 {
            avgPace = workout.duration / (distance / 1000.0)
        }
        return HealthWorkout(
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
            recordedEndDate: workout.endDate,
            totalSteps: HKQuantityType.quantityType(forIdentifier: .stepCount).flatMap {
                HealthKitSafeUnits.double_value(statistics[$0]?.sumQuantity(), in: .count())
            },
            totalEnergyKcal: total_energy(in: statistics)
        )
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

    /// Construit le modèle d'activité : statistiques embarquées sur le HKWorkout,
    /// courbe cardio, tracé GPS, VO2max, précision GPS, séries de course complètes
    /// et métadonnées dénivelé/météo (IW-UI-01-C02). Chaque série absente reste vide.
    private func make_health_workout(_ workout: HKWorkout) async -> HealthWorkout {
        let statistics = workout.allStatistics
        let distance = sum_meters(in: statistics, activity: workout.workoutActivityType)
        let energy = sum_kcal(in: statistics)
        let totalSteps = HKQuantityType.quantityType(forIdentifier: .stepCount).flatMap {
            HealthKitSafeUnits.double_value(statistics[$0]?.sumQuantity(), in: .count())
        }
        let hrStats = heart_rate_statistics(in: statistics)
        let hrSamples = await fetch_heart_rate_samples(for: workout)
        let rawEnergy = await fetch_quantity_intervals(.activeEnergyBurned, unit: .kilocalorie(), workout: workout)
        var energyIntervals: [EnergyInterval] = []
        var energyEnd = workout.startDate
        for item in rawEnergy.sorted(by: { $0.start < $1.start }) {
            guard item.value.isFinite, item.value >= 0, item.start >= energyEnd,
                  item.end >= item.start, item.end <= workout.endDate else { continue }
            energyIntervals.append(EnergyInterval(start: item.start, end: item.end, kilocalories: item.value))
            energyEnd = item.end
        }
        let routePoints = await fetch_route_points(for: workout)
        let vo2max = await fetch_vo2max(for: workout)
        let quality = gps_quality(routePoints)
        // Métadonnées déclarées par la source (dénivelé, nom, commentaire, météo) ; nil si absentes.
        let metadata = workout.metadata ?? [:]
        let elevationAscended = Self.metadata_number(metadata, key: HKMetadataKeyElevationAscended, unit: .meter())
        let elevationDescended = Self.metadata_number(metadata, key: HKMetadataKeyElevationDescended, unit: .meter())
        // Clés non exposées comme constantes par le SDK : littéraux officiels
        // (absents → nil, jamais inventés).
        let activityName = Self.metadata_string(metadata, key: "activityName")
        let comment = Self.metadata_string(metadata, key: "comments")
        let weatherMetadata = Self.weather_from_metadata(metadata, start: workout.startDate, routePoints: routePoints)
        // Séries de course réellement présentes dans HealthKit (vides sinon).
        let runningSpeed = await flatten_series(.runningSpeed, unit: HKUnit.meter().unitDivided(by: .second()), workout: workout)
        let power = await flatten_series(.runningPower, unit: HKUnit.watt(), workout: workout)
        let strideLength = await flatten_series(.runningStrideLength, unit: HKUnit.meter(), workout: workout)
        // Unités canoniques sans fabrique dédiée : chaînes « ms » et « mm » (précédent hrv_sdnn_ms).
        let groundContactMs = await flatten_series(.runningGroundContactTime, unit: HKUnit(from: "ms"), workout: workout)
        let verticalOscillationMm = await flatten_series(.runningVerticalOscillation, unit: HKUnit(from: "mm"), workout: workout)
        let steps = await reconciled_cumulative_series(.stepCount, unit: .count(), workout: workout, declaredTotal: totalSteps)
        let distanceSeries = await reconciled_cumulative_series(.distanceWalkingRunning, unit: .meter(), workout: workout, declaredTotal: distance)
        // L'oscillation verticale est stockée en mm ; affichée en cm.
        var verticalOscillationCm: [MetricSample] = []
        for sample in verticalOscillationMm {
            verticalOscillationCm.append(MetricSample(timestamp: sample.timestamp, value: sample.value / 10.0))
        }

        var avgPace: Double?
        if let distance, distance > 0, workout.duration > 0 {
            avgPace = workout.duration / (distance / 1000.0)
        }

        var result = HealthWorkout(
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
            routePoints: routePoints,
            heartRateSamples: hrSamples,
            vo2maxMlPerKgMin: vo2max?.valueMlPerKgMin,
            gpsMeanAccuracyMeters: quality?.meanAccuracy,
            gpsWorstAccuracyMeters: quality?.worstAccuracy,
            elevationGainMeters: elevationAscended,
            elevationLossMeters: elevationDescended,
            runningSpeedSamples: runningSpeed,
            powerSamples: power,
            strideLengthSamples: strideLength,
            groundContactTimeMsSamples: groundContactMs,
            verticalOscillationCmSamples: verticalOscillationCm,
            stepCountSamples: steps,
            distanceSamples: distanceSeries,
            weatherMetadata: weatherMetadata,
            name: activityName,
            comment: comment,
            recordedEndDate: workout.endDate,
            pauseIntervals: Self.pause_intervals(for: workout),
            vo2maxSampleDate: vo2max?.date,
            totalSteps: totalSteps,
            totalEnergyKcal: total_energy(in: statistics)
        )
        result.activeEnergyIntervals = energyIntervals.isEmpty ? nil : energyIntervals
        return result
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
    private func fetch_quantity_intervals(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout) async -> [SampleSeriesMath.RawIntervalSample] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let predicate = HKQuery.predicateForObjects(from: workout)
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: quantityType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        var samples = (try? await descriptor.result(for: store)) ?? []
        // Des producteurs associent seulement une partie des quantités au
        // workout. Compléter aussi les associations partielles avec les
        // échantillons du même producteur dans la fenêtre de cette séance.
        let range = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate,
                                                options: [.strictStartDate, .strictEndDate])
        let fallback = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: quantityType, predicate: range)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        let associatedIDs = Set(samples.map(\.uuid))
        let extra = ((try? await fallback.result(for: store)) ?? []).filter {
            !associatedIDs.contains($0.uuid) &&
            $0.sourceRevision.source.bundleIdentifier == workout.sourceRevision.source.bundleIdentifier
        }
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
                    if let id = item.sample?.uuid, let value = HealthKitSafeUnits.double_value(item.quantity, in: unit) {
                        expanded[id, default: []].append(.init(start: item.dateInterval.start, end: item.dateInterval.end, value: value))
                    }
                }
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

    private func flatten_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout) async -> [MetricSample] {
        let intervals = await fetch_quantity_intervals(identifier, unit: unit, workout: workout)
        return SampleSeriesMath.flatten_intervals(intervals)
    }

    /// HealthKit résout les séries condensées et les chevauchements lors du calcul
    /// des sommes. Une somme par minute conserve les intervalles réellement mesurés.
    private func reconciled_cumulative_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout, declaredTotal: Double?) async -> [MetricSample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: HKQuery.predicateForObjects(from: workout),
            options: .cumulativeSum,
            anchorDate: workout.startDate,
            intervalComponents: DateComponents(minute: 1)
        )
        let start = workout.startDate
        let end = workout.endDate
        let buckets: [MetricSample] = await withCheckedContinuation { continuation in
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
        let raw = await cumulative_series(identifier, unit: unit, workout: workout)
        guard let total = declaredTotal, total.isFinite, total > 0 else {
            return buckets.isEmpty ? raw : buckets
        }
        // Un import peut contenir des associations partielles. Retenir la série
        // dont le total est le plus proche de celui déclaré par la séance.
        let candidates = [buckets, raw].filter { !$0.isEmpty }
        return candidates.min { abs(($0.last?.value ?? 0) - total) < abs(($1.last?.value ?? 0) - total) } ?? []
    }

    /// HealthKit fournit la somme des quantités cumulatives de chaque intervalle,
    /// pas un compteur absolu. Intégrer ces incréments à leur date de fin.
    private func cumulative_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, workout: HKWorkout) async -> [MetricSample] {
        let intervals = await fetch_quantity_intervals(identifier, unit: unit, workout: workout)
        return SampleSeriesMath.cumulative_count_series(intervals, includeInitialZero: true)
    }

    /// Précision GPS du tracé (moyenne et pire valeur), via l'évaluateur partagé.
    private func gps_quality(_ points: [GPSSample]) -> GPSQualityReport? {
        var report: GPSQualityReport?
        if points.count >= 2 {
            report = GPSQualityAssessor.assess(points: points, rejectedCount: 0, gaps: [])
        }
        return report
    }

    /// VO2max calculé par la source pour cette activité, en mL/(kg·min) (nil si absent).
    private func fetch_vo2max(for workout: HKWorkout) async -> VO2maxSelector.Sample? {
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
        do {
            let samples = try await descriptor.result(for: store)
            let values = samples.compactMap { sample -> VO2maxSelector.Sample? in
                guard let value = HealthKitSafeUnits.double_value(sample.quantity, in: Self.vo2max_unit) else { return nil }
                return VO2maxSelector.Sample(date: sample.startDate, valueMlPerKgMin: value)
            }
            return VO2maxSelector.select(samples: values, reference: reference)
        } catch {
            return nil
        }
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

    /// Courbe de fréquence cardiaque pendant l'activité (bpm, chronologique).
    private func fetch_heart_rate_samples(for workout: HKWorkout) async -> [MetricSample] {
        let values = await fetch_quantity_intervals(.heartRate, unit: HKUnit.count().unitDivided(by: .minute()), workout: workout)
        return SampleSeriesMath.flatten_intervals(values)
    }

    /// Tracé GPS enregistré sur la route de l'activité (vide si aucune route).
    private func fetch_route_points(for workout: HKWorkout) async -> [GPSSample] {
        var points: [GPSSample] = []
        do {
            let routePredicate = HKSamplePredicate.workoutRoute(
                HKQuery.predicateForObjects(from: workout)
            )
            let routeDescriptor = HKSampleQueryDescriptor<HKWorkoutRoute>(
                predicates: [routePredicate],
                sortDescriptors: [],
                limit: nil
            )
            let routes = try await routeDescriptor.result(for: store)
            for route in routes {
                let locations = HKWorkoutRouteQueryDescriptor(route).results(for: store)
                for try await location in locations {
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
            }
        } catch {
            // Aucune route lisible : le tracé reste vide.
        }
        return TrackSeries.normalized_points(points)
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
