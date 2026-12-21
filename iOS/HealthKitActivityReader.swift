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

    /// Pagination VRAIE des requêtes HealthKit : les `limit` activités les plus
    /// récentes (`before` = nil) ou celles datées au plus tard à la borne de la
    /// page précédente (borne inclusive — les éventuels doublons sont écartés
    /// en aval par identifiant UUID). Résumés uniquement : aucune requête
    /// complémentaire, le détail est chargé à l'ouverture de la fiche.
    public func fetch_activity_page(before: Date?, limit: Int) async -> ActivityPage {
        var result: [HealthWorkout] = []
        var rawCount = 0
        var nextCursor: Date?
        if HealthKitAuthorization.is_available() {
            let predicate: HKSamplePredicate<HKWorkout>
            if let before {
                // Format argumentArray : les Date ne sont pas CVarArg (précédent fetch_heart_rate_samples).
                let timePredicate = NSPredicate(
                    format: "startDate <= %@",
                    argumentArray: [before]
                )
                predicate = HKSamplePredicate.workout(timePredicate)
            } else {
                predicate = HKSamplePredicate.workout(nil)
            }
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [predicate],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                limit: limit
            )
            do {
                let workouts = try await descriptor.result(for: store)
                rawCount = workouts.count
                for workout in workouts {
                    if Self.is_foreign_source(workout) {
                        result.append(make_summary(workout))
                    }
                }
                if let oldest = workouts.last {
                    nextCursor = oldest.startDate
                }
            } catch {
                // Lecture impossible : page vide.
            }
        }
        return ActivityPage(workouts: result, rawCount: rawCount, nextCursor: nextCursor)
    }

    /// Ré-import d'une activité PRÉCISE par identifiant HealthKit (backfill des
    /// séances importées, IW-UI-01-C04 §10) : fenêtre étroite autour de la date
    /// de la séance, correspondance sur l'identifiant exact (nil si absente).
    public func fetch_workout(uuid: String, near date: Date) async -> HealthWorkout? {
        var result: HealthWorkout?
        if HealthKitAuthorization.is_available() {
            let start = date.addingTimeInterval(-86_400)
            let end = date.addingTimeInterval(86_400)
            let timePredicate = NSPredicate(
                format: "startDate >= %@ AND startDate <= %@",
                argumentArray: [start, end]
            )
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [HKSamplePredicate.workout(timePredicate)],
                sortDescriptors: [],
                limit: nil
            )
            do {
                let workouts = try await descriptor.result(for: store)
                for workout in workouts {
                    if workout.uuid.uuidString == uuid {
                        result = await make_health_workout(workout)
                        break
                    }
                }
            } catch {
                // Lecture impossible : activité non retrouvée.
            }
        }
        return result
    }

    /// Résumé d'une activité pour la liste paginée : statistiques embarquées
    /// sur le HKWorkout (distance, énergie, FC) sans aucune requête
    /// complémentaire — courbe cardio, tracé GPS et séries sont chargés à
    /// l'ouverture de la fiche (fetch_workout).
    private func make_summary(_ workout: HKWorkout) -> HealthWorkout {
        let statistics = workout.allStatistics
        let distance = sum_meters(in: statistics)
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
            gpsWorstAccuracyMeters: nil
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
        let distance = sum_meters(in: statistics)
        let energy = sum_kcal(in: statistics)
        let stepTotal = sum_quantity(in: statistics, identifier: .stepCount, unit: HKUnit.count())
        let hrStats = heart_rate_statistics(in: statistics)
        let hrSamples = await fetch_heart_rate_samples(start: workout.startDate, end: workout.endDate)
        let routePoints = await fetch_route_points(for: workout)
        let vo2max = await fetch_vo2max(for: workout)
        let quality = gps_quality(routePoints)
        // Métadonnées déclarées par la source (dénivelé, nom, commentaire, météo) ; nil si absentes.
        let metadata = workout.metadata ?? [:]
        let elevationAscended = Self.metadata_number(metadata, key: HKMetadataKeyElevationAscended)
        let elevationDescended = Self.metadata_number(metadata, key: HKMetadataKeyElevationDescended)
        // Clés non exposées comme constantes par le SDK : littéraux officiels
        // (absents → nil, jamais inventés).
        let activityName = Self.metadata_string(metadata, key: "activityName")
        let comment = Self.metadata_string(metadata, key: "comments")
        let weatherMetadata = Self.weather_from_metadata(metadata, start: workout.startDate, routePoints: routePoints)
        // Séries de course réellement présentes dans HealthKit (vides sinon).
        let runningSpeed = await flatten_series(.runningSpeed, unit: HKUnit.meter().unitDivided(by: .second()), start: workout.startDate, end: workout.endDate)
        let power = await flatten_series(.runningPower, unit: HKUnit.watt(), start: workout.startDate, end: workout.endDate)
        let strideLength = await flatten_series(.runningStrideLength, unit: HKUnit.meter(), start: workout.startDate, end: workout.endDate)
        // Unités canoniques sans fabrique dédiée : chaînes « ms » et « mm » (précédent hrv_sdnn_ms).
        let groundContactMs = await flatten_series(.runningGroundContactTime, unit: HKUnit(from: "ms"), start: workout.startDate, end: workout.endDate)
        let verticalOscillationMm = await flatten_series(.runningVerticalOscillation, unit: HKUnit(from: "mm"), start: workout.startDate, end: workout.endDate)
        let steps = await cumulative_series(.stepCount, unit: HKUnit.count(), declaredTotal: stepTotal, start: workout.startDate, end: workout.endDate)
        let distanceSeries = await cumulative_series(.distanceWalkingRunning, unit: HKUnit.meter(), declaredTotal: distance, start: workout.startDate, end: workout.endDate)
        // L'oscillation verticale est stockée en mm ; affichée en cm.
        var verticalOscillationCm: [MetricSample] = []
        for sample in verticalOscillationMm {
            verticalOscillationCm.append(MetricSample(timestamp: sample.timestamp, value: sample.value / 10.0))
        }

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
            routePoints: routePoints,
            heartRateSamples: hrSamples,
            vo2maxMlPerKgMin: vo2max,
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
            comment: comment
        )
    }

    // MARK: - Métadonnées et séries étendues (IW-UI-01-C02)

    /// Valeur numérique d'une métadonnée d'activité (nil si absente ou non numérique).
    static func metadata_number(_ metadata: [String: Any], key: String) -> Double? {
        var result: Double?
        if let raw = metadata[key] {
            if let number = raw as? NSNumber {
                result = number.doubleValue
            }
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
        if let location, let temperature = first_number(metadata, keys: temperatureKeys) {
            var humidity: Double?
            if let rawHumidity = first_number(metadata, keys: humidityKeys) {
                // Fraction (≤ 1) ou pourcentage (> 1) selon la source.
                if rawHumidity <= 1 {
                    humidity = rawHumidity
                } else {
                    humidity = rawHumidity / 100.0
                }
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

    private static func first_number(_ metadata: [String: Any], keys: [String]) -> Double? {
        var result: Double?
        for key in keys {
            if let raw = metadata[key] as? NSNumber {
                result = raw.doubleValue
                break
            }
        }
        return result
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
    private func fetch_quantity_intervals(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> [SampleSeriesMath.RawIntervalSample] {
        var result: [SampleSeriesMath.RawIntervalSample] = []
        if let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) {
            // Format argumentArray : les Date ne sont pas CVarArg (précédent fetch_heart_rate_samples).
            let timePredicate = NSPredicate(
                format: "startDate >= %@ AND startDate <= %@",
                argumentArray: [start, end]
            )
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [HKSamplePredicate.quantitySample(type: quantityType, predicate: timePredicate)],
                sortDescriptors: [SortDescriptor(\.startDate)],
                limit: nil
            )
            do {
                let samples = try await descriptor.result(for: store)
                for sample in samples {
                    let value = sample.quantity.doubleValue(for: unit)
                    result.append(SampleSeriesMath.RawIntervalSample(start: sample.startDate, end: sample.endDate, value: value))
                }
            } catch {
                // Type non fourni par la source : la série reste vide.
            }
        }
        return result
    }

    /// Série instantanée (vitesse, puissance, biomécanique) : condensés aplatis.
    private func flatten_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> [MetricSample] {
        let intervals = await fetch_quantity_intervals(identifier, unit: unit, start: start, end: end)
        return SampleSeriesMath.flatten_intervals(intervals)
    }

    /// Compteur d'intervalle (pas, distance) : série cumulée réconciliée avec le total déclaré.
    private func cumulative_series(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, declaredTotal: Double?, start: Date, end: Date) async -> [MetricSample] {
        let intervals = await fetch_quantity_intervals(identifier, unit: unit, start: start, end: end)
        return SampleSeriesMath.cumulative_series_reconciled(intervals, declaredTotal: declaredTotal)
    }

    /// Somme d'une quantité enregistrée sur l'activité (statistiques embarquées).
    private func sum_quantity(in statistics: [HKQuantityType : HKStatistics], identifier: HKQuantityTypeIdentifier, unit: HKUnit) -> Double? {
        var result: Double?
        if let quantityType = HKQuantityType.quantityType(forIdentifier: identifier),
           let stats = statistics[quantityType],
           let value = stats.sumQuantity() {
            result = value.doubleValue(for: unit)
        }
        return result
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
    private func fetch_vo2max(for workout: HKWorkout) async -> Double? {
        var result: Double?
        if let vo2maxType = HKQuantityType.quantityType(forIdentifier: .vo2Max) {
            // Fenêtre élargie de part et d'autre : l'estimation est horodatée à la fin de l'effort.
            let start = workout.startDate.addingTimeInterval(-120)
            let end = workout.endDate.addingTimeInterval(120)
            let timePredicate = NSPredicate(
                format: "startDate >= %@ AND startDate <= %@",
                argumentArray: [start, end]
            )
            let predicate = HKSamplePredicate.quantitySample(type: vo2maxType, predicate: timePredicate)
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [predicate],
                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
                limit: 1
            )
            do {
                let samples = try await descriptor.result(for: store)
                if let sample = samples.first {
                    result = sample.quantity.doubleValue(for: Self.vo2max_unit)
                }
            } catch {
                // Aucune estimation de VO2max pour cette activité.
            }
        }
        return result
    }

    // MARK: - Statistiques embarquées sur le HKWorkout

    /// Somme des distances enregistrées sur l'activité (mètres).
    /// Les identifiants HealthKit sont préfixés (« HKQuantityTypeIdentifierDistance… »).
    private func sum_meters(in statistics: [HKQuantityType : HKStatistics]) -> Double? {
        var result: Double?
        for (type, stats) in statistics {
            if type.identifier.lowercased().contains("distance") {
                if let value = stats.sumQuantity() {
                    result = value.doubleValue(for: .meter())
                }
                break
            }
        }
        return result
    }

    /// Énergie active enregistrée sur l'activité (kcal).
    private func sum_kcal(in statistics: [HKQuantityType : HKStatistics]) -> Double? {
        var result: Double?
        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           let stats = statistics[energyType],
           let value = stats.sumQuantity() {
            result = value.doubleValue(for: .kilocalorie())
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
                minBpm = value.doubleValue(for: unit)
            }
            if let value = stats.averageQuantity() {
                avgBpm = value.doubleValue(for: unit)
            }
            if let value = stats.maximumQuantity() {
                maxBpm = value.doubleValue(for: unit)
            }
        }
        return (minBpm, avgBpm, maxBpm)
    }

    // MARK: - Requêtes complémentaires

    /// Courbe de fréquence cardiaque pendant l'activité (bpm, chronologique).
    private func fetch_heart_rate_samples(start: Date, end: Date) async -> [MetricSample] {
        var result: [MetricSample] = []
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let timePredicate = NSPredicate(
                format: "startDate >= %@ AND startDate <= %@",
                argumentArray: [start, end]
            )
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [HKSamplePredicate.quantitySample(type: hrType, predicate: timePredicate)],
                sortDescriptors: [SortDescriptor(\.startDate)],
                limit: nil
            )
            do {
                let samples = try await descriptor.result(for: store)
                let unit = HKUnit.count().unitDivided(by: .minute())
                for sample in samples {
                    result.append(MetricSample(timestamp: sample.startDate, value: sample.quantity.doubleValue(for: unit)))
                }
            } catch {
                // Pas de courbe cardio : la liste reste vide.
            }
        }
        return result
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
                limit: 1
            )
            let routes = try await routeDescriptor.result(for: store)
            if let route = routes.first {
                let locations = HKWorkoutRouteQueryDescriptor(route).results(for: store)
                for try await location in locations {
                    points.append(GPSSample(
                        timestamp: location.timestamp,
                        latitude: location.coordinate.latitude,
                        longitude: location.coordinate.longitude,
                        altitude: location.altitude,
                        horizontalAccuracy: location.horizontalAccuracy,
                        speedMs: location.speed
                    ))
                }
            }
        } catch {
            // Aucune route lisible : le tracé reste vide.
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
