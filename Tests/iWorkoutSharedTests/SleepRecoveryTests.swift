import Foundation
import Testing
import iWorkoutShared

@Suite("SleepRecoveryMath")
struct SleepRecoveryTests {

    private let sessionEnd = Date(timeIntervalSince1970: 1_700_000_000) // fin de séance

    @Test("Nuit suivante : épisode le plus long démarrant après la séance")
    func select_night_after_session() {
        // Séance finit à T ; sieste courte avant (hors fenêtre), nuit principale 22h-6h30.
        let nap = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(-3 * 3600),
            end: sessionEnd.addingTimeInterval(-2.5 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let night = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(4 * 3600),
            end: sessionEnd.addingTimeInterval(12.5 * 3600),
            stageSeconds: ["profond": 3600, "paradoxal": 5400, "essentiel": 18000, "éveillé": 900],
            sourceName: "Apple Watch"
        )
        let result = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: [nap, night])
        #expect(result.selected != nil)
        if let selected = result.selected {
            #expect(selected.start == night.start, "la nuit principale doit être sélectionnée")
            #expect(abs(selected.duration - 8.5 * 3600) < 1)
        }
    }

    @Test("Deux nuits dans la fenêtre : la première après la séance, même plus courte ; l'autre reste consultable")
    func select_first_night() {
        let shortNight = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(3 * 3600),
            end: sessionEnd.addingTimeInterval(7 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let longNight = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(20 * 3600),
            end: sessionEnd.addingTimeInterval(28 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let result = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: [shortNight, longNight])
        #expect(result.selected?.start == shortNight.start)
        #expect(result.others == [longNight])
    }

    @Test("Séance du matin : une longue sieste ne remplace pas la nuit du même jour")
    func long_nap_does_not_replace_night() {
        func episode(_ from: Double, _ to: Double) -> SleepRecoveryMath.Episode {
            .init(start: sessionEnd.addingTimeInterval(from * 3600), end: sessionEnd.addingTimeInterval(to * 3600), stageSeconds: [:], sourceName: "test")
        }
        let nap = episode(5, 8.2), night = episode(15, 22), next = episode(34, 43)
        let result = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: [next, night, nap])
        #expect(result.selected == night)
        #expect(result.others == [nap, next])
    }

    @Test("Un trou de mesure de vingt minutes ne coupe pas la nuit et ne compte pas comme du sommeil")
    func short_gap_keeps_one_night() throws {
        func part(_ from: Double, _ to: Double) -> SleepRecoveryMath.SleepSegment {
            .init(start: sessionEnd.addingTimeInterval(from * 60), end: sessionEnd.addingTimeInterval(to * 60), stageName: "essentiel", sourceName: "Montre")
        }
        let episodes = SleepRecoveryMath.episodes_from_segments([part(0, 200), part(220, 460)])
        let night = try #require(episodes.first)
        #expect(episodes.count == 1)
        #expect(night.duration == 460 * 60 && night.totalSleepSeconds == 440 * 60)
        // Le trou pèse sur la continuité du sommeil.
        let whole = try #require(SleepNight([part(0, 460)], now: sessionEnd.addingTimeInterval(500 * 60)))
        let broken = try #require(SleepNight([part(0, 200), part(240, 460)], now: sessionEnd.addingTimeInterval(500 * 60)))
        func continuity(_ night: SleepNight) -> Double { night.criteria?.first { $0.kind == .efficiency }?.value ?? -1 }
        #expect(continuity(whole) == 1 && continuity(broken) < 1)
    }

    @Test("Sommeil avant la séance (hors fenêtre) : non sélectionné")
    func sleep_before_session_not_selected() {
        let before = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(-30 * 3600),
            end: sessionEnd.addingTimeInterval(-22 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        let result = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: [before])
        #expect(result.selected == nil)
    }

    @Test("Aucun épisode significatif → nil")
    func no_significant_episode() {
        let microNap = SleepRecoveryMath.Episode(
            start: sessionEnd.addingTimeInterval(5 * 3600),
            end: sessionEnd.addingTimeInterval(6 * 3600), // 1 h < 3 h minimum
            stageSeconds: [:],
            sourceName: "test"
        )
        let result = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: [microNap])
        #expect(result.selected == nil)
    }

    @Test("FC nocturne : moyenne/min/max sur l'épisode uniquement")
    func night_heart_rate() {
        let start = sessionEnd.addingTimeInterval(4 * 3600)
        let end = sessionEnd.addingTimeInterval(8 * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        // Échantillons : 2 hors épisode (ignorés), puis 50, 55, 60 dans l'épisode.
        var samples: [MetricSample] = [
            MetricSample(timestamp: start.addingTimeInterval(-3600), value: 70),
            MetricSample(timestamp: end.addingTimeInterval(3600), value: 72)
        ]
        for (index, bpm) in [50.0, 55.0, 60.0].enumerated() {
            samples.append(MetricSample(timestamp: start.addingTimeInterval(Double(index) * 600), value: bpm))
        }
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: samples,
            hrvSdnnSamples: [],
            respiratoryRateSamples: [],
            spo2Samples: []
        )
        #expect(abs((report.nightHeartRateAverageBpm ?? 0) - 55) < 0.001, "moyenne obtenue : \(report.nightHeartRateAverageBpm ?? -1)")
        #expect(abs((report.nightHeartRateMinimumBpm ?? 0) - 50) < 0.001)
        #expect(abs((report.nightHeartRateMaximumBpm ?? 0) - 60) < 0.001)
        #expect(report.heartRateSampleCount == 3)
    }

    @Test("Horodatages dupliqués : comptés une seule fois")
    func duplicate_timestamps_deduplicated() {
        let start = sessionEnd.addingTimeInterval(4 * 3600)
        let end = sessionEnd.addingTimeInterval(8 * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        let t = start.addingTimeInterval(600)
        let samples: [MetricSample] = [
            MetricSample(timestamp: t, value: 50),
            MetricSample(timestamp: t, value: 52), // même horodatage : remplacé, pas doublé
            MetricSample(timestamp: t.addingTimeInterval(600), value: 58)
        ]
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: samples,
            hrvSdnnSamples: [],
            respiratoryRateSamples: [],
            spo2Samples: []
        )
        #expect(report.heartRateSampleCount == 2, "compte obtenu : \(report.heartRateSampleCount)")
        // Le dernier échantillon du doublon (52) est conservé : moyenne (52+58)/2 = 55.
        #expect(abs((report.nightHeartRateAverageBpm ?? 0) - 55) < 0.001)
    }

    @Test("FC manquante → valeurs nil, fiabilité faible")
    func missing_heart_rate() {
        let start = sessionEnd.addingTimeInterval(4 * 3600)
        let end = sessionEnd.addingTimeInterval(8 * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: [],
            hrvSdnnSamples: [],
            respiratoryRateSamples: [],
            spo2Samples: []
        )
        #expect(report.nightHeartRateAverageBpm == nil)
        #expect(report.trace.reliability == .low)
    }

    @Test("HRV SDNN : moyenne des mesures, type conservé (jamais converti en RMSSD)")
    func hrv_sdnn_average() {
        let start = sessionEnd.addingTimeInterval(4 * 3600)
        let end = sessionEnd.addingTimeInterval(8 * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        let hrv: [MetricSample] = [
            MetricSample(timestamp: start.addingTimeInterval(600), value: 45),
            MetricSample(timestamp: start.addingTimeInterval(1800), value: 55)
        ]
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: [],
            hrvSdnnSamples: hrv,
            respiratoryRateSamples: [],
            spo2Samples: []
        )
        #expect(abs((report.hrvSdnnMsAverage ?? 0) - 50) < 0.001)
        #expect(report.hrvSampleCount == 2)
    }

    @Test("Moyenne pondérée par le temps : échantillonnage irrégulier")
    func time_weighted_average() {
        let start = sessionEnd.addingTimeInterval(4 * 3600)
        let end = sessionEnd.addingTimeInterval(8 * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        // 50 bpm pendant 300 s, puis 60 bpm : pondérée = (50×300 + 60×0…)/300 = 50.
        let samples: [MetricSample] = [
            MetricSample(timestamp: start.addingTimeInterval(0), value: 50),
            MetricSample(timestamp: start.addingTimeInterval(300), value: 60)
        ]
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: samples,
            hrvSdnnSamples: [],
            respiratoryRateSamples: [],
            spo2Samples: []
        )
        #expect(report.nightHeartRateTimeWeightedBpm != nil)
        if let weighted = report.nightHeartRateTimeWeightedBpm {
            #expect(abs(weighted - 50) < 0.001, "pondérée obtenue : \(weighted)")
        }
    }

    @Test("Écart relatif à la baseline : (courant − base) / base × 100")
    func relative_deviation() {
        #expect(abs((SleepRecoveryMath.relative_deviation_percent(current: 60, baseline: 50) ?? 0) - 20) < 0.001)
        #expect(abs((SleepRecoveryMath.relative_deviation_percent(current: 40, baseline: 50) ?? 0) - (-20)) < 0.001)
        #expect(SleepRecoveryMath.relative_deviation_percent(current: 60, baseline: nil) == nil)
        #expect(SleepRecoveryMath.relative_deviation_percent(current: 60, baseline: 0) == nil)
    }

    @Test("Segments bruts : regroupés en une nuit, stades sommés")
    func episodes_from_segments_merged() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let segments: [SleepRecoveryMath.SleepSegment] = [
            SleepRecoveryMath.SleepSegment(start: start, end: start.addingTimeInterval(3600), stageName: "éveillé", sourceName: "Apple Watch"),
            SleepRecoveryMath.SleepSegment(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(7200), stageName: "essentiel", sourceName: "Apple Watch"),
            SleepRecoveryMath.SleepSegment(start: start.addingTimeInterval(7200), end: start.addingTimeInterval(10800), stageName: "profond", sourceName: "Apple Watch"),
            SleepRecoveryMath.SleepSegment(start: start.addingTimeInterval(10800), end: start.addingTimeInterval(14400), stageName: "paradoxal", sourceName: "Apple Watch")
        ]
        let episodes = SleepRecoveryMath.episodes_from_segments(segments)
        #expect(episodes.count == 1, "attendu 1 épisode, obtenu \(episodes.count)")
        if let episode = episodes.first {
            #expect(abs(episode.duration - 14400) < 1)
            #expect(abs((episode.stageSeconds["éveillé"] ?? 0) - 3600) < 1)
            #expect(abs((episode.stageSeconds["essentiel"] ?? 0) - 3600) < 1)
            #expect(abs((episode.stageSeconds["profond"] ?? 0) - 3600) < 1)
            #expect(abs((episode.stageSeconds["paradoxal"] ?? 0) - 3600) < 1)
            #expect(episode.sourceName == "Apple Watch")
        }
    }

    /// Réveil, « mode repos » coupé, puis rendormi : Santé additionne les deux sommeils.
    @Test("Se recoucher après un lever prolonge la nuit : sommeil additionné, lever mis à part")
    func resumed_night() throws {
        func part(_ stage: String, _ from: Double, _ to: Double) -> SleepRecoveryMath.SleepSegment {
            .init(start: sessionEnd.addingTimeInterval(from * 60), end: sessionEnd.addingTimeInterval(to * 60), stageName: stage, sourceName: "Montre")
        }
        let first = [part("essentiel", 0, 300), part("éveillé", 300, 310), part("paradoxal", 310, 390)], again = [part("essentiel", 460, 570)]
        let episodes = SleepRecoveryMath.episodes_from_segments(first + again)
        let night = try #require(episodes.first)
        #expect(episodes.count == 1 && night.totalSleepSeconds == 490 * 60)
        #expect(night.duration == 500 * 60 && night.end == again[0].end)
        #expect(night.breaks == [DateInterval(start: first[2].end, end: again[0].start)])
        #expect(night.parts.map(\.duration) == [390 * 60, 110 * 60])

        // Debout, le cœur ne compte pas dans la nuit.
        let beats = [(100.0, 50.0), (420, 110), (500, 54)].map { MetricSample(timestamp: sessionEnd.addingTimeInterval($0.0 * 60), value: $0.1) }
        let report = SleepRecoveryMath.night_report(episode: night, heartRateSamples: beats, hrvSdnnSamples: beats, respiratoryRateSamples: [], spo2Samples: [])
        #expect(report.nightHeartRateMaximumBpm == 54 && report.hrvSdnnMsAverage == 52)

        // Même total dans la carte, l'historique et la page Sommeil.
        let now = sessionEnd.addingTimeInterval(600 * 60)
        let score = try #require(SleepNight(first + again, now: now))
        #expect(score.asleep == 490 * 60 && score.end == again[0].end)
        #expect(WellnessBuilder.days(segments: first + again, hrv: [], resting: [], respiratory: [], wrist: []).compactMap(\.sleepSeconds) == [490 * 60])
        let figures = try #require(SleepFigures(night: night, segments: first + again))
        #expect(figures.asleep == 490 * 60 && figures.inBed == 500 * 60 && figures.breaks.count == 1)
        // Le lever est aussi un éveil : il relie les deux sommeils dans le graphe.
        #expect(figures.wakes.map(\.duration) == [10 * 60, 70 * 60])
        #expect(score.phases.map(\.stage) == [.core, .awake, .rem, .awake, .core])

        // La nuit relue après la seconde phase remplace celle qui s'arrêtait au premier réveil.
        #expect(try #require(SleepNight(first, now: now)).asleep == 380 * 60)
        let decoded = try JSONDecoder().decode(SleepRecoveryMath.Episode.self, from: JSONEncoder().encode(night))
        #expect(decoded == night)
    }

    @Test("Une sieste reste à part, avant comme après la nuit")
    func naps_stay_apart() {
        func part(_ from: Double, _ to: Double) -> SleepRecoveryMath.SleepSegment {
            .init(start: sessionEnd.addingTimeInterval(from * 3600), end: sessionEnd.addingTimeInterval(to * 3600), stageName: "essentiel", sourceName: "Montre")
        }
        // Somme du soir à deux heures du coucher, puis sieste cinq heures après le lever.
        #expect(SleepRecoveryMath.episodes_from_segments([part(0, 0.5), part(2.5, 10), part(15, 15.5)]).count == 3)
        // Endormi, réveillé une heure, rendormi : une seule nuit.
        #expect(SleepRecoveryMath.episodes_from_segments([part(0, 1.5), part(2.5, 8)]).count == 1)
    }

    @Test("Moins de deux heures entre deux sommeils : un éveil les relie, sans ajouter de sommeil")
    func bridged_sleep() {
        func part(_ stage: String, _ from: Double, _ to: Double) -> SleepRecoveryMath.SleepSegment {
            .init(start: sessionEnd.addingTimeInterval(from * 60), end: sessionEnd.addingTimeInterval(to * 60), stageName: stage, sourceName: "Montre")
        }
        // Un éveil mesuré au milieu du trou, un désaccord et un sommeil sans phase : un seul éveil, sans trou.
        let near = SleepRecoveryMath.bridged([part("éveillé", -10, 0), part("essentiel", 0, 240), part("éveillé", 240, 245), part("indéterminé", 250, 255), part("non spécifié", 359, 480), part("éveillé", 480, 490)])
        #expect(near == [part("éveillé", -10, 0), part("essentiel", 0, 240), part("éveillé", 240, 359), part("non spécifié", 359, 480), part("éveillé", 480, 490)])
        // Deux heures ou plus : le trou reste un trou.
        let far = [part("essentiel", 0, 240), part("éveillé", 240, 245), part("essentiel", 360, 480)]
        #expect(SleepRecoveryMath.bridged(far) == far)
        // Un premier somme court rejoint aussi la nuit, jusqu'à deux heures non comprises.
        #expect(SleepRecoveryMath.episodes_from_segments([part("essentiel", 0, 60), part("essentiel", 179, 600)]).count == 1)
        #expect(SleepRecoveryMath.episodes_from_segments([part("essentiel", 0, 60), part("essentiel", 180, 600)]).count == 2)
    }

    @Test("Segments bruts : trou > tolérance → deux nuits distinctes")
    func episodes_from_segments_split_on_gap() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        // Nuit 1 : 4 h ; trou de 4 h ; nuit 2 : 4 h.
        let segments: [SleepRecoveryMath.SleepSegment] = [
            SleepRecoveryMath.SleepSegment(start: start, end: start.addingTimeInterval(4 * 3600), stageName: "essentiel", sourceName: "Apple Watch"),
            SleepRecoveryMath.SleepSegment(start: start.addingTimeInterval(8 * 3600), end: start.addingTimeInterval(12 * 3600), stageName: "essentiel", sourceName: "Apple Watch")
        ]
        let episodes = SleepRecoveryMath.episodes_from_segments(segments)
        #expect(episodes.count == 2, "attendu 2 épisodes, obtenu \(episodes.count)")
    }

    @Test("Segments bruts : chevauchement fusionné sans double comptage")
    func episodes_from_segments_overlap() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        // Deux segments qui se chevauchent d'une heure : la nuit fait 5 h, pas 7.
        let segments: [SleepRecoveryMath.SleepSegment] = [
            SleepRecoveryMath.SleepSegment(start: start, end: start.addingTimeInterval(4 * 3600), stageName: "essentiel", sourceName: "A"),
            SleepRecoveryMath.SleepSegment(start: start.addingTimeInterval(3 * 3600), end: start.addingTimeInterval(5 * 3600), stageName: "profond", sourceName: "A")
        ]
        let episodes = SleepRecoveryMath.episodes_from_segments(segments)
        #expect(episodes.count == 1)
        if let episode = episodes.first {
            #expect(abs(episode.duration - 5 * 3600) < 1, "durée obtenue : \(episode.duration)")
        }
    }

    @Test("Les chevauchements de sources et le temps au lit ne gonflent pas le sommeil")
    func overlap_sources_and_in_bed() {
        let start = sessionEnd
        let segments: [SleepRecoveryMath.SleepSegment] = [
            .init(start: start, end: start.addingTimeInterval(8 * 3600), stageName: "au lit", sourceName: "A"),
            .init(start: start, end: start.addingTimeInterval(7 * 3600), stageName: "non spécifié", sourceName: "B"),
            .init(start: start, end: start.addingTimeInterval(3600), stageName: "éveillé", sourceName: "C"),
            .init(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(7 * 3600), stageName: "essentiel", sourceName: "C"),
            .init(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(7 * 3600), stageName: "essentiel", sourceName: "C")
        ]
        let episodes = SleepRecoveryMath.episodes_from_segments(segments)
        #expect(episodes.count == 1)
        if let episode = episodes.first {
            #expect(episode.duration == 7 * 3600)
            #expect(episode.totalSleepSeconds == 6 * 3600)
            #expect(episode.stageSeconds.values.reduce(0, +) == episode.duration)
            let clipped = SleepRecoveryMath.segments_in_episode(segments, episode: episode)
            #expect(clipped.count == 2)
            #expect(SleepRecoveryMath.wake_statistics(segments: clipped).count == 1)
            let report = SleepRecoveryMath.night_report(episode: episode, heartRateSamples: [], hrvSdnnSamples: [], respiratoryRateSamples: [], spo2Samples: [])
            #expect(report.totalSleepSeconds == 6 * 3600)
        }
    }

    @Test("Stades incompatibles : pas de stade détaillé inventé")
    func conflicting_sleep_stages() {
        let start = sessionEnd
        let end = start.addingTimeInterval(4 * 3600)
        let segments: [SleepRecoveryMath.SleepSegment] = [
            .init(start: start, end: end, stageName: "profond", sourceName: "A"),
            .init(start: start, end: end, stageName: "paradoxal", sourceName: "B")
        ]
        let episode = SleepRecoveryMath.episodes_from_segments(segments).first
        #expect(episode?.totalSleepSeconds == 14_400.0)
        #expect(episode?.stageSeconds["non spécifié"] == 14_400.0)
        #expect(episode?.stageSeconds["profond"] == nil)
    }

    @Test("Deux appareils en désaccord : celui qui a mesuré le plus de phases fait foi")
    func conflicting_sources_follow_the_most_complete() {
        let start = sessionEnd
        func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
        let segments: [SleepRecoveryMath.SleepSegment] = [
            .init(start: at(0), end: at(3), stageName: "essentiel", sourceName: "Montre"),
            .init(start: at(3), end: at(4), stageName: "profond", sourceName: "Montre"),
            .init(start: at(4), end: at(4.5), stageName: "éveillé", sourceName: "Montre"),
            .init(start: at(4.5), end: at(8), stageName: "paradoxal", sourceName: "Montre"),
            .init(start: at(2), end: at(5), stageName: "profond", sourceName: "Autre app")
        ]
        let episode = SleepRecoveryMath.episodes_from_segments(segments).first
        #expect(episode?.stageSeconds["non spécifié"] == nil)
        #expect(episode?.stageSeconds["indéterminé"] == nil)
        #expect(episode?.stageSeconds["éveillé"] == 1800)
        #expect(episode?.stageSeconds["profond"] == 3600)
        #expect(episode?.totalSleepSeconds == 7.5 * 3600)
    }

    @Test("Nuit précédente : la plus récente, jamais un épisode futur")
    func previous_night_most_recent() {
        let old = SleepRecoveryMath.Episode(start: sessionEnd.addingTimeInterval(-30 * 3600), end: sessionEnd.addingTimeInterval(-20 * 3600), stageSeconds: [:], sourceName: "test")
        let recent = SleepRecoveryMath.Episode(start: sessionEnd.addingTimeInterval(-8 * 3600), end: sessionEnd.addingTimeInterval(-1 * 3600), stageSeconds: [:], sourceName: "test")
        let future = SleepRecoveryMath.Episode(start: sessionEnd.addingTimeInterval(3600), end: sessionEnd.addingTimeInterval(8 * 3600), stageSeconds: [:], sourceName: "test")
        #expect(SleepRecoveryMath.select_previous_night(session_start: sessionEnd, episodes: [old, recent, future]) == recent)
        #expect(SleepRecoveryMath.select_previous_night(session_start: sessionEnd, episodes: [future]) == nil)
    }

    @Test("Le décodage de récupération conserve l’écart HRV distinct de la FC")
    func recovery_hrv_roundtrip() throws {
        let report = RecoveryReport(night: nil, otherNights: [], baselineHR7DaysBpm: 50, baselineHR28DaysBpm: 51, hrDeviation7DaysPercent: 4, hrDeviation28DaysPercent: 2, baselineHRV7DaysMs: 42, hrvDeviation7DaysPercent: -12, computedAt: sessionEnd)
        let decoded = try JSONDecoder().decode(RecoveryReport.self, from: JSONEncoder().encode(report))
        #expect(decoded.hrvDeviation7DaysPercent == -12)
        #expect(decoded.hrDeviation7DaysPercent == 4)
    }

    @Test("Segments vides : aucun épisode")
    func episodes_from_segments_empty() {
        #expect(SleepRecoveryMath.episodes_from_segments([]).isEmpty)
    }

    // Nuit de test : épisode de `durationHours` démarrant à `startOffsetHours` de la fin de séance,
    // avec des échantillons de FC espacés de 5 min (moyenne nocturne = moyenne des valeurs).
    private func make_night(startOffsetHours: Double, durationHours: Double, hrValues: [Double]) -> (episode: SleepRecoveryMath.Episode, samples: [MetricSample]) {
        let start = sessionEnd.addingTimeInterval(startOffsetHours * 3600)
        let end = start.addingTimeInterval(durationHours * 3600)
        let episode = SleepRecoveryMath.Episode(start: start, end: end, stageSeconds: [:], sourceName: "test")
        var samples: [MetricSample] = []
        for (index, bpm) in hrValues.enumerated() {
            let timestamp = start.addingTimeInterval(Double(index + 1) * 300)
            samples.append(MetricSample(timestamp: timestamp, value: bpm))
        }
        return (episode, samples)
    }

    @Test("Baseline 7 j : moyenne des moyennes nocturnes (4 nuits → 53 bpm)")
    func baseline_7_days_average() {
        let nights = [
            make_night(startOffsetHours: -6 * 24, durationHours: 8, hrValues: [50, 50]),
            make_night(startOffsetHours: -4 * 24, durationHours: 8, hrValues: [52, 52]),
            make_night(startOffsetHours: -2 * 24, durationHours: 8, hrValues: [54, 54]),
            make_night(startOffsetHours: -1 * 24, durationHours: 8, hrValues: [56, 56])
        ]
        let episodes = nights.map(\.episode)
        let samples = nights.flatMap(\.samples)
        let base7 = SleepRecoveryMath.baseline_night_average(
            episodes: episodes, heartRateSamples: samples, hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 7, minNights: SleepRecoveryMath.baselineMinNights7Days
        )
        #expect(abs((base7.heartRateBpm ?? 0) - 53) < 0.001, "baseline obtenue : \(String(describing: base7.heartRateBpm))")
        // 4 nuits seulement < 10 : la baseline 28 j est absente, pas inventée.
        let base28 = SleepRecoveryMath.baseline_night_average(
            episodes: episodes, heartRateSamples: samples, hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 28, minNights: SleepRecoveryMath.baselineMinNights28Days
        )
        #expect(base28.heartRateBpm == nil)
    }

    @Test("Baseline : moins de nuits que le minimum → nil")
    func baseline_too_few_nights() {
        let nights = [
            make_night(startOffsetHours: -4 * 24, durationHours: 8, hrValues: [50, 50]),
            make_night(startOffsetHours: -1 * 24, durationHours: 8, hrValues: [52, 52])
        ]
        let base7 = SleepRecoveryMath.baseline_night_average(
            episodes: nights.map(\.episode), heartRateSamples: nights.flatMap(\.samples), hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 7, minNights: SleepRecoveryMath.baselineMinNights7Days
        )
        #expect(base7.heartRateBpm == nil)
    }

    @Test("Baseline : fenêtre glissante (nuit de −8 j exclue de 7 j, incluse de 28 j)")
    func baseline_window_boundary() {
        let nights = [
            make_night(startOffsetHours: -8 * 24, durationHours: 8, hrValues: [99, 99]),
            make_night(startOffsetHours: -6 * 24, durationHours: 8, hrValues: [50, 50]),
            make_night(startOffsetHours: -4 * 24, durationHours: 8, hrValues: [52, 52]),
            make_night(startOffsetHours: -2 * 24, durationHours: 8, hrValues: [54, 54])
        ]
        let episodes = nights.map(\.episode)
        let samples = nights.flatMap(\.samples)
        let base7 = SleepRecoveryMath.baseline_night_average(
            episodes: episodes, heartRateSamples: samples, hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 7, minNights: 3
        )
        // La nuit de −8 j (99 bpm) n'entre pas dans la fenêtre 7 j : (50+52+54)/3 = 52.
        #expect(abs((base7.heartRateBpm ?? 0) - 52) < 0.001, "baseline 7 j obtenue : \(String(describing: base7.heartRateBpm))")
        let base28 = SleepRecoveryMath.baseline_night_average(
            episodes: episodes, heartRateSamples: samples, hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 28, minNights: 3
        )
        // Sur 28 j, la nuit de −8 j compte : (99+50+52+54)/4 = 63,75.
        #expect(abs((base28.heartRateBpm ?? 0) - 63.75) < 0.001, "baseline 28 j obtenue : \(String(describing: base28.heartRateBpm))")
    }

    @Test("Baseline : HRV et FC évaluées indépendamment (seuils séparés)")
    func baseline_hrv_independent() {
        let nights = [
            make_night(startOffsetHours: -6 * 24, durationHours: 8, hrValues: [50, 50]),
            make_night(startOffsetHours: -4 * 24, durationHours: 8, hrValues: [52, 52]),
            make_night(startOffsetHours: -2 * 24, durationHours: 8, hrValues: [54, 54])
        ]
        // HRV seulement sur 2 nuits : 40 ms puis 60 ms → moyenne nocturne 40 et 60.
        var hrvSamples: [MetricSample] = []
        let firstStart = sessionEnd.addingTimeInterval(-6 * 24 * 3600)
        let secondStart = sessionEnd.addingTimeInterval(-4 * 24 * 3600)
        hrvSamples.append(MetricSample(timestamp: firstStart.addingTimeInterval(600), value: 40))
        hrvSamples.append(MetricSample(timestamp: secondStart.addingTimeInterval(600), value: 60))
        let base = SleepRecoveryMath.baseline_night_average(
            episodes: nights.map(\.episode), heartRateSamples: nights.flatMap(\.samples), hrvSdnnSamples: hrvSamples,
            referenceDate: sessionEnd, days: 7, minNights: 3
        )
        #expect(abs((base.heartRateBpm ?? 0) - 52) < 0.001, "FC obtenue : \(String(describing: base.heartRateBpm))")
        #expect(base.hrvMs == nil, "2 nuits HRV < 3 minimum : doit rester nil")
    }

    @Test("Baseline : nuit trop courte (< 3 h) ignorée")
    func baseline_short_night_ignored() {
        let longNight = make_night(startOffsetHours: -4 * 24, durationHours: 8, hrValues: [50, 50])
        let shortNap = make_night(startOffsetHours: -1 * 24, durationHours: 1, hrValues: [99, 99])
        let base = SleepRecoveryMath.baseline_night_average(
            episodes: [longNight.episode, shortNap.episode],
            heartRateSamples: longNight.samples + shortNap.samples, hrvSdnnSamples: [],
            referenceDate: sessionEnd, days: 7, minNights: 1
        )
        #expect(abs((base.heartRateBpm ?? 0) - 50) < 0.001, "la sieste de 1 h ne doit pas compter")
    }

    @Test("Épisode chevauchant minuit : géré par les dates absolues")
    func night_crossing_midnight() {
        // Nuit 23h → 5h le lendemain : durée 6 h, sans aucune logique « heure ».
        let dayStart = Calendar.current.startOfDay(for: sessionEnd)
        let night = SleepRecoveryMath.Episode(
            start: dayStart.addingTimeInterval(23 * 3600),
            end: dayStart.addingTimeInterval(29 * 3600),
            stageSeconds: [:],
            sourceName: "test"
        )
        #expect(abs(night.duration - 6 * 3600) < 1)
        // Séance finissant ce soir-là : la nuit est bien dans la fenêtre.
        let sessionEndTonight = dayStart.addingTimeInterval(18 * 3600)
        let result = SleepRecoveryMath.select_night(session_end: sessionEndTonight, episodes: [night])
        #expect(result.selected?.start == night.start)
    }
}
