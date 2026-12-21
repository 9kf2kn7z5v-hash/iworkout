#if os(watchOS)
import Foundation
import HealthKit

/// Enveloppe HealthKit d'une séance de course en extérieur.
/// Gère le cycle de vie HKWorkoutSession + HKLiveWorkoutBuilder et extrait les
/// échantillons collectés automatiquement par le système (cardio, calories,
/// distance, puissance, longueur de pas).
/// Isolé sur l'acteur principal : tous les états mutables sont accès en mono-fil.
@MainActor
public final class HealthKitWorkoutService: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {

    /// Appelé à chaque lot d'échantillons collectés.
    public var on_sample_batch: ((HKSampleBatch) -> Void)?
    /// Appelé à chaque changement d'état de la session système.
    public var on_session_state: ((HKWorkoutSessionState) -> Void)?
    /// Appelé si la session échoue (message lisible).
    public var on_session_failed: ((String) -> Void)?

    private let healthStore: HKHealthStore
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var stopSignaled = false

    public init(healthStore: HKHealthStore) {
        self.healthStore = healthStore
        super.init()
    }

    public var is_active: Bool {
        session != nil
    }

    // MARK: - Cycle de vie

    /// Crée et démarre la session de course en extérieur.
    public func start() async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor

        let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let newBuilder = try newSession.associatedWorkoutBuilder()
        newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        newBuilder.delegate = self
        newSession.delegate = self

        let startDate = Date()
        newSession.startActivity(with: startDate)
        do {
            try await begin_collection(builder: newBuilder, start: startDate)
        } catch {
            // La collecte n'a pas pu démarrer : on arrête la session partiellement démarrée.
            newSession.stopActivity(with: Date())
            newSession.end()
            throw error
        }

        session = newSession
        builder = newBuilder
    }

    public func pause() {
        session?.pause()
    }

    public func resume() {
        session?.resume()
    }

    /// Arrête la session, finalise le builder et renvoie le HKWorkout sauvegardé dans Santé.
    public func end() async throws -> HKWorkout? {
        if let session, let builder {
            session.stopActivity(with: Date())
            await wait_for_stopped(timeout: 10)
            let endDate = Date()
            try await end_collection(builder: builder, end: endDate)
            let workout = try await finish_workout(builder: builder)
            session.end()
            self.session = nil
            self.builder = nil
            return workout
        } else {
            throw WorkoutError.notStarted
        }
    }

    // MARK: - Wrappers async des API à completion

    private func begin_collection(builder: HKLiveWorkoutBuilder, start: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.beginCollection(withStart: start) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? WorkoutError.collectionFailed)
                }
            }
        }
    }

    private func end_collection(builder: HKLiveWorkoutBuilder, end: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.endCollection(withEnd: end) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? WorkoutError.collectionFailed)
                }
            }
        }
    }

    private func finish_workout(builder: HKLiveWorkoutBuilder) async throws -> HKWorkout? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HKWorkout?, Error>) in
            builder.finishWorkout { workout, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: workout)
                }
            }
        }
    }

    /// Attend que la session passe à l'état .stopped (délai maximal de sécurité).
    private func wait_for_stopped(timeout: TimeInterval) async {
        stopSignaled = false
        let deadline = Date().addingTimeInterval(timeout)
        while !stopSignaled {
            if Date() >= deadline {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func resume_stop_waiter() {
        stopSignaled = true
    }

    // MARK: - Délégués (appelés sur des threads arbitraires → saut sur l'acteur principal)

    public nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                           didChangeTo toState: HKWorkoutSessionState,
                                           from fromState: HKWorkoutSessionState,
                                           date: Date) {
        Task { @MainActor [weak self] in
            self?.handle_state_change(toState)
        }
    }

    public nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            // En cas d'arrêt en cours, ne pas rester bloqué à l'attente de .stopped.
            self?.resume_stop_waiter()
            self?.on_session_failed?(error.localizedDescription)
        }
    }

    public nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor [weak self] in
            self?.ingest_collected_data(workoutBuilder: workoutBuilder, types: collectedTypes)
        }
    }

    public nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Les événements système (pauses automatiques…) sont suivis via les changements d'état.
    }

    // MARK: - Traitement côté acteur principal

    private func handle_state_change(_ toState: HKWorkoutSessionState) {
        // L'échec arrive par didFailWithError ; les états sont ready/running/paused/ended/stopped.
        if toState == .stopped {
            resume_stop_waiter()
        }
        on_session_state?(toState)
    }

    private func ingest_collected_data(workoutBuilder: HKLiveWorkoutBuilder, types: Set<HKSampleType>) {
        var batch = HKSampleBatch(date: Date())
        for type in types {
            if let quantityType = type as? HKQuantityType {
                ingest_quantity(quantityType, from: workoutBuilder, into: &batch)
            }
        }
        if let active = batch.activeEnergyKcal, let basal = batch.basalEnergyKcal {
            batch.totalEnergyKcal = active + basal
        }
        on_sample_batch?(batch)
    }

    private func ingest_quantity(_ quantityType: HKQuantityType, from builder: HKLiveWorkoutBuilder, into batch: inout HKSampleBatch) {
        if let statistics = builder.statistics(for: quantityType) {
            // L'identifier est une String : on la convertit vers le string-enum pour le switch.
            let identifier = HKQuantityTypeIdentifier(rawValue: quantityType.identifier)
            switch identifier {
            case .heartRate:
                // La FC est stockée en count/min : lire en .count() levait une exception
                // Objective-C non rattrapable → crash systématique (IW-01-C01).
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                batch.heartRateBpm = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: bpmUnit)
            case .activeEnergyBurned:
                batch.activeEnergyKcal = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .kilocalorie())
            case .basalEnergyBurned:
                batch.basalEnergyKcal = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .kilocalorie())
            case .distanceWalkingRunning:
                batch.distanceMeters = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .meter())
            case .runningPower:
                batch.powerWatts = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: .watt())
            case .runningStrideLength:
                batch.strideLengthMeters = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: .meter())
            default:
                break
            }
        }
    }
}
#endif
