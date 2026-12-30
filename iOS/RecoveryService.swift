import Foundation
import iWorkoutShared

/// Récupération d'une séance : nuit précédente, nuit suivante et références sur 7 et
/// 28 nuits, lues dans Santé. Aucune valeur n'est inventée : sans mesure, un champ reste nil.
/// Toutes les lectures indépendantes partent en parallèle, hors du fil de l'interface.
final class RecoveryService: Sendable {
    private let reader = HealthKitRecoveryReader()
    private let analyses: SessionAnalysisService

    init(analyses: SessionAnalysisService) {
        self.analyses = analyses
    }

    /// La fenêtre de recherche de la nuit suivante est-elle fermée ?
    /// Tant qu'elle est ouverte, la nuit en cours n'est pas encore complète.
    static func is_window_closed(sessionEnd: Date, now: Date = Date()) -> Bool {
        now >= sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset)
    }

    /// Un rapport est à refaire s'il manque, si la nuit suivante a pu s'ajouter depuis,
    /// ou si rien n'avait été trouvé (les données de la montre arrivent parfois plus tard).
    static func needs_update(_ report: RecoveryReport?, sessionEnd: Date, now: Date = Date()) -> Bool {
        guard let report else { return true }
        let windowEnd = sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset)
        if report.computedAt < windowEnd, now.timeIntervalSince(report.computedAt) > 3_600 { return true }
        return report.previousNightDetail == nil && now.timeIntervalSince(report.computedAt) > 86_400
            && now.timeIntervalSince(sessionEnd) < 14 * 86_400
    }

    /// Rapport enregistré s'il est encore valable, sinon relu dans Santé puis conservé.
    func report(for session: RunningSession, temporary: Bool = false, force: Bool = false) async -> RecoveryReport? {
        let known = await analyses.recovery(for: session.id, temporary: temporary)
        guard force || Self.needs_update(known, sessionEnd: session.endDate) else { return known }
        guard HealthKitAuthorization.is_available() else { return known }
        let fresh = await compute(start: session.startDate, end: session.endDate)
        guard let fresh, !Task.isCancelled else { return known }
        await analyses.update_recovery(fresh, for: session.id, temporary: temporary)
        return fresh
    }

    /// Plafond de points par série nocturne conservée (la donnée brute reste dans Santé).
    private static let nightSeriesTargetCount = 360

    private func compute(start sessionStart: Date, end sessionEnd: Date) async -> RecoveryReport? {
        // Les deux nuits sont indépendantes : la précédente est disponible immédiatement.
        async let next = next_night(sessionEnd: sessionEnd)
        async let previous = previous_night(sessionStart: sessionStart)
        let (following, preceding) = await (next, previous)
        guard following.detail != nil || preceding != nil, !Task.isCancelled else { return nil }

        // Références : toutes les nuits des 28 jours strictement antérieurs à la séance.
        let windowStart = sessionEnd.addingTimeInterval(-28 * 24 * 3600)
        async let episodes = reader.fetch_sleep_episodes(start: windowStart, end: sessionEnd)
        async let heart = reader.fetch_heart_rate_samples(start: windowStart, end: sessionEnd)
        async let hrv = reader.fetch_hrv_sdnn_samples(start: windowStart, end: sessionEnd)
        let (nights, heartRate, variability) = await (episodes, heart, hrv)
        func baseline(_ days: Int, _ minimum: Int) -> (heartRateBpm: Double?, hrvMs: Double?) {
            let value = SleepRecoveryMath.baseline_night_average(episodes: nights, heartRateSamples: heartRate, hrvSdnnSamples: variability,
                                                                 referenceDate: sessionEnd, days: days, minNights: minimum)
            return (value.heartRateBpm, value.hrvMs)
        }
        let week = baseline(7, SleepRecoveryMath.baselineMinNights7Days)
        let month = baseline(28, SleepRecoveryMath.baselineMinNights28Days)
        let night = following.detail?.report
        func deviation(_ current: Double?, _ reference: Double?) -> Double? {
            current.flatMap { SleepRecoveryMath.relative_deviation_percent(current: $0, baseline: reference) }
        }
        return RecoveryReport(
            night: night,
            otherNights: following.others,
            baselineHR7DaysBpm: week.heartRateBpm,
            baselineHR28DaysBpm: month.heartRateBpm,
            hrDeviation7DaysPercent: deviation(night?.nightHeartRateAverageBpm, week.heartRateBpm),
            hrDeviation28DaysPercent: deviation(night?.nightHeartRateAverageBpm, month.heartRateBpm),
            baselineHRV7DaysMs: week.hrvMs,
            hrvDeviation7DaysPercent: deviation(night?.hrvSdnnMsAverage, week.hrvMs),
            computedAt: Date(),
            nightDetail: following.detail,
            previousNightDetail: preceding
        )
    }

    /// Fenêtre de recherche de la nuit suivante : [fin − 2 h, fin + 36 h].
    private func next_night(sessionEnd: Date) async -> (detail: NightDetail?, others: [SleepRecoveryMath.Episode]) {
        let segments = await reader.fetch_sleep_segments(
            start: sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowStartOffset),
            end: sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset))
        let selection = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: SleepRecoveryMath.episodes_from_segments(segments))
        guard let episode = selection.selected else { return (nil, selection.others) }
        return (await Self.night_detail(episode: episode, segments: segments, reader: reader), selection.others)
    }

    /// Fenêtre de recherche de la nuit précédente : [début − 36 h, début + 2 h].
    private func previous_night(sessionStart: Date) async -> NightDetail? {
        let segments = await reader.fetch_sleep_segments(
            start: sessionStart.addingTimeInterval(SleepRecoveryMath.previousWindowStartOffset),
            end: sessionStart.addingTimeInterval(SleepRecoveryMath.previousWindowEndOffset))
        guard let episode = SleepRecoveryMath.select_previous_night(session_start: sessionStart,
                                                                    episodes: SleepRecoveryMath.episodes_from_segments(segments)) else { return nil }
        return await Self.night_detail(episode: episode, segments: segments, reader: reader)
    }

    /// Résumé, stades rognés à l'épisode, réveils et séries nocturnes allégées.
    static func night_detail(episode: SleepRecoveryMath.Episode, segments: [SleepRecoveryMath.SleepSegment], reader: HealthKitRecoveryReader, lightens: Bool = true) async -> NightDetail {
        async let heart = reader.fetch_heart_rate_samples(start: episode.start, end: episode.end)
        async let hrv = reader.fetch_hrv_sdnn_samples(start: episode.start, end: episode.end)
        async let breathing = reader.fetch_respiratory_rate_samples(start: episode.start, end: episode.end)
        async let oxygen = reader.fetch_spo2_samples(start: episode.start, end: episode.end)
        async let wrist = reader.fetch_wrist_temperature_samples(start: episode.start, end: episode.end)
        let (heartRate, variability, respiratory, spo2, temperature) = await (heart, hrv, breathing, oxygen, wrist)
        let clipped = SleepRecoveryMath.segments_in_episode(segments, episode: episode)
        let wakes = SleepRecoveryMath.wake_statistics(segments: clipped)
        func lighten(_ samples: [MetricSample]) -> [MetricSample] {
            let night = samples.filter { episode.contains($0.timestamp) }
            return lightens ? SampleSeriesMath.downsample(night, targetCount: Self.nightSeriesTargetCount) : night
        }
        return NightDetail(
            report: SleepRecoveryMath.night_report(episode: episode, heartRateSamples: heartRate, hrvSdnnSamples: variability,
                                                   respiratoryRateSamples: respiratory, spo2Samples: spo2),
            segments: clipped,
            wakeCount: wakes.count,
            wakeTotalSeconds: wakes.totalSeconds,
            heartRateSamples: lighten(heartRate),
            hrvSdnnSamples: lighten(variability),
            respiratoryRateSamples: lighten(respiratory),
            spo2Samples: lighten(spo2),
            wristTemperatureCelsiusSamples: lighten(temperature)
        )
    }
}
