import Foundation
import Testing
import iWorkoutShared

@Suite("Filtre de points GPS")
struct GPSPointFilterTests {

    /// Point à `metersNorth` mètres au nord de (48°N, 2°E), au temps `t`.
    private func make_point(t: TimeInterval, metersNorth: Double, accuracy: Double = 10) -> GPSSample {
        let latDelta = metersNorth / 111320.0
        return GPSSample(
            timestamp: Date(timeIntervalSince1970: t),
            latitude: 48.0 + latDelta,
            longitude: 2.0,
            altitude: 0,
            horizontalAccuracy: accuracy,
            speedMs: 4
        )
    }

    @Test("Premier point valide accepté")
    func first_point_accepted() {
        var filter = GPSPointFilter()
        let outcome = filter.ingest(make_point(t: 0, metersNorth: 0))
        #expect(outcome == .accepted)
        #expect(filter.rejectedCount == 0)
    }

    @Test("Précision absente ou hors seuil : rejetée")
    func bad_accuracy_rejected() {
        var filter = GPSPointFilter()
        #expect(filter.ingest(make_point(t: 0, metersNorth: 0, accuracy: 0)) == .rejected(.badAccuracy))
        #expect(filter.ingest(make_point(t: 1, metersNorth: 4, accuracy: 50)) == .rejected(.badAccuracy))
        #expect(filter.rejectedCount == 2)
    }

    @Test("Point trop proche dans le temps : rejeté (dédoublonnage)")
    func too_soon_rejected() {
        var filter = GPSPointFilter()
        _ = filter.ingest(make_point(t: 0, metersNorth: 0))
        let outcome = filter.ingest(make_point(t: 0.3, metersNorth: 1))
        #expect(outcome == .rejected(.tooSoon))
    }

    @Test("Saut spatial incohérent : rejeté, référence conservée")
    func jump_rejected_reference_kept() {
        var filter = GPSPointFilter()
        _ = filter.ingest(make_point(t: 0, metersNorth: 0))
        // 100 m en 1 s = 100 m/s : artefact GPS (max autorisé 12 × 1 × 2 = 24 m).
        let jumped = filter.ingest(make_point(t: 1, metersNorth: 100))
        #expect(jumped == .rejected(.jump))
        // Le point suivant, cohérent avec la référence initiale, est réaccepté.
        let back = filter.ingest(make_point(t: 2, metersNorth: 4))
        #expect(back == .accepted)
        #expect(filter.rejectedCount == 1)
    }

    @Test("Course régulière à 4 m/s : tous les points acceptés")
    func steady_run_accepted() {
        var filter = GPSPointFilter()
        for second in 0...30 {
            let outcome = filter.ingest(make_point(t: TimeInterval(second), metersNorth: Double(second) * 4))
            #expect(outcome == .accepted)
        }
        #expect(filter.rejectedCount == 0)
        #expect(filter.gaps.isEmpty)
    }

    @Test("Coupure GPS détectée au-delà du seuil")
    func gap_detected() {
        var filter = GPSPointFilter()
        _ = filter.ingest(make_point(t: 0, metersNorth: 0))
        // 8 s sans point (seuil 5 s), déplacement cohérent (32 m ≤ 12 × 8 × 2).
        let outcome = filter.ingest(make_point(t: 8, metersNorth: 32))
        #expect(outcome == .accepted)
        #expect(filter.gaps.count == 1)
        if let gap = filter.gaps.first {
            #expect(abs(gap - 8) < 0.001)
        }
    }

    @Test("Reset : état initial restauré")
    func reset_clears_state() {
        var filter = GPSPointFilter()
        _ = filter.ingest(make_point(t: 0, metersNorth: 0))
        _ = filter.ingest(make_point(t: 8, metersNorth: 32))
        filter.reset()
        #expect(filter.rejectedCount == 0)
        #expect(filter.gaps.isEmpty)
        // Après reset, un premier point est à nouveau accepté.
        #expect(filter.ingest(make_point(t: 100, metersNorth: 0)) == .accepted)
    }
}
