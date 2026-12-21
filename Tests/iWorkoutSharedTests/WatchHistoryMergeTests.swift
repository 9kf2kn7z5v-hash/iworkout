import Foundation
import Testing
import iWorkoutShared

@Suite("Fusion de l'historique montre (HK + locales, dédoublonnage, top 20)")
struct WatchHistoryMergeTests {

    private func make_session(
        id: UUID,
        start: TimeInterval,
        sourceDevice: String = "watch",
        healthKitUUID: String? = nil
    ) -> RunningSession {
        var session = RunningSession(
            id: id,
            startDate: Date(timeIntervalSince1970: start),
            endDate: Date(timeIntervalSince1970: start + 3000),
            sourceDevice: sourceDevice
        )
        session.healthKitUUID = healthKitUUID
        return session
    }

    private func make_workout(id: String, start: TimeInterval, sourceName: String = "Autre App") -> HealthWorkout {
        HealthWorkout(
            id: id,
            startDate: Date(timeIntervalSince1970: start),
            duration: 3000,
            activityTypeName: "Course à pied",
            sourceName: sourceName,
            distanceMeters: 5000,
            avgPaceSecPerKm: 330,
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

    @Test("Séance locale portant l'UUID du HKWorkout finalisé : la copie Santé n'est pas listée en double")
    func live_session_deduplicated_by_healthkit_uuid() {
        let hkUUID = UUID().uuidString
        let local = make_session(id: UUID(), start: 1_700_000_000, healthKitUUID: hkUUID)
        let hkCopy = make_workout(id: hkUUID, start: 1_700_000_000, sourceName: "iWorkout")

        let entries = HistoryEntry.merge_watch_history(sessions: [local], workouts: [hkCopy], limit: 20)

        #expect(entries.count == 1)
        if case .session(let session) = entries.first {
            #expect(session.id == local.id)
        } else {
            Issue.record("L'entrée doit être la séance locale, pas la copie Santé.")
        }
    }

    @Test("Séance importée (id = UUID de l'activité) : dédoublonnée par identifiant de séance")
    func imported_session_deduplicated_by_session_id() {
        let hkID = UUID().uuidString
        let imported = make_session(id: UUID(uuidString: hkID)!, start: 1_700_000_000, sourceDevice: HealthWorkoutImporter.sourceDevice)
        let hkCopy = make_workout(id: hkID, start: 1_700_000_000)

        let entries = HistoryEntry.merge_watch_history(sessions: [imported], workouts: [hkCopy], limit: 20)

        #expect(entries.count == 1)
        if case .session(let session) = entries.first {
            #expect(session.id.uuidString == hkID)
        } else {
            Issue.record("L'entrée doit être la séance importée, pas la copie Santé.")
        }
    }

    @Test("Activité d'une autre application : conservée (aucun filtre sur l'app source)")
    func foreign_app_workout_kept() {
        let workout = make_workout(id: UUID().uuidString, start: 1_700_000_000, sourceName: "Strava")

        let entries = HistoryEntry.merge_watch_history(sessions: [], workouts: [workout], limit: 20)

        #expect(entries.count == 1)
        if case .healthWorkout(let stored) = entries.first {
            #expect(stored.sourceName == "Strava")
        } else {
            Issue.record("L'entrée doit être l'activité Santé étrangère.")
        }
    }

    @Test("Tri par date décroissante et limite de 20 entrées consultables")
    func sorted_descending_and_limited_to_20() {
        var sessions: [RunningSession] = []
        var workouts: [HealthWorkout] = []
        // 12 séances locales + 15 activités = 27 entrées distinctes.
        for index in 0..<12 {
            sessions.append(make_session(id: UUID(), start: 1_700_000_000 + Double(index) * 1000))
        }
        for index in 0..<15 {
            workouts.append(make_workout(id: UUID().uuidString, start: 1_700_500_000 + Double(index) * 1000))
        }

        let entries = HistoryEntry.merge_watch_history(sessions: sessions, workouts: workouts, limit: 20)

        #expect(entries.count == 20)
        for index in 1..<entries.count {
            #expect(entries[index - 1].startDate >= entries[index].startDate)
        }
        // L'entrée la plus récente est une activité Santé (dates supérieures aux séances).
        if case .healthWorkout = entries.first {
            // Attendu : le top 20 commence bien par les activités les plus récentes.
        } else {
            Issue.record("La première entrée doit être l'activité Santé la plus récente.")
        }
    }
}
