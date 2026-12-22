import Foundation
import HealthKit
import iWorkoutShared

/// Enrichissement HealthKit des activités importées, lu directement depuis la
/// montre (IW-01-C03) : courbe cardio, tracé GPS, VO2max réellement enregistré
/// (avec sa date de mesure) et précision GPS. Fonctionne hors ligne (base Santé
/// locale) ; aucune valeur n'est inventée.
public struct HealthWorkoutEnricher: Sendable {

    /// Fenêtre autour de la fin de l'effort pour le VO2max (identique iPhone).
    private static let vo2maxWindowSeconds: TimeInterval = 120

    private let healthStore: HKHealthStore

    public init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    /// Construit l'enrichissement complet d'une activité (valeurs réelles Santé).
    public func fetch_enrichment(workoutID: String, startDate: Date, endDate: Date) async -> HealthWorkoutEnrichment {
        var heartRateSamples: [MetricSample] = []
        var routePoints: [GPSSample] = []
        var metrics: RunningMetricEnrichment?
        if let workout = await fetch_workout(uuidString: workoutID) {
            heartRateSamples = await fetch_heart_rate(for: workout)
            routePoints = await fetch_route(for: workout)
            var running = RunningMetricEnrichment()
            running.power = await fetch_metric(.runningPower, unit: .watt(), for: workout)
            running.strideLength = await fetch_metric(.runningStrideLength, unit: .meter(), for: workout)
            running.groundContactMs = await fetch_metric(.runningGroundContactTime, unit: HKUnit(from: "ms"), for: workout)
            running.verticalOscillationCm = await fetch_metric(.runningVerticalOscillation, unit: HKUnit(from: "cm"), for: workout)
            if let type = HKQuantityType.quantityType(forIdentifier: .stepCount) {
                running.totalSteps = HealthKitSafeUnits.double_value(workout.statistics(for: type)?.sumQuantity(), in: .count())
            }
            metrics = running
        }
        let vo2maxSamples = await fetch_vo2max_samples(reference: endDate)
        let selected = VO2maxSelector.select(samples: vo2maxSamples, reference: endDate)
        var vo2max: VO2maxInfo?
        if let selected {
            vo2max = VO2maxInfo(valueMlPerKgMin: selected.valueMlPerKgMin, sampleDate: selected.date, source: "healthkit")
        }
        var meanAccuracy: Double?
        var worstAccuracy: Double?
        if routePoints.count >= 2 {
            let report = GPSQualityAssessor.assess(points: routePoints, rejectedCount: 0, gaps: [])
            meanAccuracy = report.meanAccuracy
            worstAccuracy = report.worstAccuracy
        }
        var enrichment = HealthWorkoutEnrichment(
            workoutID: workoutID,
            heartRateSamples: heartRateSamples,
            routePoints: routePoints,
            vo2max: vo2max,
            gpsMeanAccuracyMeters: meanAccuracy,
            gpsWorstAccuracyMeters: worstAccuracy,
            enrichedAt: Date()
        )
        enrichment.runningMetrics = metrics
        return enrichment
    }

