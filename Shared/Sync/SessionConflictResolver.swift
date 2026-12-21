import Foundation

/// Résolution de conflit entre deux versions d'une même séance (même UUID).
/// Règle documentée : la plus haute révision gagne ; à révision égale,
/// la date de fin la plus récente l'emporte. Idempotence garantie par l'UUID.
public enum SessionConflictResolver {

    /// Renvoie la version à conserver.
    public static func resolve(local: RunningSession, incoming: RunningSession) -> RunningSession {
        var result = local
        if incoming.revision > local.revision {
            result = incoming
        } else if incoming.revision == local.revision {
            if incoming.endDate > local.endDate {
                result = incoming
            }
        }
        return result
    }
}
