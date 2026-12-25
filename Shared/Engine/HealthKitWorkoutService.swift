#if os(watchOS)
import Foundation
import HealthKit

/// Enveloppe HealthKit d'une séance.
/// Gère le cycle de vie HKWorkoutSession + HKLiveWorkoutBuilder et extrait les
/// échantillons collectés automatiquement par le système (cardio, calories,
/// distance, puissance, longueur de pas).
/// Isolé sur l'acteur principal : tous les états mutables sont accès en mono-fil.
@MainActor
public final class HealthKitWorkoutService: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {

    /// Appelé à chaque lot d'échantillons collectés.
    public var on_sample_batch: ((HKSampleBatch) -> Void)?
    /// Appelé à chaque changement d'état de la session système.
    public var on_session_state: ((HKWorkoutSessionState, Date) -> Void)?
    /// Appelé si la session échoue (message lisible).
    public var on_session_failed: ((String) -> Void)?

    private let healthStore: HKHealthStore
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var stopSignaled = false
    private var startFailure: String?

    public init(healthStore: HKHealthStore) {
        self.healthStore = healthStore
        super.init()
    }

    public var is_active: Bool {
        session != nil
    }

    // MARK: - Cycle de vie

    /// Crée et démarre la session du sport choisi.
    public func start(_ sport: WorkoutSport = .run) async throws -> Date {
        guard session == nil else { throw WorkoutError.alreadyActive }
        startFailure = nil
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = switch sport {
        case .run, .treadmill: .running
        case .walk: .walking
        case .strength: .traditionalStrengthTraining
        }
        configuration.locationType = sport.isOutdoor ? .outdoor : .indoor

        let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let newBuilder = try newSession.associatedWorkoutBuilder()
        let dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        // Les métriques qui ne sont pas collectées par défaut doivent être
        // demandées au data source de cette séance, si elles existent sur l'appareil.
        let identifiers: [HKQuantityTypeIdentifier] = switch sport {
        case .run, .treadmill: [.stepCount, .runningPower, .runningStrideLength, .runningSpeed, .runningGroundContactTime, .runningVerticalOscillation]
        case .walk: [.stepCount]
        case .strength: []
        }
        for identifier in identifiers {
            if let type = HKQuantityType.quantityType(forIdentifier: identifier), !dataSource.typesToCollect.contains(type) {
                dataSource.enableCollection(for: type, predicate: nil)
            }
        }
        newBuilder.dataSource = dataSource
        newBuilder.delegate = self
        newSession.delegate = self

        let startDate = Date()
        session = newSession
        builder = newBuilder
        newSession.startActivity(with: startDate)
        do {
            try await begin_collection(builder: newBuilder, start: startDate)
            if let startFailure { throw WorkoutError.sessionFailed(startFailure) }
        } catch {
            // La collecte n'a pas pu démarrer : on arrête la session partiellement démarrée.
            newSession.stopActivity(with: Date())
            newSession.end()
            session = nil
            builder = nil
            throw error
        }

        return startDate
    }

    public func pause() {
        session?.pause()
    }

    public func resume() {
        session?.resume()
    }

    /// Arrête la session, finalise le builder et renvoie le HKWorkout sauvegardé dans Santé.
    public func end(at endDate: Date) async throws -> HKWorkout? {
        if let session, let builder {
            defer {
                if session.state != .ended { session.end() }
                self.session = nil
                self.builder = nil
            }
            // Réinitialiser avant stopActivity pour ne pas perdre un callback rapide.
            stopSignaled = session.state == .stopped
            if session.state != .stopped && session.state != .ended {
                session.stopActivity(with: endDate)
                await wait_for_stopped(timeout: 10)
            }
            if let startFailure { throw WorkoutError.sessionFailed(startFailure) }
            guard stopSignaled || session.state == .stopped else { throw WorkoutError.collectionFailed }
            try await end_collection(builder: builder, end: endDate)
            return try await finish_workout(builder: builder)
        } else {
            throw WorkoutError.notStarted
        }
    }

    /// Termine la collecte sans créer de séance. Les échantillons Santé existants sont conservés.
    public func discard(at date: Date) async {
        guard let session, let builder else { return }
        stopSignaled = session.state == .stopped
        if session.state != .stopped && session.state != .ended {
            session.stopActivity(with: date)
            await wait_for_stopped(timeout: 10)
        }
        builder.discardWorkout()
        if session.state != .ended { session.end() }
        self.session = nil
        self.builder = nil
    }

    /// Libère la session système après une erreur, sans lancer une deuxième finalisation.
    public func abort() {
        if let session {
            session.end()
        }
        session = nil
        builder = nil
        resume_stop_waiter()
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
        let identifier = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            guard let self, let session = self.session, ObjectIdentifier(session) == identifier else { return }
            guard session.state == toState else { return }
            self.handle_state_change(toState, at: date)
        }
    }

    public nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let identifier = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            // En cas d'arrêt en cours, ne pas rester bloqué à l'attente de .stopped.
            guard let self, let session = self.session, ObjectIdentifier(session) == identifier else { return }
            self.startFailure = error.localizedDescription
            self.resume_stop_waiter()
            self.on_session_failed?(error.localizedDescription)
        }
    }

    public nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor [weak self] in
            guard let self, self.builder === workoutBuilder else { return }
            self.ingest_collected_data(workoutBuilder: workoutBuilder, types: collectedTypes)
        }
    }

    public nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Les événements système (pauses automatiques…) sont suivis via les changements d'état.
    }

    // MARK: - Traitement côté acteur principal

    private func handle_state_change(_ toState: HKWorkoutSessionState, at date: Date) {
        // L'échec arrive par didFailWithError ; les états sont ready/running/paused/ended/stopped.
        if toState == .stopped {
            resume_stop_waiter()
        }
        on_session_state?(toState, date)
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
                batch.heartRateDate = statistics.mostRecentQuantityDateInterval()?.end
            case .activeEnergyBurned:
                batch.activeEnergyKcal = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .kilocalorie())
            case .basalEnergyBurned:
                batch.basalEnergyKcal = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .kilocalorie())
            case .distanceWalkingRunning:
                batch.distanceMeters = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .meter())
            case .runningPower:
                batch.powerWatts = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: .watt())
                batch.powerDate = statistics.mostRecentQuantityDateInterval()?.end
            case .runningStrideLength:
                batch.strideLengthMeters = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: .meter())
                batch.strideDate = statistics.mostRecentQuantityDateInterval()?.end
            case .stepCount:
                batch.stepCount = HealthKitSafeUnits.double_value(statistics.sumQuantity(), in: .count())
            case .runningSpeed:
                batch.runningSpeedMs = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: .meter().unitDivided(by: .second()))
                batch.runningSpeedDate = statistics.mostRecentQuantityDateInterval()?.end
            case .runningGroundContactTime:
                batch.groundContactTimeMs = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: HKUnit(from: "ms"))
                batch.groundContactDate = statistics.mostRecentQuantityDateInterval()?.end
            case .runningVerticalOscillation:
                batch.verticalOscillationCm = HealthKitSafeUnits.double_value(statistics.mostRecentQuantity(), in: HKUnit(from: "cm"))
                batch.verticalOscillationDate = statistics.mostRecentQuantityDateInterval()?.end
            default:
                break
            }
        }
    }
}
#endif
