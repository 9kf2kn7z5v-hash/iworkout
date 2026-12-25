import Foundation
import Testing
import iWorkoutShared

@Suite("HRDriftCalculator")
struct HRDriftCalculatorTests {

    /// Séance de 30 min à vitesse constante 12 km/h (3,333 m/s), FC 150 puis 165 bpm.
    private func make_input(hrFirst: Double, hrSecond: Double, durationSeconds: TimeInterval = 1800) -> HRDriftCalculator.Input {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let speedMs = 12.0 / 3.6
        var hr: [MetricSample] = []
        var t: TimeInterval = 0
        while t < durationSeconds {
            let bpm: Double
            if t < durationSeconds / 2 {
                bpm = hrFirst
            } else {
                bpm = hrSecond
            }
            hr.append(MetricSample(timestamp: start.addingTimeInterval(t), value: bpm))
            t += 1
        }
        let distance = SplitTestFactory.distance_series(start: start, durationSeconds: durationSeconds, speedMs: speedMs)
        return HRDriftCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(durationSeconds),
            pauses: [],
            heartRateSamples: hr,
            distanceSamples: distance,
            powerSamples: [],
            activeDuration: durationSeconds
        )
    }

    @Test("Dérive de FC : 150 → 165 bpm = +10 %")
    func hr_drift_percent() {
        let report = HRDriftCalculator.compute(make_input(hrFirst: 150, hrSecond: 165))
        #expect(report != nil, "rapport attendu pour une séance de 30 min")
        if let report {
            #expect(abs(report.heartRateDriftPercent - 10.0) < 0.01, "dérive obtenue : \(report.heartRateDriftPercent)")
            #expect(abs(report.firstHalfHeartRateBpm - 150) < 0.5)
            #expect(abs(report.secondHalfHeartRateBpm - 165) < 0.5)
            #expect(report.usedPower == false)
        }
    }

    @Test("Découplage aérobie : 12 km/h à 150 puis 165 bpm ≈ 9,09 %")
    func decoupling_speed_hr() {
        let report = HRDriftCalculator.compute(make_input(hrFirst: 150, hrSecond: 165))
        #expect(report != nil)
        if let report {
            #expect(report.decouplingPercent != nil, "découplage attendu (vitesse/FC)")
            if let decoupling = report.decouplingPercent {
                #expect(abs(decoupling - 9.09) < 0.05, "découplage obtenu : \(decoupling)")
            }
            // Vitesse constante des deux moitiés : ~12 km/h chacune.
            #expect(abs((report.firstHalfSpeedKmh ?? 0) - 12) < 0.1)
            #expect(abs((report.secondHalfSpeedKmh ?? 0) - 12) < 0.1)
        }
    }

    @Test("Séance trop courte (< 20 min) → nil")
    func too_short_returns_nil() {
        let report = HRDriftCalculator.compute(make_input(hrFirst: 150, hrSecond: 165, durationSeconds: 600))
        #expect(report == nil)
    }

    @Test("FC stable → dérive nulle, découplage nul")
    func stable_hr_zero_drift() {
        let report = HRDriftCalculator.compute(make_input(hrFirst: 150, hrSecond: 150))
        #expect(report != nil)
        if let report {
            #expect(abs(report.heartRateDriftPercent) < 0.001)
            if let decoupling = report.decouplingPercent {
                #expect(abs(decoupling) < 0.001)
            }
        }
    }

    @Test("Puissance disponible → découplage puissance/FC privilégié")
    func power_based_decoupling() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let duration: TimeInterval = 1800
        var hr: [MetricSample] = []
        var power: [MetricSample] = []
        var t: TimeInterval = 0
        while t < duration {
            let inSecondHalf = t >= duration / 2
            hr.append(MetricSample(timestamp: start.addingTimeInterval(t), value: inSecondHalf ? 165 : 150))
            // Puissance constante 300 W avec FC qui dérive : l'efficacité W/bpm se dégrade.
            power.append(MetricSample(timestamp: start.addingTimeInterval(t), value: 300))
            t += 1
        }
        let distance = SplitTestFactory.distance_series(start: start, durationSeconds: duration, speedMs: 12.0 / 3.6)
        let input = HRDriftCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(duration),
            pauses: [],
            heartRateSamples: hr,
            distanceSamples: distance,
            powerSamples: power,
            activeDuration: duration
        )
        let report = HRDriftCalculator.compute(input)
        #expect(report != nil)
        if let report {
            #expect(report.usedPower == true)
            // Puissance constante (300 W) avec FC 150 → 165 : efficacité W/bpm
            // eff1 = 2,0 ; eff2 = 1,8182 → découplage = (2 − 1,8182)/2 = 9,09 %.
            if let decoupling = report.decouplingPercent {
                #expect(abs(decoupling - 9.09) < 0.05, "découplage puissance/FC obtenu : \(decoupling)")
            }
            #expect(report.trace.reliability == .high)
        }
    }
}

