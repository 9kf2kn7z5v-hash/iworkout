import Foundation
import Testing
import iWorkoutShared

@Suite("RunningMath")
struct RunningMathTests {

    @Test("Haversine : 1 degré de latitude ≈ 111,2 km")
    func haversine_degrees_latitude() {
        let meters = RunningMath.haversine_meters(
            from_lat: 48.0, from_lon: 2.0,
            to_lat: 49.0, to_lon: 2.0
        )
        #expect(abs(meters - 111_195) < 200, "mètres obtenus : \(meters)")
    }

    @Test("Haversine : même point = 0 mètre")
    func haversine_same_point() {
        let meters = RunningMath.haversine_meters(
            from_lat: 48.85, from_lon: 2.35,
            to_lat: 48.85, to_lon: 2.35
        )
        #expect(abs(meters) < 0.001)
    }

    @Test("Allure : temps actif / distance")
    func pace_basic() {
        // 10 minutes pour 2 km → 300 s/km
        let pace = RunningMath.pace_sec_per_km(active_seconds: 600, distance_meters: 2000)
        #expect(pace != nil)
        if let pace {
            #expect(abs(pace - 300) < 0.001)
        }
    }

    @Test("Allure : distance nulle → nil (pas de division par zéro)")
    func pace_zero_distance() {
        #expect(RunningMath.pace_sec_per_km(active_seconds: 600, distance_meters: 0) == nil)
        #expect(RunningMath.pace_sec_per_km(active_seconds: 600, distance_meters: -5) == nil)
    }

    @Test("Vitesse : distance / temps en km/h")
    func speed_basic() {
        // 10 km en 1 heure → 10 km/h
        let speed = RunningMath.speed_kmh(distance_meters: 10_000, seconds: 3600)
        #expect(speed != nil)
        if let speed {
            #expect(abs(speed - 10) < 0.001)
        }
    }

    @Test("Vitesse : temps nul → nil")
    func speed_zero_time() {
        #expect(RunningMath.speed_kmh(distance_meters: 1000, seconds: 0) == nil)
        #expect(RunningMath.speed_kmh(distance_meters: 1000, seconds: -1) == nil)
    }

    @Test("Durée active : plusieurs pauses soustraites")
    func active_duration_with_pauses() {
        let start = Date(timeIntervalSince1970: 0)
        let end = Date(timeIntervalSince1970: 3600)
        let pauses = [
            PauseInterval(start: Date(timeIntervalSince1970: 600), end: Date(timeIntervalSince1970: 900)),
            PauseInterval(start: Date(timeIntervalSince1970: 1800), end: Date(timeIntervalSince1970: 1920))
        ]
        // 3600 − 300 − 120 = 3180 s
        let active = RunningMath.active_duration(start: start, end: end, pauses: pauses)
        #expect(abs(active - 3180) < 0.001)
    }

    @Test("Durée active : pause incohérente (fin avant début) bornée à zéro")
    func active_duration_bad_pause() {
        let start = Date(timeIntervalSince1970: 0)
        let end = Date(timeIntervalSince1970: 1000)
        let pauses = [PauseInterval(start: Date(timeIntervalSince1970: 500), end: Date(timeIntervalSince1970: 400))]
        let active = RunningMath.active_duration(start: start, end: end, pauses: pauses)
        #expect(abs(active - 1000) < 0.001)
    }

    @Test("Moyenne et médiane")
    func mean_median() {
        let values = [10.0, 20.0, 30.0]
        #expect(RunningMath.mean(values) == 20.0)
        #expect(RunningMath.median(values) == 20.0)
        #expect(RunningMath.median([5.0, 1.0]) == 3.0)
        #expect(RunningMath.mean([]) == nil)
        #expect(RunningMath.median([]) == nil)
    }
}

@Suite("WindMath")
struct WindMathTests {

    @Test("Direction de déplacement = provenance + 180°")
    func travel_direction_basic() {
        #expect(WindMath.travel_direction(from_degrees: 45) == 225)
        #expect(WindMath.travel_direction(from_degrees: 270) == 90)
        #expect(WindMath.travel_direction(from_degrees: 0) == 180)
    }

    @Test("Direction de déplacement : retour dans [0, 360)")
    func travel_direction_wraps() {
        #expect(WindMath.travel_direction(from_degrees: 350) == 170)
        #expect(WindMath.travel_direction(from_degrees: 181) == 1)
    }

    @Test("Angles négatifs normalisés")
    func normalized_degrees_negative() {
        #expect(WindMath.normalized_degrees(-90) == 270)
        #expect(WindMath.normalized_degrees(360) == 0)
        #expect(WindMath.normalized_degrees(725) == 5)
    }

    @Test("Conversion m/s → km/h")
    func kmh_conversion() {
        #expect(abs(WindMath.kmh(from_ms: 10) - 36) < 0.0001)
        #expect(abs(WindMath.kmh(from_ms: 0) - 0) < 0.0001)
    }
}
