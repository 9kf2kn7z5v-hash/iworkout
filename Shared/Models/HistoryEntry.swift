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

    /// Identifiant de la séance ou de l'activité Santé ; clé de sa météo et de son lieu.
    public var sessionID: UUID? {
        switch self {
        case .session(let session): session.id
        case .healthWorkout(let workout): UUID(uuidString: workout.id)
        }
    }

    /// Clé du journal et des photos : elle suit la séance entre Santé, l'import et la montre.
    public var journalKey: UUID? {
        if case .session(let session) = self { return SessionJournal.key(session) }
        return sessionID
    }

    public var startDate: Date {
        switch self {
        case .session(let session):
            return session.startDate
        case .healthWorkout(let workout):
            return workout.startDate
        }
    }

    public var activityTypeName: String {
        switch self {
        case .session(let session): session.activityTypeName
        case .healthWorkout(let workout): workout.activityTypeName
        }
    }

    /// Distance mesurée ; nil quand l'activité n'en a pas.
    public var distanceMeters: Double? {
        let value: Double? = switch self {
        case .session(let session): session.distanceMeters
        case .healthWorkout(let workout): workout.distanceMeters
        }
        return value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    public var activeSeconds: TimeInterval {
        switch self {
        case .session(let session): session.activeDuration
        case .healthWorkout(let workout): workout.duration
        }
    }

    public var paceSecPerKm: Double? {
        switch self {
        case .session(let session): session.avgPaceSecPerKm
        case .healthWorkout(let workout): workout.avgPaceSecPerKm
        }
    }

    public var meanHeartRate: Double? {
        switch self {
        case .session(let session): session.avgHeartRate
        case .healthWorkout(let workout): workout.avgHeartRate
        }
    }

    /// Nom choisi, sinon type d'activité.
    public var title: String {
        switch self {
        case .session(let session):
            session.name.flatMap { $0.isEmpty || $0.hasPrefix("Importée depuis") ? nil : $0 } ?? tr(stored: session.activityTypeName)
        case .healthWorkout(let workout):
            workout.name.flatMap { $0.isEmpty ? nil : $0 } ?? tr(stored: workout.activityTypeName)
        }
    }

    /// Silhouette déjà connue du parcours, sans aucune lecture.
    public var routeShape: RouteShape? {
        switch self {
        case .session(let session): session.routeShape.flatMap { $0.isEmpty ? nil : $0 }
        case .healthWorkout(let workout):
            workout.routePoints.count >= 2 ? RouteShape(points: workout.routePoints, activityTypeName: workout.activityTypeName) : nil
        }
    }

    /// Identifiant dans Santé de l'activité dont le parcours peut être relu.
    public var healthID: String? {
        switch self {
        case .session(let session): session.sourceDevice == HealthWorkoutImporter.sourceDevice ? session.id.uuidString : nil
        case .healthWorkout(let workout): workout.id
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
