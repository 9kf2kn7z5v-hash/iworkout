import Foundation
import HealthKit
import iWorkoutShared

/// Lecture des données Santé depuis HealthKit (iPhone uniquement).
/// Aucune valeur n'est inventée : sans mesure, le résultat est nil.
@MainActor
public final class HealthKitReader {

    private let store = HKHealthStore()

    /// Unité canonique du VO2max : millilitres par kilogramme par minute (unité stockée par Apple).
    private static let vo2max_unit = HKUnit(from: "mL/(kg*min)")

    /// Dernière mesure de VO2max en mL/(kg·min) (nil si aucune mesure disponible).
    public func fetch_latest_vo2max() async -> Double? {
        await fetch_vo2max(on: Date())
    }

    /// VO2max connu à une date donnée : la dernière mesure dont la date est
    /// antérieure ou égale (mesure réelle, jamais une estimation). Nil si aucune.
    public func fetch_vo2max(on date: Date) async -> Double? {
        var result: Double?
        if HealthKitAuthorization.is_available() {
            let quantity = await fetch_latest_vo2max_quantity(before: date)
            if let quantity {
                result = HealthKitSafeUnits.double_value(quantity, in: Self.vo2max_unit)
            }
        }
        return result
    }

    /// VO2max connu à une date donnée, avec la date réelle de la mesure HealthKit
    /// (jamais estimée). Nil si aucune mesure antérieure ou égale.
    public func fetch_vo2max_sample(on date: Date) async -> (valueMlPerKgMin: Double, sampleDate: Date)? {
        var result: (valueMlPerKgMin: Double, sampleDate: Date)?
        if HealthKitAuthorization.is_available() {
            let sample = await fetch_latest_vo2max_sample(before: date)
            if let sample, let value = HealthKitSafeUnits.double_value(sample.quantity, in: Self.vo2max_unit) {
                result = (value, sample.startDate)
            }
        }
        return result
    }

    /// Date de naissance déclarée dans l'app Santé (nil si absente ou refusée).
    public func fetch_date_of_birth() async -> Date? {
        var result: Date?
        if HealthKitAuthorization.is_available() {
            do {
                let components = try store.dateOfBirthComponents()
                if let date = Calendar.current.date(from: components) {
                    result = date
                }
            } catch {
                // Accès refusé ou caractéristique absente : rien à retourner.
            }
        }
        return result
    }

    /// Quantité brute de la dernière mesure antérieure ou égale à `date`,
    /// via une requête bornée à 1 échantillon.
    private func fetch_latest_vo2max_quantity(before date: Date) async -> HKQuantity? {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(HKQuantityTypeIdentifier.vo2Max)
            let predicate = HKSampleQuery.predicateForSamples(withStart: nil, end: date)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                var quantity: HKQuantity?
                if let sample = samples?.first as? HKQuantitySample {
                    quantity = sample.quantity
                }
                continuation.resume(returning: quantity)
            }
            store.execute(query)
        }
    }

    /// Échantillon VO2max le plus récent antérieur ou égal à `date` (avec sa date de mesure).
    private func fetch_latest_vo2max_sample(before date: Date) async -> HKQuantitySample? {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(HKQuantityTypeIdentifier.vo2Max)
            let predicate = HKSampleQuery.predicateForSamples(withStart: nil, end: date)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                var sample: HKQuantitySample?
                if let first = samples?.first as? HKQuantitySample {
                    sample = first
                }
                continuation.resume(returning: sample)
            }
            store.execute(query)
        }
    }
}
