import Foundation
import HealthKit

/// Efface de Santé (et donc de Forme) la copie des séances supprimées dans iWorkout.
/// L'iPhone et la montre essaient chacun : Santé n'accepte que l'app qui a écrit la séance,
/// et la montre ne garde que les activités récentes.
public actor HealthSessionDeleter {
    public static let shared = HealthSessionDeleter()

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
        return (found ?? []).map(\.uuid)
    }

    /// Faux si Santé ne contient pas cette séance. Le tracé part d'abord : sans la séance, on ne le retrouve plus.
    private func delete(_ id: UUID) async throws -> Bool {
        let found = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
            .result(for: health).first
        guard let workout = found else { return false }
        let routes = (try? await HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: [])
            .result(for: health)) ?? []
        // Un tracé refusé n'empêche pas d'effacer la séance.
        if !routes.isEmpty { try? await health.delete(routes) }
        try await health.delete(workout)
        return true
    }
}