@Suite("TrimpCalculator")
struct TrimpCalculatorTests {

    /// Série de FC à 1 Hz, valeur constante, sur `durationSeconds`.
    private func constant_hr(bpm: Double, durationSeconds: Int) -> [MetricSample] {
        var samples: [MetricSample] = []
        let start = Date(timeIntervalSince1970: 1_000_000)
        var t = 0
        while t < durationSeconds {
            samples.append(MetricSample(timestamp: start.addingTimeInterval(Double(t)), value: bpm))
            t += 1
        }
        return samples
    }

    private func make_input(bpm: Double, durationSeconds: Int = 600) -> TrimpCalculator.Input {
        TrimpCalculator.Input(
            heartRateSamples: constant_hr(bpm: bpm, durationSeconds: durationSeconds),
            zones: HeartRateZones.defaults,
            restingHeartRateBpm: 60,
            maxHeartRateBpm: 200,
            gender: .male,
            activeDuration: TimeInterval(durationSeconds),
            distanceMeters: TimeInterval(durationSeconds) * 3.333
        )
    }

    @Test("Formule de Banister (homme) : valeur exacte sur un intervalle")
    func banister_formula_exact() {
        // HRR = 0.5 → 1 min × 0.5 × 0.64 × exp(1.92 × 0.5)
        let contribution = TrimpCalculator.banister_contribution(minutes: 1, hrr: 0.5, gender: .male)
        let expected = 1.0 * 0.5 * 0.64 * exp(1.92 * 0.5)
        #expect(abs(contribution - expected) < 0.0001, "contribution obtenue : \(contribution)")
    }

    @Test("Formule de Banister (femme) : constantes 0.86 / 1.67")
    func banister_formula_female() {
        let male = TrimpCalculator.banister_contribution(minutes: 1, hrr: 0.5, gender: .male)
        let female = TrimpCalculator.banister_contribution(minutes: 1, hrr: 0.5, gender: .female)
        let expectedFemale = 1.0 * 0.5 * 0.86 * exp(1.67 * 0.5)
        #expect(abs(female - expectedFemale) < 0.0001)
        // Coefficients publiés pour les femmes (Banister 1991), repris par PMC13630662.
        #expect(abs(male - 0.5 * 0.64 * exp(1.92 * 0.5)) < 0.0001)
    }

    @Test("HRR ≤ 0 ou durée nulle → contribution nulle")
    func banister_invalid_inputs() {
        #expect(TrimpCalculator.banister_contribution(minutes: 1, hrr: 0, gender: .male) == 0)
        #expect(TrimpCalculator.banister_contribution(minutes: 1, hrr: -0.2, gender: .male) == 0)
        #expect(TrimpCalculator.banister_contribution(minutes: 0, hrr: 0.5, gender: .male) == 0)
    }

    @Test("TRIMP total : FC constante 160 bpm pendant 10 min")
    func trimp_total_constant_hr() {
        let report = TrimpCalculator.compute(make_input(bpm: 160, durationSeconds: 600))
        #expect(report != nil, "rapport TRIMP attendu")
        if let report {
            // HRR = 100/140 = 0.7143 ; contribution par minute : 0.7143 × 0.64 × exp(1.92 × 0.7143).
            // 600 échantillons à 1 Hz → 599 intervalles de 1 s = 599/60 minutes.
            let perMinute = (100.0 / 140.0) * 0.64 * exp(1.92 * (100.0 / 140.0))
            let expectedTotal = perMinute * (599.0 / 60.0)
            #expect(abs(report.totalTrimp - expectedTotal) < 5, "total obtenu : \(report.totalTrimp), attendu \(expectedTotal)")
            #expect(report.validIntervalCount == 599)
            #expect(report.rejectedSampleCount == 0)
        }
    }

