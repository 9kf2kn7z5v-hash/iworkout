#if os(watchOS)
import CoreLocation
import Foundation
import HealthKit

/// Ajoute dans Santé le tracé GPS des séances enregistrées par la montre.
/// La séance est déjà enregistrée quand le tracé part : un échec ici ne lui retire rien.
/// Un tracé non écrit reste en attente et repart à l'ouverture suivante de l'app.
public actor HealthRouteWriter {
    public static let shared = HealthRouteWriter()
    private static let key = "health-routes-pending"
    private let health = HKHealthStore()
    private var running = false

    private var pending: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.key) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.key) }
    }

    /// À appeler une fois la séance enregistrée. Les séances antérieures ne passent jamais par ici.
    public func add(_ session: RunningSession, in store: SessionStore) async {
        guard session.healthKitUUID != nil, session.gpsPoints.count >= 2 else { return }
        if !pending.contains(session.id.uuidString) { pending.append(session.id.uuidString) }
        await flush(store)
    }

    /// Écrit les tracés en attente, un par un.
    public func flush(_ store: SessionStore) async {
        guard !running, health.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized else { return }
        running = true
        defer { running = false }
        var tried: Set<String> = []
        // Relu à chaque tour : une séance peut s'ajouter pendant l'écriture d'une autre.
        while let id = pending.first(where: { !tried.contains($0) }) {
            tried.insert(id)
            let session = UUID(uuidString: id).flatMap(store.load(id:))
            // Séance effacée de la montre : il n'y a plus rien à écrire.
            guard let session else { pending.removeAll { $0 == id }; continue }
            if (try? await write(session)) == true { pending.removeAll { $0 == id } }
        }
    }

    /// Vrai si Santé contient le tracé, ou s'il n'y a rien à y mettre.
    private func write(_ session: RunningSession) async throws -> Bool {
        let locations = HealthRoute.locations(session)
        guard locations.count >= 2, let uuid = session.healthKitUUID.flatMap(UUID.init(uuidString:)) else { return true }
        guard let workout = try await workout(uuid) else { return false }
        guard try await routes(workout).isEmpty else { return true }
        let builder = HKWorkoutRouteBuilder(healthStore: health, device: .local())
        do {
            for start in stride(from: 0, to: locations.count, by: 500) {
                try await builder.insertRouteData(Array(locations[start..<min(start + 500, locations.count)]))
            }
            try await builder.finishRoute(with: workout, metadata: nil)
        } catch {
            builder.discard()
            throw error
        }
        return true
    }

    private func workout(_ uuid: UUID) async throws -> HKWorkout? {
        try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))], sortDescriptors: [], limit: 1)
            .result(for: health).first
    }

    private func routes(_ workout: HKWorkout) async throws -> [HKWorkoutRoute] {
        try await HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: [])
            .result(for: health)
    }

    /// Points relus dans Santé, pour le test automatique d'une séance.
    public func saved_points(_ session: RunningSession) async -> Int {
        guard let uuid = session.healthKitUUID.flatMap(UUID.init(uuidString:)), let workout = try? await workout(uuid),
              let routes = try? await routes(workout) else { return 0 }
        return routes.reduce(0) { $0 + $1.count }
    }
}
#endif
