import Foundation
import Testing
import iWorkoutShared

@Suite("Statistiques agrégées")
struct StatsAggregatorTests {

    private func make_session() -> RunningSession {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var session = RunningSession(
            id: UUID(),
            startDate: base,
            endDate: base.addingTimeInterval(3000),
            sourceDevice: "watch"
        )
        session.activeDuration = 2800
        session.distanceMeters = 6400
        session.heartRateSamples = [
            MetricSample(timestamp: base.addingTimeInterval(60), value: 150),
            MetricSample(timestamp: base.addingTimeInterval(90), value: 160),
            MetricSample(timestamp: base.addingTimeInterval(120), value: 170)
        ]
        session.powerSamples = [
            MetricSample(timestamp: base.addingTimeInterval(60), value: 250),
            MetricSample(timestamp: base.addingTimeInterval(120), value: 300)
        ]
        session.cadenceSamples = [
            MetricSample(timestamp: base.addingTimeInterval(60), value: 165),
            MetricSample(timestamp: base.addingTimeInterval(120), value: 175)
        ]
        return session
    }

    @Test("Moyennes et maximums calculés depuis les échantillons")
    func aggregates_from_samples() {
        var session = make_session()
        StatsAggregator.apply_statistics(to: &session)

        #expect(abs((session.avgHeartRate ?? 0) - 160) < 0.001)
        #expect(session.maxHeartRate == 170)
        #expect(abs((session.avgPower ?? 0) - 275) < 0.001)
        #expect(session.maxPower == 300)
        #expect(abs((session.avgCadence ?? 0) - 170) < 0.001)
        #expect(session.maxCadence == 175)
    }

    @Test("La FC moyenne suit le temps, pas le nombre de mesures")
    func heart_rate_is_time_weighted() {
        var session = make_session()
        session.endDate = session.startDate.addingTimeInterval(200)
        // 100 s à 120 bpm mesurées toutes les 20 s, puis 100 s à 160 bpm mesurées chaque seconde.
        session.heartRateSamples = stride(from: 0.0, to: 100, by: 20).map { MetricSample(timestamp: session.startDate.addingTimeInterval($0), value: 120) }
            + stride(from: 100.0, through: 200, by: 1).map { MetricSample(timestamp: session.startDate.addingTimeInterval($0), value: 160) }
        StatsAggregator.apply_statistics(to: &session)
        #expect(abs((session.avgHeartRate ?? 0) - 140) < 0.5)
    }

    @Test("Séance sans échantillons : agrégats nuls, pas de crash")
    func empty_samples_safe() {
        var session = make_session()
        session.heartRateSamples = []
        session.powerSamples = []
        session.cadenceSamples = []
        StatsAggregator.apply_statistics(to: &session)

        #expect(session.avgHeartRate == nil)
        #expect(session.maxHeartRate == nil)
        #expect(session.avgPower == nil)
        #expect(session.zoneSeconds.isEmpty)
    }

    @Test("Temps par zone recalculé avec les zones de la séance")
    func zone_times_recomputed() {
        var session = make_session()
        // Zones étroites : 150 → Z2, 160-170 → Z3
        session.heartRateZones = HeartRateZones(zones: [
            HeartRateZone(index: 1, name: "Z1", upperBoundBpm: 130),
            HeartRateZone(index: 2, name: "Z2", upperBoundBpm: 155),
            HeartRateZone(index: 3, name: "Z3", upperBoundBpm: 175),
            HeartRateZone(index: 4, name: "Z4", upperBoundBpm: 190),
            HeartRateZone(index: 5, name: "Z5", upperBoundBpm: 220)
        ])
        StatsAggregator.apply_statistics(to: &session)

        // Échantillons à t+60/90/120 : intervalles de 30 s → Z2: 30 s, Z3: 30 s
        // (l'intervalle 120→fin dépasse le plafond de 30 s et est ignoré)
        #expect(abs((session.zoneSeconds[2] ?? 0) - 30) < 0.001)
        #expect(abs((session.zoneSeconds[3] ?? 0) - 30) < 0.001)
    }
    @Test("Les agrégats ignorent les mesures non finies, hors séance et pendant les pauses")
    func invalid_and_paused_samples() {
        var session = make_session()
        let start = session.startDate
        session.pauses = [PauseInterval(start: start.addingTimeInterval(80), end: start.addingTimeInterval(110))]
        session.heartRateSamples += [
            MetricSample(timestamp: start.addingTimeInterval(20), value: .nan),
            MetricSample(timestamp: start.addingTimeInterval(50), value: -1),
            MetricSample(timestamp: session.endDate.addingTimeInterval(1), value: 250)
        ]
        StatsAggregator.apply_statistics(to: &session)
        #expect(session.avgHeartRate == 160)
        #expect(session.minHeartRate == 150)
        #expect(session.maxHeartRate == 170)
        #expect(session.startHeartRate == 150)
        #expect(session.endHeartRate == 170)
    }

    @Test("Un résumé déjà sauvegardé ne perd pas ses agrégats en récupération")
    func preserve_existing_summary() {
        var session = make_session()
        session.heartRateSamples = []
        session.avgHeartRate = 150
        session.maxHeartRate = .infinity
        StatsAggregator.apply_statistics(to: &session)
        #expect(session.avgHeartRate == 150)
        #expect(session.maxHeartRate == nil)
    }
}
