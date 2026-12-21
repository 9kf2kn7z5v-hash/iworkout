import Foundation
import Testing
import iWorkoutShared

@Suite("Historique unifié")
struct HistoryEntryTests {

    private func make_session(start: Date) -> RunningSession {
        RunningSession(
            id: UUID(),
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            sourceDevice: "Apple Watch"
        )
    }

    private func make_workout(start: Date, id: String = UUID().uuidString) -> HealthWorkout {
        HealthWorkout(
            id: id,
            startDate: start,
            duration: 3600,
            activityTypeName: "Course en extérieur",
            sourceName: "Apple Watch",
            distanceMeters: 5000,
            avgPaceSecPerKm: 420,
            minHeartRate: 100,
            avgHeartRate: 150,
            maxHeartRate: 175,
            activeEnergyKcal: 300,
            routePoints: [],
            heartRateSamples: [],
            vo2maxMlPerKgMin: nil,
            gpsMeanAccuracyMeters: nil,
            gpsWorstAccuracyMeters: nil
        )
    }

    @Test("Fusion : triées par date décroissante")
    func merge_sorts_descending() {
        let base = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let oldSession = make_session(start: base)
        let recentWorkout = make_workout(start: base.addingTimeInterval(86_400))
        let midSession = make_session(start: base.addingTimeInterval(43_200))

        let entries = HistoryEntry.merge_and_sort(sessions: [oldSession, midSession], workouts: [recentWorkout])

        #expect(entries.count == 3)
        #expect(entries[0].startDate == recentWorkout.startDate)
        #expect(entries[1].startDate == midSession.startDate)
        #expect(entries[2].startDate == oldSession.startDate)
    }

    @Test("Fusion : listes vides → historique vide")
    func merge_empty_inputs() {
        let entries = HistoryEntry.merge_and_sort(sessions: [], workouts: [])
        #expect(entries.isEmpty)
    }

    @Test("Identifiants uniques entre séances et activités")
    func ids_are_unique_across_kinds() {
        let base = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let session = make_session(start: base)
        let workout = make_workout(start: base)

        let entries = HistoryEntry.merge_and_sort(sessions: [session], workouts: [workout])

        let ids = Set(entries.map { $0.id })
        #expect(ids.count == 2)
    }

    @Test("Activité Santé importée comme séance iWorkout → pas de doublon")
    func imported_workout_not_listed_twice() {
        let base = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let workoutUUID = UUID()
        let workout = make_workout(start: base, id: workoutUUID.uuidString)
        // La séance importée porte l'identifiant HealthKit de l'activité d'origine.
        let imported = RunningSession(
            id: workoutUUID,
            startDate: base,
            endDate: base.addingTimeInterval(3600),
            sourceDevice: HealthWorkoutImporter.sourceDevice
        )

        let entries = HistoryEntry.merge_and_sort(sessions: [imported], workouts: [workout])

        #expect(entries.count == 1, "l'activité importée doit remplacer son entrée Santé")
        if case .session = entries[0] {
            // OK : c'est bien la séance (vue d'analyse complète) qui est listée.
        } else {
            Issue.record("la séance importée doit être l'entrée conservée")
        }
    }
}
