import Foundation
import MapKit
import Testing
import iWorkoutShared

@Suite("Région englobante du tracé")
struct GPSBoundingRegionTests {

    private func make_point(t: TimeInterval, latOffset: Double, lonOffset: Double) -> GPSSample {
        GPSSample(
            timestamp: Date(timeIntervalSince1970: t),
            latitude: 48.0 + latOffset,
            longitude: 2.0 + lonOffset,
            altitude: 0,
            horizontalAccuracy: 10,
            speedMs: 4
        )
    }

    @Test("Tracé vide : aucune région")
    func empty_track() {
        #expect(GPSMath.bounding_region(points: []) == nil)
    }

    @Test("Point unique : aucune région (pas de surface à cadrer)")
    func single_point() {
        #expect(GPSMath.bounding_region(points: [make_point(t: 0, latOffset: 0, lonOffset: 0)]) == nil)
    }

    @Test("Tracé au nord-est : centre et span cohérents")
    func northeast_track() {
        let points = [
            make_point(t: 0, latOffset: 0, lonOffset: 0),
            make_point(t: 30, latOffset: 0.01, lonOffset: 0.01)
        ]
        let region = GPSMath.bounding_region(points: points)
        #expect(region != nil)
        if let region {
            // Centre : milieu du tracé.
            #expect(abs(region.center.latitude - 48.005) < 0.0001)
            #expect(abs(region.center.longitude - 2.005) < 0.0001)
            // Span : 10 % d'écart × marge 1,25 = 0,0125 par axe (≥ plancher 0,005).
            #expect(abs(region.span.latitudeDelta - 0.0125) < 0.0001)
            #expect(abs(region.span.longitudeDelta - 0.0125) < 0.0001)
        }
    }

    @Test("Tracé minuscule : plancher de span appliqué")
    func tiny_track_floor() {
        let points = [
            make_point(t: 0, latOffset: 0, lonOffset: 0),
            make_point(t: 10, latOffset: 0.00001, lonOffset: 0.00001)
        ]
        let region = GPSMath.bounding_region(points: points)
        #expect(region != nil)
        if let region {
            #expect(region.span.latitudeDelta >= 0.005)
            #expect(region.span.longitudeDelta >= 0.005)
        }
    }
    @Test("Passage du méridien ±180° : cadrage local et non mondial")
    func antimeridian() {
        let a = GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0, longitude: 179.99, altitude: 0, horizontalAccuracy: 5, speedMs: 3)
        let b = GPSSample(timestamp: Date(timeIntervalSince1970: 60), latitude: 0.01, longitude: -179.99, altitude: 0, horizontalAccuracy: 5, speedMs: 3)
        let region = GPSMath.bounding_region(points: [a, b])
        #expect(abs(abs(region?.center.longitude ?? 0) - 180) < 0.001)
        #expect(abs((region?.span.longitudeDelta ?? 0) - 0.025) < 0.001)
    }
}
