import Foundation
import Testing
@testable import iWorkoutShared

/// Défauts relevés sur une vraie sortie de 13 km : dénivelé, vitesse maximale, cadence et qualité GPS.
@Suite("Lissage des mesures en direct")
struct LiveSmoothingTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(_ second: Double, _ altitude: Double, accuracy: Double? = 3) -> GPSSample {
        GPSSample(timestamp: start + second, latitude: 46.16 + second / 40_000, longitude: -1.15, altitude: altitude,
                  horizontalAccuracy: 5, speedMs: 3, verticalAccuracy: accuracy)
    }
    private func live(_ points: [GPSSample]) -> Double? {
        var tracker = ElevationGainTracker()
        points.forEach { tracker.add($0) }
        return tracker.gainMeters
    }
    private func report(_ points: [GPSSample]) -> Double { ElevationAnalyzer.compute(points: points).positiveElevationM }

    @Test("Parcours plat : le bruit du GPS ne s'additionne plus")
    func flat() throws {
        // Bruit de ± 2,5 m, reproductible, comme celui de la montre.
        var seed: UInt64 = 42
        let track = (0..<1800).map { i -> GPSSample in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return point(Double(i) * 2, 5 + (Double(seed >> 40) / Double(1 << 24) - 0.5) * 5)
        }
        #expect(try #require(live(track)) < 5)
        #expect(report(track) < 5)
    }

    @Test("Une vraie côte garde sa hauteur, en direct comme après la séance")
    func climb() throws {
        let track = (0...600).map { point(Double($0), min(60, Double($0) / 5)) }
        #expect(abs(try #require(live(track)) - 60) < 4)
        #expect(abs(report(track) - 60) < 4)
    }

    @Test("Une altitude très imprécise à la reprise ne bloque plus le reste de la séance")
    func poor_reference() throws {
        let track = [point(0, 0, accuracy: 173)] + (1...300).map { point(Double($0), Double($0) / 5) }
        #expect(report(track) > 50)
        #expect(try #require(live(track)) > 50)
    }

    @Test("Aucun dénivelé compté à travers une pause ; sans altitude, rien n'est affiché")
    func pause() {
        var tracker = ElevationGainTracker()
        #expect(tracker.gainMeters == nil)
        tracker.add(point(0, 10, accuracy: -1))
        #expect(tracker.gainMeters == nil)
        for i in 0..<30 { tracker.add(point(Double(i), 10)) }
        tracker.begin_segment()
        for i in 40..<70 { tracker.add(point(Double(i), 50)) }
        #expect(tracker.gainMeters == 0)
        // Un relevé en retard est ignoré.
        tracker.add(point(5, 500))
        #expect(tracker.gainMeters == 0)
    }

    @Test("Vitesse maximale : le capteur d'abord, puis la distance tenue 20 secondes")
    func speed() throws {
        let steady = stride(from: 0.0, through: 120, by: 5).map { MetricSample(timestamp: start + $0, value: $0 * 3) }
        // Un paquet de 30 m arrive en avance : 5 secondes à 9 m/s qui n'ont pas eu lieu.
        let burst = steady.map { MetricSample(timestamp: $0.timestamp, value: $0.value + ($0.timestamp == start + 60 ? 30 : 0)) }
        #expect(try #require(SpeedPeak.max_kmh(speeds: [], distances: steady)) == 10.8)
        #expect(try #require(SpeedPeak.max_kmh(speeds: [], distances: burst)) < 17)
        let sensor = [3.0, 4.2, 80].map { MetricSample(timestamp: start, value: $0) }
        #expect(abs(try #require(SpeedPeak.max_kmh(speeds: sensor, distances: burst)) - 15.12) < 0.001)
        #expect(SpeedPeak.max_kmh(speeds: [], distances: []) == nil)
        #expect(SpeedPeak.max_kmh(speeds: [], distances: Array(steady.prefix(3))) == nil)
        // Rien n'est mesuré à travers une pause.
        #expect(SpeedPeak.max_kmh(speeds: [], distances: Array(steady.prefix(6)), pauses: [PauseInterval(start: start + 10, end: start + 12)]) == nil)
    }

    @Test("Cadence régulière malgré des paquets de pas irréguliers")
    func cadence() {
        var tracker = LiveCadenceTracker(), values: [Double] = []
        // 170 pas par minute ; un paquet sur deux arrive avec 1,2 seconde de décalage.
        for i in 0..<60 {
            let time = Double(i) * 2.5
            let seen = (time + (i % 2 == 0 ? 0 : 1.2)) * 170 / 60
            if let sample = tracker.ingest_steps(seen, at: start + time) { values.append(sample.value) }
        }
        #expect(values.dropFirst(6).allSatisfy { (150...190).contains($0) }, "\(values)")
        // Un arrêt se voit en moins de 15 secondes.
        var last = 1.0
        for i in 1...6 { last = tracker.ingest_steps(500, at: start + 150 + Double(i) * 2.5)?.value ?? last }
        #expect(last == 0)
    }

    @Test("Une pause voulue n'est ni une coupure du GPS, ni un saut")
    func gps_pause() {
        var filter = GPSPointFilter()
        #expect(filter.ingest(point(0, 0)) == .accepted)
        filter.begin_segment()
        #expect(filter.ingest(point(167, 0)) == .accepted)
        #expect(filter.gaps.isEmpty)
        #expect(filter.ingest(point(187, 0)) == .accepted)
        #expect(filter.gaps == [20])
    }
}
