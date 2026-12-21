import Foundation
import Testing
import iWorkoutShared

@Suite("Suivi de cap (boussole)")
struct HeadingTrackerTests {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Première mesure : cap exact, fiable")
    func first_reading() {
        var tracker = HeadingTracker()
        tracker.feed(headingDegrees: 90, at: t0)
        let reading = tracker.reading(now: t0)
        #expect(reading.headingDegrees != nil)
        if let heading = reading.headingDegrees {
            #expect(abs(heading - 90) < 0.001)
        }
        #expect(reading.isReliable == true)
    }

    @Test("Lissage circulaire à la traverse de 0°")
    func smoothing_across_zero() {
        var tracker = HeadingTracker()
        tracker.feed(headingDegrees: 350, at: t0)
        // Rotation horaire de 20° : 350 → 10 (pas de boucle vers 180).
        tracker.feed(headingDegrees: 10, at: t0.addingTimeInterval(1))
        let reading = tracker.reading(now: t0.addingTimeInterval(1))
        #expect(reading.headingDegrees != nil)
        if let heading = reading.headingDegrees {
            // Entre 350 et 10 par le plus court chemin : ~354°.
            #expect(heading > 340 && heading < 360, "cap obtenu : \(heading)")
        }
    }

    @Test("Mesures trop anciennes : non fiable")
    func stale_readings_unreliable() {
        var tracker = HeadingTracker(staleSeconds: 3)
        tracker.feed(headingDegrees: 90, at: t0)
        // Lecture 10 s après la dernière mesure (seuil 3 s).
        let reading = tracker.reading(now: t0.addingTimeInterval(10))
        #expect(reading.isReliable == false)
        #expect(reading.headingDegrees != nil)
    }

    @Test("Dispersion excessive : non fiable")
    func unstable_readings_unreliable() {
        var tracker = HeadingTracker(instabilityDegrees: 45)
        // Caps qui oscillent de 180° à chaque seconde : dispersion maximale.
        for index in 0..<5 {
            let heading = index % 2 == 0 ? 0.0 : 180.0
            tracker.feed(headingDegrees: heading, at: t0.addingTimeInterval(TimeInterval(index)))
        }
        let reading = tracker.reading(now: t0.addingTimeInterval(4))
        #expect(reading.isReliable == false)
    }

    @Test("Caps stables : fiable")
    func stable_readings_reliable() {
        var tracker = HeadingTracker(instabilityDegrees: 45)
        for index in 0..<5 {
            // Légère dérive de 2°/s : dispersion négligeable.
            tracker.feed(headingDegrees: Double(index) * 2, at: t0.addingTimeInterval(TimeInterval(index)))
        }
        let reading = tracker.reading(now: t0.addingTimeInterval(4))
        #expect(reading.isReliable == true)
    }

    @Test("Reset : aucune lecture avant nouvelle mesure")
    func reset_clears() {
        var tracker = HeadingTracker()
        tracker.feed(headingDegrees: 90, at: t0)
        tracker.reset()
        let reading = tracker.reading(now: t0)
        #expect(reading.headingDegrees == nil)
        #expect(reading.isReliable == false)
    }
}
