import Foundation
import Testing
import iWorkoutShared

@Suite("Zones cardiaques")
struct HeartRateZoneTests {

    private var zones: HeartRateZones {
        HeartRateZones(zones: [
            HeartRateZone(index: 1, name: "Z1", upperBoundBpm: 120),
            HeartRateZone(index: 2, name: "Z2", upperBoundBpm: 140),
            HeartRateZone(index: 3, name: "Z3", upperBoundBpm: 160),
            HeartRateZone(index: 4, name: "Z4", upperBoundBpm: 175),
            HeartRateZone(index: 5, name: "Z5", upperBoundBpm: 200)
        ])
    }

    @Test("Index de zone : bornes inclusives")
    func zone_index_boundaries() {
        #expect(zones.zone_index(for_bpm: 120) == 1)
        #expect(zones.zone_index(for_bpm: 121) == 2)
        #expect(zones.zone_index(for_bpm: 140) == 2)
        #expect(zones.zone_index(for_bpm: 160) == 3)
        #expect(zones.zone_index(for_bpm: 175) == 4)
        #expect(zones.zone_index(for_bpm: 200) == 5)
    }

    @Test("Index de zone : sous la première borne → zone 1, au-dessus de la dernière → zone 5")
    func zone_index_out_of_range() {
        #expect(zones.zone_index(for_bpm: 50) == 1)
        #expect(zones.zone_index(for_bpm: 250) == 5)
    }

    @Test("Répartition du temps par zone")
    func accumulate_zone_seconds() {
        let base = Date(timeIntervalSince1970: 0)
        // Échantillons toutes les 30 s (plafond d'intervalle cohérent).
        let samples = [
            MetricSample(timestamp: base.addingTimeInterval(0), value: 130),   // Z2
            MetricSample(timestamp: base.addingTimeInterval(30), value: 130),  // Z2
            MetricSample(timestamp: base.addingTimeInterval(60), value: 130),  // Z2
            MetricSample(timestamp: base.addingTimeInterval(90), value: 130),  // Z2
            MetricSample(timestamp: base.addingTimeInterval(120), value: 180), // Z5
            MetricSample(timestamp: base.addingTimeInterval(150), value: 180), // Z5
            MetricSample(timestamp: base.addingTimeInterval(180), value: 180)  // Z5
        ]
        let result = ZoneCalculator.accumulate_zone_seconds(
            heart_rate_samples: samples,
            zones: zones,
            end: base.addingTimeInterval(200)
        )
        // Z2 : 0→120 s = 120 s ; Z5 : 120→200 s = 80 s
        #expect(abs((result[2] ?? 0) - 120) < 0.001)
        #expect(abs((result[5] ?? 0) - 80) < 0.001)
        #expect(result[1] == nil)
    }

    @Test("Répartition : intervalle incohérent ignoré")
    func accumulate_skips_bad_gap() {
        let base = Date(timeIntervalSince1970: 0)
        let samples = [
            MetricSample(timestamp: base.addingTimeInterval(0), value: 130),
            MetricSample(timestamp: base.addingTimeInterval(600), value: 130) // écart > 30 s
        ]
        let result = ZoneCalculator.accumulate_zone_seconds(
            heart_rate_samples: samples,
            zones: zones,
            end: base.addingTimeInterval(600)
        )
        #expect(result.isEmpty)
    }
}

@Suite("IW fiabilité — zones")
struct ZoneReliabilityTests {
    @Test func unsorted_samples_and_pauses_never_overcount() {
        let t = Date(timeIntervalSince1970: 100)
        let samples = [
            MetricSample(timestamp: t.addingTimeInterval(30), value: 150),
            MetricSample(timestamp: t, value: 130),
            MetricSample(timestamp: t.addingTimeInterval(20), value: 130)
        ]
        let pause = PauseInterval(start: t.addingTimeInterval(10), end: t.addingTimeInterval(25))
        let result = ZoneCalculator.accumulate_zone_seconds(heart_rate_samples: samples, zones: .defaults,
            end: t.addingTimeInterval(40), start: t, pauses: [pause])
        #expect(result[2] == 15)
        #expect(result[3] == 10)
        #expect(result.values.reduce(0, +) == 25)
    }
}
