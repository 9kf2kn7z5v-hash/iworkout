import Foundation
import HealthKit

/// Efface de Santé (et donc de Forme) la copie des séances supprimées dans iWorkout.
/// L'iPhone et la montre essaient chacun : Santé n'accepte que l'app qui a écrit la séance,
/// et la montre ne garde que les activités récentes.
public actor HealthSessionDeleter {
    public static let shared = HealthSessionDeleter()

    /// Clé de la copie corrigée d'une séance dans Santé : identifiant de la séance d'origine.
    public static let originKey = "iWorkoutCopieDe"

    public enum Outcome: Sendable, Equatable { case erased, absent, failed }

    private let health = HKHealthStore()

    @discardableResult
    public func erase(_ ids: [UUID]) async -> [UUID: Outcome] {
        PendingHealthDeletions().add(ids)
        let all = await flush()
        return all.filter { ids.contains($0.key) }
    }

    /// Reprend les effacements en attente. Un iPhone verrouillé ou un refus les laisse en attente.
    @discardableResult
    public func flush() async -> [UUID: Outcome] {
        let pending = PendingHealthDeletions()
        var results: [UUID: Outcome] = [:]
        guard HKHealthStore.isHealthDataAvailable() else { return results }
        for id in pending.ids {
            do {
                if try await delete(id) { pending.finish(id); results[id] = .erased } else { pending.missing(id); results[id] = .absent }
            } catch { results[id] = .failed }
        }
        return results
    }

    /// Parmi ces identifiants, ceux des séances d'iWorkout encore présentes dans Santé.
    public func present(_ ids: Set<UUID>) async -> [UUID] {
        guard !ids.isEmpty, HKHealthStore.isHealthDataAvailable() else { return [] }
        let found = try? await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObjects(with: ids))], sortDescriptors: []).result(for: health)
        let copies = try? await HKSampleQueryDescriptor(predicates: [.workout(Self.copies(of: ids))], sortDescriptors: []).result(for: health)
        let origins = (copies ?? []).compactMap { ($0.metadata?[Self.originKey] as? String).flatMap(UUID.init(uuidString:)) }
        return Array(Set((found ?? []).map(\.uuid) + origins))
    }

    /// Faux si Santé ne contient pas cette séance. Le tracé part d'abord : sans la séance, on ne le retrouve plus.
    private func delete(_ id: UUID) async throws -> Bool {
        let found = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
            .result(for: health).first
        // Une séance corrigée a une copie, seule ou à côté de l'originale : elle part avec elle.
        let copies = try await HKSampleQueryDescriptor(predicates: [.workout(Self.copies(of: [id]))], sortDescriptors: []).result(for: health)
        for workout in copies + (found.map { [$0] } ?? []) { try await delete(workout) }
        return found != nil || !copies.isEmpty
    }

    private static func copies(of ids: Set<UUID>) -> NSPredicate {
        HKQuery.predicateForObjects(withMetadataKey: originKey, allowedValues: ids.map(\.uuidString))
    }

    private func delete(_ workout: HKWorkout) async throws {
        let routes = (try? await HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: [])
            .result(for: health)) ?? []
        // Un tracé refusé n'empêche pas d'effacer la séance.
        if !routes.isEmpty { try? await health.delete(routes) }
        if let origin = (workout.metadata?[Self.originKey] as? String).flatMap(UUID.init(uuidString:)) { await Self.erase_measures(of: origin, health) }
        try await health.delete(workout)
    }

    /// Efface les mesures réécrites pour une copie corrigée. Elles portent l'identifiant de la séance d'origine :
    /// celles de la montre ne sont jamais concernées.
    public static func erase_measures(of origin: UUID, _ health: HKHealthStore) async {
        for type in HealthKitAuthorization.read_types().compactMap({ $0 as? HKQuantityType }) where health.authorizationStatus(for: type) == .sharingAuthorized {
            _ = try? await health.deleteObjects(of: type, predicate: copies(of: [origin]))
        }
    }
}
