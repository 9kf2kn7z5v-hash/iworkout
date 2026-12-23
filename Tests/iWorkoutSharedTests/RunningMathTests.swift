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

    @Test("Moitiés de distance avec pause avant le milieu")
    func distance_halves_with_pause() {
        let start = Date(timeIntervalSince1970: 0)
        let sessionEnd = start.addingTimeInterval(620)
        var session = RunningSession(id: UUID(), startDate: start, endDate: sessionEnd, sourceDevice: "test")
        session.distanceMeters = 2000
        session.pauses = [PauseInterval(start: start.addingTimeInterval(100), end: start.addingTimeInterval(120))]
        let samples = [
            MetricSample(timestamp: start, value: 0),
            MetricSample(timestamp: start.addingTimeInterval(320), value: 1000),
            MetricSample(timestamp: sessionEnd, value: 2000)
        ]
        let halves = RunningMath.distance_halves(session: session, samples: samples)
        #expect(halves?.firstSeconds == 300)
        #expect(halves?.secondSeconds == 300)
        #expect(halves?.halfDistanceM == 1000)
    }

    @Test("Puissance : distribution pondérée et efforts continus")
    func power_profile_intervals() {
        let start = Date(timeIntervalSince1970: 0)
        let samples = (0...4).map { i in
            MetricSample(timestamp: start.addingTimeInterval(Double(i) * 10), value: i < 2 ? 200 : 300)
        }
        let end = start.addingTimeInterval(40)
        let bins = PowerProfile.distribution(samples, start: start, end: end, pauses: [])
        #expect(bins.map(\.watts) == [200, 300])
        #expect(bins.map(\.seconds) == [20, 20])
        let efforts = PowerProfile.best_efforts(samples, start: start, end: end, pauses: [], durations: [10, 30, 50])
        #expect(efforts.map(\.seconds) == [10, 30])
        #expect(efforts.first?.watts == 300)
        #expect(abs((efforts.last?.watts ?? 0) - 8000.0 / 30) < 0.001)
        let pause = PauseInterval(start: start.addingTimeInterval(15), end: start.addingTimeInterval(25))
        let interrupted = PowerProfile.best_efforts(samples, start: start, end: end, pauses: [pause], durations: [20])
        #expect(interrupted.isEmpty)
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

@Suite("IW fiabilité — temps et données invalides")
struct RunningMathReliabilityTests {
    @Test func pauses_union_clipped_and_invalid() {
        let t = Date(timeIntervalSince1970: 1000)
        let pauses = [
            PauseInterval(start: t.addingTimeInterval(-10), end: t.addingTimeInterval(10)),
            PauseInterval(start: t.addingTimeInterval(5), end: t.addingTimeInterval(20)),
            PauseInterval(start: t.addingTimeInterval(80), end: t.addingTimeInterval(120)),
            PauseInterval(start: t.addingTimeInterval(150), end: t.addingTimeInterval(160)),
            PauseInterval(start: t.addingTimeInterval(60), end: t.addingTimeInterval(50))
        ]
        let end = t.addingTimeInterval(100)
        #expect(RunningMath.paused_duration(start: t, end: end, pauses: pauses) == 40)
        #expect(RunningMath.active_duration(start: t, end: end, pauses: pauses) == 60)
        let blocks = SplitCalculator.active_intervals(start: t, end: end, pauses: pauses)
        #expect(blocks.count == 1)
        #expect(blocks.first?.0 == t.addingTimeInterval(20))
        #expect(blocks.first?.1 == t.addingTimeInterval(80))
    }

    @Test func invalid_math_inputs_never_yield_nan_or_infinity() {
        #expect(RunningMath.pace_sec_per_km(active_seconds: .infinity, distance_meters: 1000) == nil)
        #expect(RunningMath.pace_sec_per_km(active_seconds: 0, distance_meters: 1000) == nil)
        #expect(RunningMath.speed_kmh(distance_meters: .nan, seconds: 100) == nil)
        #expect(Formatters.duration_string(seconds: .infinity) == "--")
        #expect(Formatters.pace_string(sec_per_km: .infinity) == "--")
        #expect(Formatters.distance_string(meters: .nan) == "--")
        #expect(WindMath.cardinal_name(.nan) == "--")
    }

    @Test func weighted_coverage_excludes_gaps_and_pauses() {
        let t = Date(timeIntervalSince1970: 1000)
        let samples = [
            MetricSample(timestamp: t, value: 100),
            MetricSample(timestamp: t.addingTimeInterval(10), value: 200),
            MetricSample(timestamp: t.addingTimeInterval(30), value: 300),
            MetricSample(timestamp: t.addingTimeInterval(90), value: 400)
        ]
        let pause = PauseInterval(start: t.addingTimeInterval(10), end: t.addingTimeInterval(20))
        let stats = RunningMath.covered_statistics(samples: samples, start: t, end: t.addingTimeInterval(100), pauses: [pause])
        #expect(stats.coveredSeconds == 20)
        #expect(stats.mean == 150)
    }
}
