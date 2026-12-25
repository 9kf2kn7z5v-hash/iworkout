import Foundation
import HealthKit
import iWorkoutShared

/// Lecture des données de récupération depuis HealthKit (iPhone uniquement) :
/// stades de sommeil, FC, HRV SDNN, respiration, SpO2.
/// Aucune valeur n'est inventée : sans mesure, le résultat est vide.
public final class HealthKitRecoveryReader: Sendable {

    private let store = HKHealthStore()

    public init() {}

    /// Épisodes de sommeil sur une fenêtre (segments bruts regroupés par continuité).
    public func fetch_sleep_episodes(start: Date, end: Date) async -> [SleepRecoveryMath.Episode] {
        var result: [SleepRecoveryMath.Episode] = []
        if HealthKitAuthorization.is_available() {
            let segments = await fetch_sleep_segments(start: start, end: end)
            result = SleepRecoveryMath.episodes_from_segments(segments)
        }
        return result
    }

    /// Fréquence cardiaque en bpm sur une fenêtre (convention « count » = bpm).
    public func fetch_heart_rate_samples(start: Date, end: Date) async -> [MetricSample] {
        let quantities = await fetch_quantities(.heartRate, start: start, end: end)
        var result: [MetricSample] = []
        for item in quantities {
            if let value = HealthKitUnits.heart_rate_bpm(item.quantity) {
                result.append(MetricSample(timestamp: item.timestamp, value: value))
            }
        }
        return result
    }

    /// FC de repos calculée par l'Apple Watch, une valeur par jour environ.
    public func fetch_resting_heart_rate_samples(start: Date, end: Date) async -> [MetricSample] {
        await fetch_quantities(.restingHeartRate, start: start, end: end).compactMap { item in
            HealthKitUnits.heart_rate_bpm(item.quantity).map { MetricSample(timestamp: item.timestamp, value: $0) }
        }
    }

