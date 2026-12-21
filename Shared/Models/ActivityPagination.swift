import Foundation

/// Résultat de l'application d'une page d'activités Santé à la pagination accumulée.
public struct ActivityPageResult: Sendable {
    /// Nouvelles entrées apportées par la page (doublons déjà chargés écartés).
    public let added: [HealthWorkout]
    /// Vrai s'il peut exister des activités plus anciennes au-delà de cette page.
    public let hasMore: Bool
    /// Curseur temporel pour la page suivante (nil si la page était vide).
    public let cursor: Date?

    public init(added: [HealthWorkout], hasMore: Bool, cursor: Date?) {
        self.added = added
        self.hasMore = hasMore
        self.cursor = cursor
    }
}

/// Logique pure de pagination des activités Santé (onglet Activités) :
/// dédoublonnage par identifiant HealthKit et détection de fin de pagination.
/// Les requêtes HealthKit (bornes temporelles) restent côté lecteur iOS.
public enum ActivityPagination {

    /// Tant que Santé a des pages non lues, seuls les éléments situés dans
    /// l'intervalle déjà couvert sont ordonnés avec certitude.
    public static func eligible_entries(_ entries: [HistoryEntry], cursor: Date?, hasRemoteMore: Bool) -> [HistoryEntry] {
        let eligible: [HistoryEntry]
        if hasRemoteMore, let cursor {
            eligible = entries.filter { $0.startDate >= cursor }
        } else {
            eligible = entries
        }
        return eligible.sorted {
            if $0.startDate == $1.startDate { return $0.id < $1.id }
            return $0.startDate > $1.startDate
        }
    }

    /// Applique une page (résumés, plus récents d'abord) à l'ensemble déjà chargé.
    /// - Parameters:
    ///   - loadedIDs: identifiants déjà présents dans la liste (dédoublonnage).
    ///   - page: entrées de la page, plus récentes d'abord.
    ///   - rawCount: échantillons réellement lus par la requête HealthKit
    ///     (avant filtrage des sources) ; une page complète indique qu'il peut
    ///     en exister d'autres.
    ///   - pageLimit: taille de la page demandée.
    ///   - cursor: borne temporelle fournie par le lecteur pour la page suivante.
    /// Une page filtrée (même vide) n'est pas une fin d'historique si le curseur
    /// avance réellement ; un curseur inchangé ou croissant arrête la pagination.
    public static func apply_page(
        loadedIDs: Set<String>,
        page: [HealthWorkout],
        rawCount: Int,
        pageLimit: Int,
        cursor: Date?,
        previousCursor: Date? = nil
    ) -> ActivityPageResult {
        var ids = loadedIDs
        var added: [HealthWorkout] = []
        for workout in page {
            if !ids.contains(workout.id) {
                ids.insert(workout.id)
                added.append(workout)
            }
        }
        var hasMore = false
        if let cursor, pageLimit > 0, rawCount >= pageLimit {
            if let previousCursor {
                hasMore = cursor < previousCursor
            } else {
                hasMore = true
            }
        }
        return ActivityPageResult(added: added, hasMore: hasMore, cursor: cursor)
    }
}
