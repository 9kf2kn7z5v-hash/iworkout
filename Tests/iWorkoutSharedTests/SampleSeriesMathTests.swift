import Foundation
import Testing
import iWorkoutShared

/// Tests des séries condensées/agrégées HealthKit (IW-UI-01-C02) :
/// aplatissement, cumul, réconciliation avec le total déclaré, cadence dérivée,
/// décimation, nuit précédente, segments rognés, réveils, distance effective
/// et priorité du dénivelé HealthKit sur l'estimation GPS.
@Suite("SampleSeriesMath et corrections IW-UI-01-C02")
struct SampleSeriesMathTests {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - flatten_intervals

    @Test("Ponctuels : conservés à leur date, triés chronologiquement")
    func flatten_point_samples() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(60), value: 2),
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0, value: 1)
        ]
        let result = SampleSeriesMath.flatten_intervals(samples)
        #expect(result.count == 2)
        #expect(result[0].timestamp == t0)
        #expect(result[1].value == 2)
    }

    @Test("Chevauchement : l'échantillon démarrant avant la fin du précédent est écarté")
    func flatten_overlap_skipped() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0.addingTimeInterval(120), value: 10),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(180), value: 20),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(120), end: t0.addingTimeInterval(240), value: 30)
        ]
        let result = SampleSeriesMath.flatten_intervals(samples)
        #expect(result.count == 2, "le segment chevauchant ne doit pas être double compté")
        #expect(result.map(\.value) == [10, 30])
    }

    // MARK: - cumulative_count_series

    @Test("Compteur d'intervalle : somme progressive placée en fin d'intervalle")
    func cumulative_count_placed_at_interval_end() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0.addingTimeInterval(60), value: 30),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(120), value: 45)
        ]
        let result = SampleSeriesMath.cumulative_count_series(samples)
        #expect(result.count == 2)
        #expect(result[0].timestamp == t0.addingTimeInterval(60))
        #expect(result[0].value == 30)
        #expect(result[1].timestamp == t0.addingTimeInterval(120))
        #expect(result[1].value == 75)
    }

    // MARK: - cumulative_series_reconciled

    @Test("Série déjà cumulée (dernière valeur ≈ total déclaré) : conservée telle quelle")
    func reconciled_already_cumulative_kept() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0.addingTimeInterval(60), value: 500),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(120), value: 1000)
        ]
        let result = SampleSeriesMath.cumulative_series_reconciled(samples, declaredTotal: 1010)
        #expect(result.last?.value == 1000, "la série cumulée brute doit rester inchangée")
    }

    @Test("Série d'incréments (dernière valeur éloignée du total) : sommée progressivement")
    func reconciled_increments_summed() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0.addingTimeInterval(60), value: 100),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(120), value: 200),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(120), end: t0.addingTimeInterval(180), value: 300)
        ]
        let result = SampleSeriesMath.cumulative_series_reconciled(samples, declaredTotal: 600)
        #expect(result.last?.value == 600, "la somme des incréments doit retrouver le total déclaré")
    }

    @Test("Sans total déclaré : somme progressive par défaut")
    func reconciled_without_declared_total() {
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t0, end: t0.addingTimeInterval(60), value: 10),
            SampleSeriesMath.RawIntervalSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(120), value: 15)
        ]
        let result = SampleSeriesMath.cumulative_series_reconciled(samples, declaredTotal: nil)
        #expect(result.last?.value == 25)
    }

    // MARK: - cadence_series_from_cumulative_steps

    @Test("Cadence dérivée : Δpas / Δt × 60, pauses sans progression écartées")
    func cadence_derived_from_steps() {
        let steps = [
            MetricSample(timestamp: t0, value: 0),
            MetricSample(timestamp: t0.addingTimeInterval(60), value: 180),   // 180 spm
            MetricSample(timestamp: t0.addingTimeInterval(180), value: 180),  // pause : écartée
            MetricSample(timestamp: t0.addingTimeInterval(240), value: 240)   // 60 pas / 60 s = 60 spm
        ]
        let result = SampleSeriesMath.cadence_series_from_cumulative_steps(steps)
        #expect(result.count == 2, "la pause ne doit pas produire de cadence")
        #expect(abs(result[0].value - 180) < 0.01)
        #expect(abs(result[1].value - 60) < 0.01)
    }

    // MARK: - cadence_series_windowed (IW-UI-01-C04 §8)

    @Test("Cadence fenêtrée : série cumulée condensée — aucun pic artificiel")
    func windowed_cadence_sparse_cumulative_no_spike() {
        // 900 pas en 10 min condensés en 3 échantillons cumulés espacés :
        // l'interpolation linéaire répartit les pas uniformément → 90 spm partout.
        let steps = [
            MetricSample(timestamp: t0.addingTimeInterval(150), value: 225),
            MetricSample(timestamp: t0.addingTimeInterval(300), value: 450),
            MetricSample(timestamp: t0.addingTimeInterval(600), value: 900)
        ]
        let result = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t0)
        #expect(result.count == 10, "un échantillon par fenêtre complète de 60 s")
        for sample in result {
            #expect(abs(sample.value - 90) < 0.01, "chaque fenêtre compte 90 pas → 90 spm")
        }
    }

    @Test("Cadence fenêtrée : pause sans pas → aucun échantillon, la courbe s'interrompt")
    func windowed_cadence_pause_breaks_curve() {
        // 300 pas sur 5 min, pause de 2 min, puis 120 pas.
        let steps = [
            MetricSample(timestamp: t0.addingTimeInterval(300), value: 300),
            MetricSample(timestamp: t0.addingTimeInterval(420), value: 300),
            MetricSample(timestamp: t0.addingTimeInterval(600), value: 420)
        ]
        let result = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t0)
        let timestamps = result.map { $0.timestamp.timeIntervalSince(t0) }
        #expect(result.count == 8, "fenêtres vides de la pause sans échantillon")
        #expect(timestamps.contains(300), "dernière fenêtre avant la pause conservée")
        #expect(!timestamps.contains(360), "fenêtre de pause [300, 360] : pas d'échantillon")
        #expect(!timestamps.contains(420), "fenêtre de pause [360, 420] : pas d'échantillon")
        #expect(timestamps.contains(600), "fenêtre après la pause conservée")
    }

    @Test("Cadence fenêtrée : recule du compteur normalisé (jamais de valeur négative)")
    func windowed_cadence_counter_rewind_normalized() {
        let steps = [
            MetricSample(timestamp: t0.addingTimeInterval(60), value: 100),
            MetricSample(timestamp: t0.addingTimeInterval(120), value: 80),   // recule
            MetricSample(timestamp: t0.addingTimeInterval(180), value: 160)
        ]
        let result = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t0)
        #expect(result.count == 2, "[0,60] → 100 spm ; [60,120] plat → rien ; [120,180] → 60 spm")
        for sample in result {
            #expect(sample.value > 0, "la cadence reste positive après normalisation")
        }
        #expect(abs(result[0].value - 100) < 0.01)
        #expect(abs(result[1].value - 60) < 0.01)
    }

    @Test("Cadence fenêtrée : fenêtre finale incomplète sans échantillon")
    func windowed_cadence_partial_last_window_skipped() {
        let steps = [
            MetricSample(timestamp: t0.addingTimeInterval(90), value: 135)
        ]
        let result = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t0)
        #expect(result.count == 1, "seule la fenêtre complète [0, 60] produit un échantillon")
        #expect(abs(result[0].value - 90) < 0.01, "135 pas / 90 s = 90 pas par minute")
    }

    @Test("Cadence fenêtrée : compteur non nul à T0 rebasé — aucun pic dans la 1re fenêtre")
    func windowed_cadence_nonzero_counter_at_start_rebased() {
        // Compteur absolu hérité (ex. pas du jour) : 8000 au départ, puis
        // ~180 pas par minute pendant la séance. Sans rebase, la première
        // fenêtre calculerait 8000+ spm.
        let baseline = 8000.0
        var steps: [MetricSample] = []
        for index in 0...10 {
            steps.append(MetricSample(timestamp: t0.addingTimeInterval(Double(index) * 60), value: baseline + Double(index) * 180))
        }
        let result = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t0)
        #expect(result.count == 10, "une fenêtre complète par minute de séance")
        for sample in result {
            #expect(abs(sample.value - 180) < 0.01, "seul le débit de la séance est compté (180 spm)")
        }
    }

    // MARK: - downsample

    @Test("Décimation : pas constant, dernier point toujours conservé")
    func downsample_keeps_last_point() {
        var samples: [MetricSample] = []
        for index in 0..<100 {
            samples.append(MetricSample(timestamp: t0.addingTimeInterval(Double(index)), value: Double(index)))
        }
        let result = SampleSeriesMath.downsample(samples, targetCount: 10)
        #expect(result.count <= 11)
        #expect(result.last?.value == 99, "le dernier point brut doit être conservé")
    }

    @Test("Décimation : série courte inchangée")
    func downsample_short_series_unchanged() {
        let samples = [
            MetricSample(timestamp: t0, value: 1),
            MetricSample(timestamp: t0.addingTimeInterval(1), value: 2)
        ]
        let result = SampleSeriesMath.downsample(samples, targetCount: 10)
        #expect(result.count == 2)
    }

    // MARK: - Nuit précédente (SleepRecoveryMath)

    @Test("Nuit précédente : épisode le plus long finissant avant la séance")
    func previous_night_longest_before_session() {
        let sessionStart = t0
        let shortBefore = SleepRecoveryMath.Episode(
            start: sessionStart.addingTimeInterval(-8 * 3600),
            end: sessionStart.addingTimeInterval(-4 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let longBefore = SleepRecoveryMath.Episode(
            start: sessionStart.addingTimeInterval(-10 * 3600),
            end: sessionStart.addingTimeInterval(-1.5 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let result = SleepRecoveryMath.select_previous_night(session_start: sessionStart, episodes: [shortBefore, longBefore])
        #expect(result?.start == longBefore.start)
    }

    @Test("Nuit précédente : épisode hors fenêtre ou trop court ignoré")
    func previous_night_outside_window_ignored() {
        let sessionStart = t0
        let tooOld = SleepRecoveryMath.Episode(
            start: sessionStart.addingTimeInterval(-80 * 3600),
            end: sessionStart.addingTimeInterval(-70 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let tooShort = SleepRecoveryMath.Episode(
            start: sessionStart.addingTimeInterval(-5 * 3600),
            end: sessionStart.addingTimeInterval(-4 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let result = SleepRecoveryMath.select_previous_night(session_start: sessionStart, episodes: [tooOld, tooShort])
        #expect(result == nil)
    }

    // MARK: - Segments rognés et réveils

    @Test("Segments rognés aux bornes de l'épisode (aucun stade inventé)")
    func segments_clipped_to_episode() {
        let episode = SleepRecoveryMath.Episode(
            start: t0.addingTimeInterval(10),
            end: t0.addingTimeInterval(100),
            stageSeconds: [:],
            sourceName: "test"
        )
        let segments = [
            SleepRecoveryMath.SleepSegment(start: t0, end: t0.addingTimeInterval(50), stageName: "profond", sourceName: "test"),
            SleepRecoveryMath.SleepSegment(start: t0.addingTimeInterval(80), end: t0.addingTimeInterval(200), stageName: "paradoxal", sourceName: "test"),
            SleepRecoveryMath.SleepSegment(start: t0.addingTimeInterval(300), end: t0.addingTimeInterval(400), stageName: "essentiel", sourceName: "test")
        ]
        let clipped = SleepRecoveryMath.segments_in_episode(segments, episode: episode)
        #expect(clipped.count == 2, "le segment hors épisode doit disparaître")
        #expect(clipped[0].start == t0.addingTimeInterval(10), "troncature au début de l'épisode")
        #expect(clipped[1].end == t0.addingTimeInterval(100), "troncature à la fin de l'épisode")
    }

    @Test("Réveils : nombre d'intervalles « éveillé » et durée cumulée")
    func wake_statistics_counts_awake_segments() {
        let segments = [
            SleepRecoveryMath.SleepSegment(start: t0, end: t0.addingTimeInterval(600), stageName: "profond", sourceName: "test"),
            SleepRecoveryMath.SleepSegment(start: t0.addingTimeInterval(700), end: t0.addingTimeInterval(760), stageName: "éveillé", sourceName: "test"),
            SleepRecoveryMath.SleepSegment(start: t0.addingTimeInterval(900), end: t0.addingTimeInterval(930), stageName: "éveillé", sourceName: "test")
        ]
        let stats = SleepRecoveryMath.wake_statistics(segments: segments)
        #expect(stats.count == 2)
        #expect(abs(stats.totalSeconds - 90) < 0.01)
    }

    // MARK: - Distance effective (fix splits)

    @Test("Distance effective : max(déclarée, fin de série) — les derniers km franchissent leurs seuils")
    func effective_total_takes_max_of_declared_and_series() {
        var session = RunningSession(id: UUID(), startDate: t0, endDate: t0.addingTimeInterval(3600), sourceDevice: "watch")
        session.distanceMeters = 12_500
        // Série légèrement plus longue que la statistique système.
        session.distanceSamples = [
            MetricSample(timestamp: t0, value: 0),
            MetricSample(timestamp: t0.addingTimeInterval(1800), value: 6_000),
            MetricSample(timestamp: t0.addingTimeInterval(3600), value: 12_900)
        ]
        let total = DistanceSeriesResolver.effective_total_meters(session)
        #expect(total == 12_900)
    }

    @Test("Distance effective : sans série, la distance déclarée suffit")
    func effective_total_without_series() {
        var session = RunningSession(id: UUID(), startDate: t0, endDate: t0.addingTimeInterval(3600), sourceDevice: "watch")
        session.distanceMeters = 5_000
        let total = DistanceSeriesResolver.effective_total_meters(session)
        #expect(total == 5_000)
    }

    // MARK: - Altimétrie v2 : priorité HealthKit

    /// Tracé monté de 10 m sur 100 m (dénivelé GPS non nul).
    private func uphill_track() -> [GPSSample] {
        [
            GPSSample(timestamp: t0, latitude: 48.0, longitude: 2.0, altitude: 100, horizontalAccuracy: 5, speedMs: 3),
            GPSSample(timestamp: t0.addingTimeInterval(60), latitude: 48.0009, longitude: 2.0, altitude: 110, horizontalAccuracy: 5, speedMs: 3)
        ]
    }

    @Test("Dénivelé HealthKit présent : il remplace l'estimation GPS")
    func elevation_hk_priority() {
        let report = ElevationAnalyzer.compute(points: uphill_track(), hkAscendedMeters: 42, hkDescendedMeters: 17)
        #expect(report.positiveElevationM == 42, "le D+ HealthKit doit primer sur le calcul GPS")
        #expect(report.negativeElevationM == 17)
        #expect(report.elevationSource == .healthKit)
        #expect(ElevationAnalyzer.formulaVersion == 4)
    }

    @Test("Sans dénivelé HealthKit : estimation GPS documentée")
    func elevation_gps_fallback() {
        let report = ElevationAnalyzer.compute(points: uphill_track())
        // Provenance CoreLocation : le dénivelé est estimé depuis l'altitude GPS.
        #expect(report.elevationSource == .coreLocation)
        #expect(report.positiveElevationM > 0, "la montée de 10 m doit être détectée par le tracé")
    }

    @Test("Profil et altitudes min/max toujours issus du GPS, même avec D+/D− HealthKit")
    func elevation_profile_stays_gps() {
        let report = ElevationAnalyzer.compute(points: uphill_track(), hkAscendedMeters: 42, hkDescendedMeters: 17)
        #expect(report.minElevationM == 100)
        #expect(report.maxElevationM == 110)
        #expect(!report.profile.isEmpty)
    }
}

@Suite("IW fiabilité — séries de compteurs")
struct CounterReliabilityTests {
    @Test func uneven_increment_near_total_is_not_absolute_counter() {
        let t = Date(timeIntervalSince1970: 1000)
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t, end: t.addingTimeInterval(10), value: 10),
            SampleSeriesMath.RawIntervalSample(start: t.addingTimeInterval(10), end: t.addingTimeInterval(20), value: 90)
        ]
        let result = SampleSeriesMath.cumulative_series_reconciled(samples, declaredTotal: 100)
        #expect(result.last?.value == 100)
        #expect(result.last?.timestamp == t.addingTimeInterval(20))
    }

    @Test func absolute_counter_keeps_interval_end() {
        let t = Date(timeIntervalSince1970: 1000)
        let samples = [
            SampleSeriesMath.RawIntervalSample(start: t, end: t.addingTimeInterval(10), value: 100),
            SampleSeriesMath.RawIntervalSample(start: t.addingTimeInterval(10), end: t.addingTimeInterval(20), value: 200)
        ]
        let result = SampleSeriesMath.cumulative_series_reconciled(samples, declaredTotal: 200)
        #expect(result.last?.value == 200)
        #expect(result.last?.timestamp == t.addingTimeInterval(20))
    }

    @Test func downsampling_respects_exact_bound_and_preserves_end() {
        let t = Date(timeIntervalSince1970: 1000)
        let samples = (0..<100).map { MetricSample(timestamp: t.addingTimeInterval(Double($0)), value: Double($0)) }
        let result = SampleSeriesMath.downsample(samples, targetCount: 10)
        #expect(result.count == 10)
        #expect(result.first?.value == 0)
        #expect(result.last?.value == 99)
        #expect(SampleSeriesMath.downsample(samples, targetCount: 0).isEmpty)
        #expect(SampleSeriesMath.downsample(samples, targetCount: 1).first?.value == 99)
    }
}
