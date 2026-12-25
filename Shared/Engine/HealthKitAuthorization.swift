import Foundation
import HealthKit

/// Gestion des autorisations HealthKit : demande unique, types justifiés, refus gérés.
public enum HealthKitAuthorization {

    /// Types lus : ceux réellement affichés ou calculés par l'application,
    /// plus la date de naissance (base du calcul des zones cardiaques).
    public static func read_types() -> Set<HKObjectType> {
        var types: Set<HKObjectType> = []
        let identifiers: [HKQuantityTypeIdentifier] = [
            .heartRate,
            .activeEnergyBurned,
            .basalEnergyBurned,
            .distanceWalkingRunning,
            .runningPower,
            .runningStrideLength,
            .vo2Max,
            // Séries de course (IW-UI-01-C02) : vitesse, pas, biomécanique.
            .runningSpeed,
            .stepCount,
            .runningGroundContactTime,
            .runningVerticalOscillation,
            // Récupération post-séance (nuits) : HRV, respiration, SpO2, T° poignet.
            .heartRateVariabilitySDNN,
            .respiratoryRate,
            .oxygenSaturation,
            .appleSleepingWristTemperature,
            // Disponibilité (FC de repos) et puissance relative (poids).
            .restingHeartRate,
            .bodyMass
        ]
        for identifier in identifiers {
            if let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) {
                types.insert(quantityType)
            }
        }
        // Sommeil (stades) pour l'analyse de la nuit suivant une séance.
        types.insert(HKCategoryType(.sleepAnalysis))
        // Activités importées (app native de la montre, etc.).
        types.insert(HKQuantityType.workoutType())
        // Tracés GPS des activités : type série distinct des workouts,
        // sans cette autorisation la lecture des routes échoue (erreur 5).
        types.insert(HKSeriesType.workoutRoute())
        // Caractéristique lue via readHealthRecord() pour le calcul des zones.
        if let dateOfBirthType = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) {
            types.insert(dateOfBirthType)
        }
        #if os(watchOS)
        // Anneaux d'activité affichés pendant la séance.
        types.insert(HKObjectType.activitySummaryType())
        #endif
        return types
    }

    /// Types écrits : la séance elle-même (HKWorkout).
    public static func write_types() -> Set<HKSampleType> {
        [HKQuantityType.workoutType()]
    }

    /// Disponibilité de HealthKit sur l'appareil (false sur certains simulateurs).
    public static func is_available() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// Lecture des activités et des mesures nécessaires à leur détail sur la montre.
    public static func request_workout_read_access() async throws {
        if is_available() {
            let store = HKHealthStore()
            var readTypes: Set<HKObjectType> = []
            readTypes.insert(HKQuantityType.workoutType())
            readTypes.insert(HKSeriesType.workoutRoute())
            let identifiers: [HKQuantityTypeIdentifier] = [
                .heartRate, .vo2Max, .runningPower, .runningStrideLength,
                .runningGroundContactTime, .runningVerticalOscillation, .stepCount
            ]
            for identifier in identifiers {
                if let type = HKQuantityType.quantityType(forIdentifier: identifier) { readTypes.insert(type) }
            }
            let granted = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                store.requestAuthorization(toShare: [], read: readTypes) { success, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: success)
                    }
                }
            }
            if granted {
                // Autorisations accordées : rien à signaler.
            } else {
                throw WorkoutError.authorizationDenied
            }
        } else {
            throw WorkoutError.healthUnavailable
        }
    }

    /// Demande les autorisations ; lève une erreur si HealthKit est indisponible ou refusé.
    public static func request_access() async throws {
        if is_available() {
            let store = HKHealthStore()
            let granted = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                store.requestAuthorization(toShare: write_types(), read: read_types()) { success, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: success)
                    }
                }
            }
            if granted {
                // Autorisations accordées : rien à signaler.
            } else {
                throw WorkoutError.authorizationDenied
            }
        } else {
            throw WorkoutError.healthUnavailable
        }
    }
}
