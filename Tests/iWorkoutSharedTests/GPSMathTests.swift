import Foundation
import Testing
import iWorkoutShared

@Suite("Longueur de tracé GPS")
struct GPSMathTests {

    private func make_point(t: TimeInterval, metersNorth: Double) -> GPSSample {
        let latDelta = metersNorth / 111320.0
        return GPSSample(
            timestamp: Date(timeIntervalSince1970: t),
            latitude: 48.0 + latDelta,
            longitude: 2.0,
            altitude: 0,
            horizontalAccuracy: 10,
            speedMs: 4
        )
    }

    @Test("Tracé vide : longueur nulle")
    func empty_track() {
        #expect(GPSMath.track_length_meters([]) == 0)
    }

    @Test("Points alignés au nord : somme des segments")
    func aligned_track() {
        // 0 m → 100 m → 100 m : total ≈ 200 m.
        let points = [
            make_point(t: 0, metersNorth: 0),
            make_point(t: 25, metersNorth: 100),
            make_point(t: 50, metersNorth: 200)
        ]
        let length = GPSMath.track_length_meters(points)
        #expect(abs(length - 200) < 2, "longueur obtenue : \(length)")
    }

    @Test("Point unique : longueur nulle")
    func single_point() {
        let length = GPSMath.track_length_meters([make_point(t: 0, metersNorth: 0)])
        #expect(length == 0)
    }
}
