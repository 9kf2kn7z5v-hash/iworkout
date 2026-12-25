import Foundation

/// Météo, air et pollens d'une séance, tels qu'ils sont enregistrés sur l'appareil.
public struct SessionConditions: Hashable, Sendable {
    public var weather: WeatherSnapshot?
    public var air: AirSnapshot?

    public init(weather: WeatherSnapshot? = nil, air: AirSnapshot? = nil) {
        self.weather = weather
        self.air = air
    }

    /// Plus rien à demander pour cette séance.
    public var isComplete: Bool { weather?.isSettled == true && air != nil }
}

/// Séances de l'app dont l'original a été supprimé de Santé.
///
/// Elles sont masquées et ne comptent plus nulle part, mais leur fichier reste sur l'iPhone : si
/// l'activité réapparaît dans Santé, elles réapparaissent aussi.
public enum HealthDeletions {
    /// Une séance de la montre peut arriver avant sa copie dans Santé.
    public static let settlingDelay: TimeInterval = 2 * 86_400

    /// `present` : toutes les activités que Santé contient. `isReadable` : Santé a montré au moins une
    /// activité d'une autre app. Un accès refusé donne une liste vide, sans erreur : on ne conclut alors rien.
    public static func find(in sessions: [RunningSession], present: Set<UUID>, isReadable: Bool, now: Date = Date()) -> Set<UUID>? {
        guard isReadable else { return nil }
        return Set(sessions.compactMap { session in
            // Une version éditée ou réunie n'a jamais existé dans Santé.
            guard session.dataSource != "iworkout-edit", session.dataSource != MergedActivities.dataSource else { return nil }
            if session.sourceDevice == HealthWorkoutImporter.sourceDevice { return present.contains(session.id) ? nil : session.id }
            guard let original = session.healthKitUUID.flatMap(UUID.init(uuidString:)),
                  now.timeIntervalSince(session.endDate) > settlingDelay else { return nil }
            return present.contains(original) ? nil : session.id
        })
    }
}