    /// Déplie les séries condensées HealthKit pour conserver les mesures horodatées.
    private func fetch_metric(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, for workout: HKWorkout) async -> [MetricSample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let predicate = HKQuery.predicateForObjects(from: workout)
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [HKSamplePredicate.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: nil
        )
        let samples = (try? await descriptor.result(for: healthStore)) ?? []
        let condensed = samples.filter { $0.endDate > $0.startDate }
        var expanded: [UUID: [MetricSample]] = [:]
        if !condensed.isEmpty {
            let ids = condensed.map { HKQuery.predicateForObject(with: $0.uuid) }
            let series = HKQuantitySeriesSampleQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: NSCompoundPredicate(orPredicateWithSubpredicates: ids)),
                options: [.includeSample]
            )
            do {
                for try await item in series.results(for: healthStore) {
                    if let id = item.sample?.uuid, let value = HealthKitSafeUnits.double_value(item.quantity, in: unit) {
                        expanded[id, default: []].append(MetricSample(timestamp: item.dateInterval.start, value: value))
                    }
                }
            } catch {}
        }
        var result: [MetricSample] = []
        for sample in samples {
            if let values = expanded[sample.uuid], !values.isEmpty {
                result.append(contentsOf: values)
            } else if let value = HealthKitSafeUnits.double_value(sample.quantity, in: unit) {
                result.append(MetricSample(timestamp: sample.startDate, value: value))
            }
        }
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    public func fetch_vo2max(reference: Date) async -> VO2maxInfo? {
        let samples = await fetch_vo2max_samples(reference: reference)
        guard let selected = VO2maxSelector.select(samples: samples, reference: reference) else { return nil }
        return VO2maxInfo(valueMlPerKgMin: selected.valueMlPerKgMin, sampleDate: selected.date, source: "healthkit")
    }

    /// L'HKWorkout correspondant à l'UUID donné (nil si absent ou illisible).
    private func fetch_workout(uuidString: String) async -> HKWorkout? {
        var result: HKWorkout?
        do {
            guard let uuid = UUID(uuidString: uuidString) else { return nil }
            let predicate = HKQuery.predicateForObject(with: uuid)
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [HKSamplePredicate.workout(predicate)],
                sortDescriptors: [],
                limit: 1
            )
            let workouts = try await descriptor.result(for: healthStore)
            result = workouts.first
        } catch {
            // Illisible : le tracé restera vide.
        }
        return result
    }

    /// Courbe de fréquence cardiaque (bpm) sur la fenêtre de l'activité.
    private func fetch_heart_rate(for workout: HKWorkout) async -> [MetricSample] {
        var result: [MetricSample] = []
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let timePredicate = HKQuery.predicateForObjects(from: workout)
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [HKSamplePredicate.quantitySample(type: hrType, predicate: timePredicate)],
                sortDescriptors: [SortDescriptor(\.startDate)],
                limit: nil
            )
            do {
                let samples = try await descriptor.result(for: healthStore)
                let unit = HKUnit.count().unitDivided(by: .minute())
                for sample in samples {
                    if let value = HealthKitSafeUnits.double_value(sample.quantity, in: unit) {
                        result.append(MetricSample(timestamp: sample.startDate, value: value))
                    }
                }
            } catch {
                // Pas de courbe cardio : la liste reste vide.
            }
        }
        return result
    }

    /// Tracé GPS enregistré sur la route de l'activité (vide si aucune route).
    private func fetch_route(for workout: HKWorkout) async -> [GPSSample] {
        var points: [GPSSample] = []
        do {
            let routePredicate = HKSamplePredicate.workoutRoute(HKQuery.predicateForObjects(from: workout))
            let routeDescriptor = HKSampleQueryDescriptor<HKWorkoutRoute>(
                predicates: [routePredicate],
                sortDescriptors: [],
                limit: nil
            )
            let routes = try await routeDescriptor.result(for: healthStore)
            for route in routes {
                let locations = HKWorkoutRouteQueryDescriptor(route).results(for: healthStore)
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

    /// Échantillons de VO2max enregistrés dans Santé autour de la fin de l'effort.
    private func fetch_vo2max_samples(reference: Date) async -> [VO2maxSelector.Sample] {
        var result: [VO2maxSelector.Sample] = []
        if let vo2maxType = HKQuantityType.quantityType(forIdentifier: .vo2Max) {
            let start = reference.addingTimeInterval(-Self.vo2maxWindowSeconds)
            let end = reference.addingTimeInterval(Self.vo2maxWindowSeconds)
            let timePredicate = NSPredicate(
                format: "startDate >= %@ AND startDate <= %@",
                argumentArray: [start, end]
            )
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [HKSamplePredicate.quantitySample(type: vo2maxType, predicate: timePredicate)],
                sortDescriptors: [SortDescriptor(\.startDate)],
                limit: nil
            )
            do {
                let samples = try await descriptor.result(for: healthStore)
                let unit = HKUnit(from: "mL/(kg*min)")
                for sample in samples {
                    if let value = HealthKitSafeUnits.double_value(sample.quantity, in: unit) {
                        result.append(VO2maxSelector.Sample(date: sample.startDate, valueMlPerKgMin: value))
                    }
                }
            } catch {
                // Aucun VO2max enregistré : la liste reste vide.
            }
        }
        return result
    }
}
