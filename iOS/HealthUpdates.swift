import HealthKit
import UIKit
import WidgetKit
import iWorkoutShared

/// Santé prévient l'app dès qu'une nuit, une séance ou une mesure de repos arrive de la montre,
/// même app fermée : l'écran ouvert se met à jour seul et le widget est relu.
@MainActor
final class HealthUpdates {
    static let shared = HealthUpdates()

    private struct Reply: @unchecked Sendable { let send: HKObserverQueryCompletionHandler }

    private let store = HKHealthStore()
    private weak var model: PhoneAppModel?
    private var queries: [HKSampleType: HKObserverQuery] = [:]
    /// Mesures dont la première réponse est passée : elle suit l'inscription, sans rien de nouveau.
    private var heard: Set<HKSampleType> = []
    private var changed: Set<HKSampleType> = []
    private var replies: [Reply] = []
    private var pending: Task<Void, Never>?

    private static let watched: [(HKSampleType, HKUpdateFrequency)] = [
        (HKCategoryType(.sleepAnalysis), .immediate), (.workoutType(), .immediate),
        (HKQuantityType(.heartRateVariabilitySDNN), .hourly), (HKQuantityType(.restingHeartRate), .hourly)
    ]

    /// Appelée au lancement, même en arrière-plan, puis à chaque ouverture : une inscription refusée
    /// faute d'autorisation est alors reprise.
    func start(_ model: PhoneAppModel) {
        self.model = model
        guard HKHealthStore.isHealthDataAvailable(), !StorageLocation.isIsolated else { return }
        for (type, frequency) in Self.watched where queries[type] == nil {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { @Sendable _, done, error in
                let reply = Reply(send: done), failed = error != nil
                Task { @MainActor in HealthUpdates.shared.receive(type, failed: failed, reply) }
            }
            queries[type] = query
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { @Sendable _, _ in }
        }
    }

    private func receive(_ type: HKSampleType, failed: Bool, _ reply: Reply) {
        guard !failed else {
            if let query = queries.removeValue(forKey: type) { store.stop(query) }
            return reply.send()
        }
        if !heard.insert(type).inserted { changed.insert(type) }
        replies.append(reply)
        // La montre envoie une nuit en plusieurs fois : une seule relecture pour tout le groupe.
        guard pending == nil else { return }
        pending = Task {
            try? await Task.sleep(for: .seconds(1.5))
            pending = nil
            let types = changed, waiting = replies
            changed = []
            replies = []
            WidgetCenter.shared.reloadTimelines(ofKind: DayShareStore.widget)
            if !types.isEmpty {
                await model?.health_changed(workouts: types.contains(.workoutType()), rest: types != [.workoutType()],
                                            visible: UIApplication.shared.applicationState != .background)
            }
            // Santé rendort l'app après cette réponse.
            waiting.forEach { $0.send() }
        }
    }
}
