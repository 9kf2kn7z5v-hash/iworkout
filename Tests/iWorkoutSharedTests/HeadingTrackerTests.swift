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

@Suite("Direction au poignet")
struct TravelHeadingTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func point(_ second: Double, north: Double, east: Double, speed: Double) -> GPSSample {
        GPSSample(timestamp: t0.addingTimeInterval(second), latitude: 48.85 + north / 111_195, longitude: 2.35 + east / 73_160,
                  altitude: 35, horizontalAccuracy: 5, speedMs: speed)
    }

    @Test("Montre immobile : la dérive du GPS ne fait pas bouger la flèche")
    func still() {
        var direction = TravelHeading(), points: [GPSSample] = [], shown = Set<Double>()
        let compass = HeadingReading(headingDegrees: 40, isReliable: true)
        for second in 0..<60 {
            // Dérive de 12 m, tantôt à l'est, tantôt à l'ouest.
            points.append(point(Double(second), north: 0, east: second % 4 < 2 ? 6 : -6, speed: 0.1))
            let now = t0.addingTimeInterval(Double(second))
            direction.update(travel: WindRelativeMath.recent_runner_heading(points: points, now: now), compass: compass, now: now)
            if let value = direction.reading.headingDegrees { shown.insert(value) }
        }
        #expect(shown == [40])
    }

    @Test("En courant, la direction du déplacement remplace la boussole, puis lui rend la main")
    func moving() {
        var direction = TravelHeading(), points: [GPSSample] = [], changes = 0, last: Double?
        for second in 0..<60 {
            let now = t0.addingTimeInterval(Double(second)), runs = second < 40
            if runs { points.append(point(Double(second), north: 0, east: Double(second) * 3, speed: 3)) }
            direction.update(travel: runs ? WindRelativeMath.recent_runner_heading(points: points, now: now) : nil,
                             compass: HeadingReading(headingDegrees: 200, isReliable: true), now: now)
            let value = direction.reading.headingDegrees
            if let value, let last, abs(value - last) > 5 { changes += 1 }
            last = value
            if second == 30 { #expect(abs((value ?? 0) - 90) < 1) }
        }
        #expect(last == 200)
        #expect(changes == 2)
    }

    @Test("Une source qui va et vient ne fait pas sauter la flèche")
    func flicker() {
        var direction = TravelHeading()
        for second in 0..<30 {
            direction.update(travel: second.isMultiple(of: 2) ? 270 : nil, compass: HeadingReading(headingDegrees: 90, isReliable: true),
                             now: t0.addingTimeInterval(Double(second)))
            #expect(direction.reading.headingDegrees == 90)
        }
    }

    @Test("Le mot affiché garde une marge à la limite entre deux côtés")
    func side_margin() {
        #expect(WindRelativeMath.side(wind_from: 47, runner_heading: 0) == .right)
        #expect(WindRelativeMath.side(wind_from: 47, runner_heading: 0, previous: .front) == .front)
        #expect(WindRelativeMath.side(wind_from: 60, runner_heading: 0, previous: .front) == .right)
        #expect(WindRelativeMath.side(wind_from: 312, runner_heading: 0, previous: .front) == .front)
    }
}