    @Test("TRIMP augmente avec l'intensité et la durée")
    func trimp_monotonic() {
        let low = TrimpCalculator.compute(make_input(bpm: 120, durationSeconds: 600))
        let high = TrimpCalculator.compute(make_input(bpm: 170, durationSeconds: 600))
        let long = TrimpCalculator.compute(make_input(bpm: 120, durationSeconds: 1200))
        #expect(low != nil && high != nil && long != nil)
        if let low, let high, let long {
            #expect(high.totalTrimp > low.totalTrimp, "plus intense → plus de charge")
            #expect(long.totalTrimp > low.totalTrimp, "plus long → plus de charge")
        }
    }

    @Test("TRIMP par zone : répartition cohérente avec les bornes")
    func trimp_by_zone() {
        // FC 150 bpm → zone 3 (≤ 158) dans les zones par défaut.
        let report = TrimpCalculator.compute(make_input(bpm: 150, durationSeconds: 600))
        #expect(report != nil)
        if let report {
            #expect(report.trimpByZone[3] != nil, "charge attendue en zone 3")
            if let zone3 = report.trimpByZone[3] {
                #expect(abs(zone3 - report.totalTrimp) < 0.001, "toute la charge doit être en zone 3")
            }
        }
    }

    @Test("FC sous le repos → tous les intervalles rejetés → nil")
    func trimp_below_rest_rejected() {
        let report = TrimpCalculator.compute(make_input(bpm: 55, durationSeconds: 600))
        #expect(report == nil)
    }

    @Test("Plage FC_max − FC_repos trop étroite → nil")
    func trimp_narrow_range_rejected() {
        var input = make_input(bpm: 160)
        // maxHeartRateBpm 70, repos 60 → plage 10 < 20.
        input = TrimpCalculator.Input(
            heartRateSamples: input.heartRateSamples,
            zones: input.zones,
            restingHeartRateBpm: 60,
            maxHeartRateBpm: 70,
            gender: .male,
            activeDuration: input.activeDuration,
            distanceMeters: input.distanceMeters
        )
        #expect(TrimpCalculator.compute(input) == nil)
    }

    @Test("Échantillons hors bornes physiologiques rejetés")
    func trimp_invalid_samples_rejected() {
        let valid = constant_hr(bpm: 150, durationSeconds: 600)
        var samples = valid
        // Injection de valeurs aberrantes (bruit capteur).
        samples.append(MetricSample(timestamp: valid.last!.timestamp.addingTimeInterval(1), value: 300))
        samples.append(MetricSample(timestamp: valid.last!.timestamp.addingTimeInterval(2), value: 150))
        let input = TrimpCalculator.Input(
            heartRateSamples: samples,
            zones: HeartRateZones.defaults,
            restingHeartRateBpm: 60,
            maxHeartRateBpm: 200,
            gender: .male,
            activeDuration: 602,
            distanceMeters: 2000
        )
        let report = TrimpCalculator.compute(input)
        #expect(report != nil)
        if let report {
            #expect(report.rejectedSampleCount >= 1, "au moins un échantillon rejeté")
        }
    }

    @Test("Moins d'intervalles valides que le minimum → nil")
    func trimp_too_few_intervals() {
        let input = TrimpCalculator.Input(
            heartRateSamples: constant_hr(bpm: 150, durationSeconds: 10),
            zones: HeartRateZones.defaults,
            restingHeartRateBpm: 60,
            maxHeartRateBpm: 200,
            gender: .male,
            activeDuration: 10,
            distanceMeters: 33
        )
        #expect(TrimpCalculator.compute(input) == nil)
    }
}

@Suite("IW fiabilité — charge cardio")
struct CardioCoverageTests {
    @Test func trimp_counts_only_observed_active_seconds() {
        let start = Date(timeIntervalSince1970: 1000)
        let samples = (0...120).map { MetricSample(timestamp: start.addingTimeInterval(Double($0)), value: 160) }
        let input = TrimpCalculator.Input(heartRateSamples: samples, zones: .defaults, restingHeartRateBpm: 60,
            maxHeartRateBpm: 200, gender: .male, activeDuration: 90, distanceMeters: 300,
            pauses: [PauseInterval(start: start.addingTimeInterval(30), end: start.addingTimeInterval(60))],
            startDate: start, endDate: start.addingTimeInterval(120))
        let report = TrimpCalculator.compute(input)
        #expect(report?.trace.coveredSeconds == 90)
        let expected = TrimpCalculator.banister_contribution(minutes: 1.5, hrr: 100.0 / 140.0, gender: .male)
        #expect(abs((report?.totalTrimp ?? 0) - expected) < 0.0001)
    }
}
