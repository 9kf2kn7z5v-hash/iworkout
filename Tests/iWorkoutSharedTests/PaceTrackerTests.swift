import Foundation
import Testing
import iWorkoutShared

@Suite("PaceTracker")
struct PaceTrackerTests {

    @Test("Allure stable : distance constante dans la fenêtre")
    func steady_pace() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        // 3 m/s pendant 60 s : allure ≈ 333 s/km (5'33"/km)
        for second in 0...60 {
            tracker.add_point(time: TimeInterval(second), distance: Double(second) * 3)
        }
        let pace = tracker.currentPaceSecPerKm
        #expect(pace != nil)
        if let pace {
            #expect(abs(pace - 333.33) < 5, "allure obtenue : \(pace)")
        }
        #expect(abs(tracker.totalDistanceMeters - 180) < 0.001)
    }

    @Test("Distance insuffisante : allure non affichée")
    func insufficient_distance() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        tracker.add_point(time: 0, distance: 0)
        tracker.add_point(time: 5, distance: 10)
        #expect(tracker.currentPaceSecPerKm == nil)
    }

    @Test("Points incohérents (distance décroissante) ignorés")
    func inconsistent_points_ignored() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        tracker.add_point(time: 0, distance: 0)
        tracker.add_point(time: 10, distance: 30)
        tracker.add_point(time: 20, distance: 10) // recule : ignoré
        #expect(abs(tracker.totalDistanceMeters - 30) < 0.001)
    }

    @Test("Reset : état initial restauré")
    func reset_clears_state() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        for second in 0...60 {
            tracker.add_point(time: TimeInterval(second), distance: Double(second) * 3)
        }
        tracker.reset()
        #expect(tracker.currentPaceSecPerKm == nil)
        #expect(tracker.totalDistanceMeters == 0)
    }

    @Test("Lissage : une variation brutale n'apparaît pas en pleine amplitude")
    func smoothing_damps_jumps() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        // Phase rapide puis phase lente ; le lissé doit rester entre les deux bornes.
        for second in 0...40 {
            let speed = second < 20 ? 4.0 : 1.0
            let distance = second < 20
                ? Double(second) * 4
                : 80 + Double(second - 20) * 1
            tracker.add_point(time: TimeInterval(second), distance: distance)
        }
        let pace = tracker.currentPaceSecPerKm
        #expect(pace != nil)
        if let pace {
            let fastPace = 250.0   // 4 m/s
            let slowPace = 1000.0  // 1 m/s
            #expect(pace > fastPace && pace < slowPace, "allure lissée : \(pace)")
        }
    }
}

@Suite("IW fiabilité — allure instantanée")
struct PaceReliabilityTests {
    @Test func stationary_pace_expires() {
        var tracker = PaceTracker(windowSeconds: 30, minDistanceMeters: 20)
        for t in 0...30 { tracker.add_point(time: Double(t), distance: Double(t) * 3) }
        #expect(tracker.currentPaceSecPerKm != nil)
        for t in 31...61 { tracker.add_point(time: Double(t), distance: 90) }
        #expect(tracker.currentPaceSecPerKm == nil)
    }

    @Test func missing_sensor_expires_pace() {
        var tracker = PaceTracker()
        tracker.add_point(time: 0, distance: 0)
        tracker.add_point(time: 10, distance: 30)
        #expect(tracker.currentPaceSecPerKm != nil)
        tracker.expire_if_stale(at: 41)
        #expect(tracker.currentPaceSecPerKm == nil)
    }

    @Test func rejected_sample_does_not_change_ema() {
        var tracker = PaceTracker()
        tracker.add_point(time: 0, distance: 0)
        tracker.add_point(time: 10, distance: 30)
        let prior = tracker.currentPaceSecPerKm
        tracker.add_point(time: 5, distance: 90)
        tracker.add_point(time: 20, distance: .infinity)
        #expect(tracker.currentPaceSecPerKm == prior)
        #expect(tracker.totalDistanceMeters == 30)
    }
}
