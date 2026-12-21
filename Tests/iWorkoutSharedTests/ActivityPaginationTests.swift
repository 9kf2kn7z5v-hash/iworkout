import Testing
import Foundation
import iWorkoutShared

/// Logique pure de pagination des activités Santé (onglet Activités) :
/// dédoublonnage par identifiant, curseur temporel et arrêt de pagination.
struct ActivityPaginationTests {

    /// Activité de test minimaliste (seuls l'identifiant et la date importent).
    private func workout(id: String, start: Date) -> HealthWorkout {
        HealthWorkout(
            id: id,
            startDate: start,
            duration: 3600,
            activityTypeName: "Course",
            sourceName: "Test Source",
            distanceMeters: 5000,
            avgPaceSecPerKm: nil,
            minHeartRate: nil,
            avgHeartRate: nil,
            maxHeartRate: nil,
            activeEnergyKcal: nil,
            routePoints: [],
            heartRateSamples: [],
            vo2maxMlPerKgMin: nil,
            gpsMeanAccuracyMeters: nil,
            gpsWorstAccuracyMeters: nil
        )
    }

    /// Dates décroissantes espacées d'une seconde à partir de `base`.
    private func dates(count: Int, base: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> [Date] {
        var result: [Date] = []
        for offset in 0..<count {
            result.append(base.addingTimeInterval(Double(-offset)))
        }
        return result
    }

    @Test func premiere_page_incomplete_ne_propose_pas_de_suite() {
        let page = (0..<10).map { workout(id: "w\($0)", start: dates(count: 10)[$0]) }
        let result = ActivityPagination.apply_page(loadedIDs: [], page: page, rawCount: 10, pageLimit: 30, cursor: page.last?.startDate)
        #expect(result.added.count == 10)
        #expect(result.hasMore == false)
    }

    @Test func page_complete_propose_un_suit() {
        let page = (0..<30).map { workout(id: "w\($0)", start: dates(count: 30)[$0]) }
        let result = ActivityPagination.apply_page(loadedIDs: [], page: page, rawCount: 30, pageLimit: 30, cursor: page.last?.startDate)
        #expect(result.added.count == 30)
        #expect(result.hasMore == true)
        #expect(result.cursor == page.last?.startDate)
    }

    @Test func page_suivante_dedoublonne_la_borne_inclusive() {
        // Borne inclusive : la dernière activité de la page 1 est relue en tête de la page 2.
        let firstDates = dates(count: 30)
        let page1 = (0..<30).map { workout(id: "w\($0)", start: firstDates[$0]) }
        let firstResult = ActivityPagination.apply_page(loadedIDs: [], page: page1, rawCount: 30, pageLimit: 30, cursor: page1.last?.startDate)
        #expect(firstResult.hasMore == true)

        let secondDates = dates(count: 30, base: firstDates.last ?? Date())
        var page2 = [workout(id: "w29", start: firstDates.last ?? Date())]
        for offset in 0..<29 {
            page2.append(workout(id: "x\(offset)", start: secondDates[offset]))
        }
        let secondResult = ActivityPagination.apply_page(
            loadedIDs: Set(firstResult.added.map(\.id)),
            page: page2,
            rawCount: 30,
            pageLimit: 30,
            cursor: page2.last?.startDate,
            previousCursor: firstResult.cursor
        )
        // Le doublon de borne est écarté ; les 29 nouveautés sont conservées.
        #expect(secondResult.added.count == 29)
        #expect(secondResult.added.contains { $0.id == "w29" } == false)
        #expect(secondResult.hasMore == true)
        // Aucun identifiant en double dans la liste cumulée.
        let combined = firstResult.added + secondResult.added
        #expect(Set(combined.map(\.id)).count == combined.count)
    }

    @Test func page_sans_novaute_arrete_la_pagination() {
        // Tous les échantillons de la page sont déjà chargés (doublons de borne) :
        // la borne ne progresserait plus — la pagination doit s'arrêter.
        let page = (0..<30).map { workout(id: "w\($0)", start: dates(count: 30)[$0]) }
        let loaded = Set(page.map(\.id))
        let result = ActivityPagination.apply_page(loadedIDs: loaded, page: page, rawCount: 30, pageLimit: 30, cursor: page.last?.startDate, previousCursor: page.last?.startDate)
        #expect(result.added.isEmpty)
        #expect(result.hasMore == false)
    }

    @Test func page_vide_arrete_la_pagination() {
        let result = ActivityPagination.apply_page(loadedIDs: [], page: [], rawCount: 0, pageLimit: 30, cursor: nil)
        #expect(result.added.isEmpty)
        #expect(result.hasMore == false)
        #expect(result.cursor == nil)
    }

    @Test func filtre_source_reduce_le_page_mais_pas_l_arret() {
        // La requête lit 30 échantillons dont 5 de cette app (filtrés) : la page
        // n'est pas complète côté activités lisibles mais il reste de la donnée.
        let foreign = (0..<25).map { workout(id: "f\($0)", start: dates(count: 25)[$0]) }
        let result = ActivityPagination.apply_page(loadedIDs: [], page: foreign, rawCount: 30, pageLimit: 30, cursor: dates(count: 25).last)
        #expect(result.added.count == 25)
        #expect(result.hasMore == true)
    }
    @Test func page_entierement_filtree_mais_curseur_avance() {
        let newer = Date(timeIntervalSince1970: 1000)
        let older = newer.addingTimeInterval(-30)
        let result = ActivityPagination.apply_page(loadedIDs: [], page: [], rawCount: 30, pageLimit: 30,
                                                   cursor: older, previousCursor: newer)
        #expect(result.added.isEmpty)
        #expect(result.hasMore)
    }

    @Test func curseur_non_progressif_stoppe_meme_avec_nouveau_resultat() {
        let date = Date(timeIntervalSince1970: 1000)
        let result = ActivityPagination.apply_page(loadedIDs: [], page: [workout(id: "new", start: date)],
                                                   rawCount: 30, pageLimit: 30, cursor: date, previousCursor: date)
        #expect(result.added.count == 1)
        #expect(!result.hasMore)
    }
    @Test func liste_fusionnee_ne_devance_pas_les_pages_sante_non_lues() {
        let dates = dates(count: 4)
        let entries = [
            HistoryEntry.healthWorkout(workout(id: "old", start: dates[3])),
            HistoryEntry.healthWorkout(workout(id: "new", start: dates[0])),
            HistoryEntry.healthWorkout(workout(id: "boundary", start: dates[1]))
        ]
        let partial = ActivityPagination.eligible_entries(entries, cursor: dates[1], hasRemoteMore: true)
        #expect(partial.map(\.id) == ["workout-new", "workout-boundary"])
        let complete = ActivityPagination.eligible_entries(entries, cursor: dates[1], hasRemoteMore: false)
        #expect(complete.map(\.id) == ["workout-new", "workout-boundary", "workout-old"])
    }
}
