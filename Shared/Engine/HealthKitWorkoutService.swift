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

    /// Session lancée sans collecte : le capteur cardiaque mesure en continu, aucune séance n'est enregistrée.
    /// `prepare()` ne suffit pas : Santé ne reçoit alors aucune mesure.
    private var prepared: HKWorkoutSession?

    /// Réveille le capteur cardiaque avant le départ.
    public func prepare(_ sport: WorkoutSport) {
        guard session == nil, prepared == nil,
              let warm = try? HKWorkoutSession(healthStore: healthStore, configuration: Self.configuration(sport)) else { return }
        warm.startActivity(with: Date())
        prepared = warm
    }

    /// Le départ n'a pas eu lieu.
    public func cancel_preparation() {
        prepared?.end()
        prepared = nil
    }

    private static func configuration(_ sport: WorkoutSport) -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = switch sport {
        case .run, .treadmill: .running
        case .walk: .walking
        case .strength: .traditionalStrengthTraining
        }
        configuration.locationType = sport.isOutdoor ? .outdoor : .indoor
        return configuration
    }

    /// Mesures propres à la course à pied.
    public static let runningTypes: [HKQuantityType] = [.runningPower, .runningSpeed, .runningStrideLength,
                                                        .runningGroundContactTime, .runningVerticalOscillation].map { HKQuantityType($0) }

    /// Mesures de course enregistrées dans une séance de Santé, et celles qui commencent avant son départ (il ne doit pas y en avoir).
    public static func running_samples(of uuid: UUID, in store: HKHealthStore = HKHealthStore()) async -> (linked: Int, beforeStart: Int) {
        guard let workout = try? await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))], sortDescriptors: [], limit: 1)
            .result(for: store).first else { return (0, 0) }
        var result = (linked: 0, beforeStart: 0)
        for type in runningTypes {
            let found = (try? await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForObjects(from: workout))],
                                                            sortDescriptors: []).result(for: store)) ?? []
            result.linked += found.reduce(0) { $0 + $1.count }
            result.beforeStart += found.filter { $0.startDate < workout.startDate }.count
        }
        return result
    }

    /// Crée et démarre la session du sport choisi, ou démarre celle qui a été préparée.
    public func start(_ sport: WorkoutSport = .run) async throws -> Date {
        guard session == nil else { throw WorkoutError.alreadyActive }
        startFailure = nil
        let configuration = Self.configuration(sport)
        // Le système peut avoir fermé cette session : on repart alors d'une neuve.
        let warm = prepared.flatMap { $0.state == .running ? $0 : nil }
        if warm == nil { cancel_preparation() }
        prepared = nil
        let newSession = try warm ?? HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let newBuilder = try newSession.associatedWorkoutBuilder()
        let dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        let startDate = Date()
        // Les pas ne sont pas toujours collectés par défaut : on les demande s'ils manquent.
        if sport.hasDistance, !dataSource.typesToCollect.contains(HKQuantityType(.stepCount)) {
            dataSource.enableCollection(for: HKQuantityType(.stepCount), predicate: nil)
        }
        // Mesures de course : seulement celles qui commencent après le départ, comme l'app Exercice.
        // Le capteur mesure déjà avant le départ. Une puissance à cheval sur le départ entrait dans la séance,
        // et HealthFit se fermait en ouvrant la course.
        if sport == .run || sport == .treadmill {
            let afterStart = HKQuery.predicateForSamples(withStart: startDate, end: nil, options: .strictStartDate)
            for type in Self.runningTypes {
                dataSource.disableCollection(for: type)
                dataSource.enableCollection(for: type, predicate: afterStart)
            }
        }
        newBuilder.dataSource = dataSource
        newBuilder.delegate = self
        newSession.delegate = self

        session = newSession
        builder = newBuilder
        // La séance commence avec la collecte, pas avec l'échauffement des capteurs.
        if warm == nil { newSession.startActivity(with: startDate) }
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
