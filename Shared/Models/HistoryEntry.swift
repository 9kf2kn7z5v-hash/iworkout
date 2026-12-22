import Foundation

/// Entrée de l'historique : séance iWorkout ou activité importée de l'app Santé.
public enum HistoryEntry: Identifiable, Hashable, Sendable {
    case session(RunningSession)
    case healthWorkout(HealthWorkout)

    public var id: String {
        switch self {
        case .session(let session):
            return "session-" + session.id.uuidString
        case .healthWorkout(let workout):
            return "workout-" + workout.id
        }
    }

    public var startDate: Date {
        switch self {
        case .session(let session):
            return session.startDate
        case .healthWorkout(let workout):
            return workout.startDate
        }
    }

    /// Fusionne séances iWorkout et activités Santé, plus récentes d'abord.
    /// Une activité Santé déjà importée comme séance iWorkout n'est listée qu'une fois
    /// (la séance, qui porte l'analyse complète, remplace son entrée d'origine).
    public static func merge_and_sort(sessions: [RunningSession], workouts: [HealthWorkout]) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        var importedIDs = Set<String>()
        for session in sessions {
            if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
                importedIDs.insert(session.id.uuidString)
            } else if let id = session.healthKitUUID {
                importedIDs.insert(id)
            }
            entries.append(.session(session))
        }
        for workout in workouts {
            if !importedIDs.contains(workout.id) {
                entries.append(.healthWorkout(workout))
            }
        }
        return entries.sorted { $0.startDate > $1.startDate }
    }

    /// Historique de la montre : fusion des séances locales et des activités Santé
    /// (toutes applications confondues), tri par date décroissante, limité aux
    /// `limit` entrées consultables. Dédoublonnage : une activité Santé déjà
    /// représentée par une séance locale n'est listée qu'une fois — soit parce que
    /// la séance a été importée de cette activité (id = UUID HealthKit), soit parce
    /// que la séance porte l'UUID du HKWorkout finalisé (`healthKitUUID`).
    public static func merge_watch_history(
        sessions: [RunningSession],
        workouts: [HealthWorkout],
        limit: Int
    ) -> [HistoryEntry] {
        var knownHealthKitIDs = Set<String>()
        for session in sessions {
            if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
                // Séance importée : son identifiant EST l'UUID de l'activité Santé.
                knownHealthKitIDs.insert(session.id.uuidString)
            } else if let healthKitUUID = session.healthKitUUID {
                knownHealthKitIDs.insert(healthKitUUID)
            }
        }
        var entries: [HistoryEntry] = []
        for session in sessions {
            entries.append(.session(session))
        }
        for workout in workouts {
            if !knownHealthKitIDs.contains(workout.id) {
                entries.append(.healthWorkout(workout))
            }
        }
        let sorted = entries.sorted { $0.startDate > $1.startDate }
        return Array(sorted.prefix(max(0, limit)))
    }
}