    /// Dernier poids enregistré, en kilogrammes.
    public func latest_body_mass_kg() async -> Double? {
        guard HealthKitAuthorization.is_available(), let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return nil }
        return await withCheckedContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            store.execute(HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, results, _ in
                let quantity = (results?.first as? HKQuantitySample)?.quantity
                continuation.resume(returning: quantity.flatMap { $0.is(compatibleWith: .gramUnit(with: .kilo)) ? $0.doubleValue(for: .gramUnit(with: .kilo)) : nil })
            })
        }
    }

    /// HRV SDNN en millisecondes sur une fenêtre.
    public func fetch_hrv_sdnn_samples(start: Date, end: Date) async -> [MetricSample] {
        let quantities = await fetch_quantities(.heartRateVariabilitySDNN, start: start, end: end)
        var result: [MetricSample] = []
        for item in quantities {
            if let value = HealthKitUnits.hrv_sdnn_ms(item.quantity) {
                result.append(MetricSample(timestamp: item.timestamp, value: value))
            }
        }
        return result
    }

    /// Fréquence respiratoire en cycles/min sur une fenêtre.
    public func fetch_respiratory_rate_samples(start: Date, end: Date) async -> [MetricSample] {
        let quantities = await fetch_quantities(.respiratoryRate, start: start, end: end)
        var result: [MetricSample] = []
        for item in quantities {
            if let value = HealthKitUnits.per_minute_value(item.quantity) {
                result.append(MetricSample(timestamp: item.timestamp, value: value))
            }
        }
        return result
    }

    /// Saturation en oxygène en % sur une fenêtre.
    public func fetch_spo2_samples(start: Date, end: Date) async -> [MetricSample] {
        let quantities = await fetch_quantities(.oxygenSaturation, start: start, end: end)
        var result: [MetricSample] = []
        for item in quantities {
            if let value = HealthKitUnits.percent_value(item.quantity) {
                result.append(MetricSample(timestamp: item.timestamp, value: value))
            }
        }
        return result
    }

    /// Température du poignet (sommeil) en °C sur une fenêtre (IW-UI-01-C02).
    public func fetch_wrist_temperature_samples(start: Date, end: Date) async -> [MetricSample] {
        let quantities = await fetch_quantities(.appleSleepingWristTemperature, start: start, end: end)
        var result: [MetricSample] = []
        for item in quantities {
            if let value = HealthKitUnits.celsius_value(item.quantity) {
                result.append(MetricSample(timestamp: item.timestamp, value: value))
            }
        }
        return result
    }

    /// Paires horodatage + quantité brutes d'un type sur une fenêtre, triées par date croissante.
    private struct RawQuantity {
        let timestamp: Date
        let quantity: HKQuantity
    }

    private func fetch_quantities(_ identifier: HKQuantityTypeIdentifier, start: Date, end: Date) async -> [RawQuantity] {
        var result: [RawQuantity] = []
        if HealthKitAuthorization.is_available() {
            if let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) {
                let samples = await fetch_quantity_hk_samples(quantityType, start: start, end: end)
                for sample in samples {
                    if let quantitySample = sample as? HKQuantitySample {
                        result.append(RawQuantity(timestamp: quantitySample.startDate, quantity: quantitySample.quantity))
                    }
                }
            }
        }
        return result
    }

    /// Échantillons HKQuantity d'un type sur une fenêtre, triés par date croissante.
    private func fetch_quantity_hk_samples(_ quantityType: HKQuantityType, start: Date, end: Date) async -> [HKSample] {
        await withCheckedContinuation { continuation in
            let predicate = HKSampleQuery.predicateForSamples(withStart: start, end: end)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, results, _ in
                continuation.resume(returning: results ?? [])
            }
            store.execute(query)
        }
    }

    /// Segments bruts de sommeil (un par échantillon catégoriel HealthKit).
    /// Public depuis IW-UI-01-C02 : l'hypnogramme a besoin des vrais intervalles.
    public func fetch_sleep_segments(start: Date, end: Date) async -> [SleepRecoveryMath.SleepSegment] {
        var result: [SleepRecoveryMath.SleepSegment] = []
        let type = HKCategoryType(.sleepAnalysis)
        let samples = await fetch_category_samples(type, start: start, end: end)
        for sample in samples {
            // Ce SDK expose la valeur brute (NSInteger) : l'enum est reconstruite ici.
            if let sleepValue = HKCategoryValueSleepAnalysis(rawValue: sample.value) {
                let stageName = sleep_stage_name(sleepValue)
                result.append(SleepRecoveryMath.SleepSegment(
                    start: sample.startDate,
                    end: sample.endDate,
                    stageName: stageName,
                    sourceName: sample.sourceRevision.source.name
                ))
            }
        }
        return result
    }

    /// Échantillons catégoriaux sur une fenêtre, triés par date croissante.
    private func fetch_category_samples(_ categoryType: HKCategoryType, start: Date, end: Date) async -> [HKCategorySample] {
        await withCheckedContinuation { continuation in
            let predicate = HKSampleQuery.predicateForSamples(withStart: start, end: end)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: categoryType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, results, _ in
                var samples: [HKCategorySample] = []
                if let results {
                    for sample in results {
                        if let categorySample = sample as? HKCategorySample {
                            samples.append(categorySample)
                        }
                    }
                }
                continuation.resume(returning: samples)
            }
            store.execute(query)
        }
    }

    /// Correspondance des stades de sommeil HealthKit vers les noms canoniques
    /// (anciens systèmes : inBed / asleepUnspecified ; récents : core / deep / REM / awake).
    private func sleep_stage_name(_ value: HKCategoryValueSleepAnalysis) -> String {
        switch value {
        case .asleepCore:
            return "essentiel"
        case .asleepDeep:
            return "profond"
        case .asleepREM:
            return "paradoxal"
        case .awake:
            return "éveillé"
        case .inBed:
            return "au lit"
        case .asleepUnspecified:
            return "non spécifié"
        @unknown default:
            return "non spécifié"
        }
    }
}
