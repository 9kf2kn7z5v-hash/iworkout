import Foundation
import iWorkoutShared

/// Service de récupération post-séance (côté iPhone) : sélectionne la nuit suivant
/// la séance, calcule son résumé et les baselines 7 / 28 nuits depuis HealthKit,
/// puis remplit le sidecar d'analyse de la séance.
/// Aucune valeur n'est inventée : sans mesure, les champs restent nil.
@MainActor
public final class RecoveryService {

    private let reader: HealthKitRecoveryReader
    private let analysisService: SessionAnalysisService

    public init(
        reader: HealthKitRecoveryReader = HealthKitRecoveryReader(),
        analysisService: SessionAnalysisService
    ) {
        self.reader = reader
        self.analysisService = analysisService
    }

    /// La fenêtre de recherche de la nuit suivante est-elle fermée ?
    /// Tant qu'elle est ouverte, la nuit en cours n'est pas encore complète.
    public static func is_window_closed(sessionEnd: Date, now: Date = Date()) -> Bool {
        let windowEnd = sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset)
        return now >= windowEnd
    }

    /// Plafond de points par série nocturne persistée (décimée, la donnée brute n'est pas altérée).
    private static let nightSeriesTargetCount = 360

    /// Calcule le rapport de récupération de la séance et le persiste dans le sidecar.
    /// À appeler à la demande (recalcul manuel) ou au démarrage pour les séances récentes.
    public func refresh_recovery(for session: RunningSession) async {
        var report: RecoveryReport?
        if HealthKitAuthorization.is_available() {
            report = await compute_report(sessionStart: session.startDate, sessionEnd: session.endDate)
        }
        if let report {
            analysisService.update_recovery(report, for: session.id)
        }
    }

    /// Consultation Santé sans écrire de sidecar.
    public func preview_report(for session: RunningSession) async -> RecoveryReport? {
        guard HealthKitAuthorization.is_available() else { return nil }
        return await compute_report(sessionStart: session.startDate, sessionEnd: session.endDate)
    }

    /// Construit le rapport complet : nuit suivante (+ nuit précédente, IW-UI-01-C02)
    /// avec hypnogramme et séries nocturnes, plus baselines 7 / 28 jours.
    /// Les deux nuits sont indépendantes : la précédente est disponible immédiatement.
    private func compute_report(sessionStart: Date, sessionEnd: Date) async -> RecoveryReport? {
        var result: RecoveryReport?
        // Fenêtre de recherche de la nuit suivante : [fin − 2 h, fin + 36 h].
        let windowStart = sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowStartOffset)
        let windowEnd = sessionEnd.addingTimeInterval(SleepRecoveryMath.searchWindowEndOffset)
        let nextSegments = await reader.fetch_sleep_segments(start: windowStart, end: windowEnd)
        let episodes = SleepRecoveryMath.episodes_from_segments(nextSegments)
        do {
            let selection = SleepRecoveryMath.select_night(session_end: sessionEnd, episodes: episodes)
            var night: SleepRecoveryMath.NightReport?
            var nightDetail: NightDetail?
            if let episode = selection.selected {
                let detail = await build_night_detail(episode: episode, segments: nextSegments)
                night = detail.report
                nightDetail = detail
            }
            // Nuit précédente : fenêtre [début − 36 h, début + 2 h] (IW-UI-01-C02).
            let previousWindowStart = sessionStart.addingTimeInterval(SleepRecoveryMath.previousWindowStartOffset)
            let previousWindowEnd = sessionStart.addingTimeInterval(SleepRecoveryMath.previousWindowEndOffset)
            let previousSegments = await reader.fetch_sleep_segments(start: previousWindowStart, end: previousWindowEnd)
            let previousEpisodes = SleepRecoveryMath.episodes_from_segments(previousSegments)
            var previousNightDetail: NightDetail?
            if let previousEpisode = SleepRecoveryMath.select_previous_night(session_start: sessionStart, episodes: previousEpisodes) {
                previousNightDetail = await build_night_detail(episode: previousEpisode, segments: previousSegments)
            }
            guard nightDetail != nil || previousNightDetail != nil else { return nil }
            // Baselines : toutes les nuits des 28 jours précédant la séance (strictement avant).
            let baselineWindowStart = sessionEnd.addingTimeInterval(-28 * 24 * 3600)
            let baselineEpisodes = await reader.fetch_sleep_episodes(start: baselineWindowStart, end: sessionEnd)
            let baselineHR = await reader.fetch_heart_rate_samples(start: baselineWindowStart, end: sessionEnd)
            let baselineHRV = await reader.fetch_hrv_sdnn_samples(start: baselineWindowStart, end: sessionEnd)
            let base7 = SleepRecoveryMath.baseline_night_average(
                episodes: baselineEpisodes,
                heartRateSamples: baselineHR,
                hrvSdnnSamples: baselineHRV,
                referenceDate: sessionEnd,
                days: 7,
                minNights: SleepRecoveryMath.baselineMinNights7Days
            )
            let base28 = SleepRecoveryMath.baseline_night_average(
                episodes: baselineEpisodes,
                heartRateSamples: baselineHR,
                hrvSdnnSamples: baselineHRV,
                referenceDate: sessionEnd,
                days: 28,
                minNights: SleepRecoveryMath.baselineMinNights28Days
            )
            var hrDeviation7: Double?
            var hrDeviation28: Double?
            var hrvDeviation7: Double?
            if let night {
                if let nightHR = night.nightHeartRateAverageBpm {
                    hrDeviation7 = SleepRecoveryMath.relative_deviation_percent(current: nightHR, baseline: base7.heartRateBpm)
                    hrDeviation28 = SleepRecoveryMath.relative_deviation_percent(current: nightHR, baseline: base28.heartRateBpm)
                }
                if let nightHRV = night.hrvSdnnMsAverage {
                    hrvDeviation7 = SleepRecoveryMath.relative_deviation_percent(current: nightHRV, baseline: base7.hrvMs)
                }
            }
            result = RecoveryReport(
                night: night,
                otherNights: selection.others,
                baselineHR7DaysBpm: base7.heartRateBpm,
                baselineHR28DaysBpm: base28.heartRateBpm,
                hrDeviation7DaysPercent: hrDeviation7,
                hrDeviation28DaysPercent: hrDeviation28,
                baselineHRV7DaysMs: base7.hrvMs,
                hrvDeviation7DaysPercent: hrvDeviation7,
                computedAt: Date(),
                nightDetail: nightDetail,
                previousNightDetail: previousNightDetail
            )
        }
        return result
    }

    /// Détail complet d'une nuit (IW-UI-01-C02) : résumé, segments rognés à
    /// l'épisode (hypnogramme), réveils et séries nocturnes décimées.
    private func build_night_detail(
        episode: SleepRecoveryMath.Episode,
        segments: [SleepRecoveryMath.SleepSegment]
    ) async -> NightDetail {
        let heartRate = await reader.fetch_heart_rate_samples(start: episode.start, end: episode.end)
        let hrv = await reader.fetch_hrv_sdnn_samples(start: episode.start, end: episode.end)
        let respiratory = await reader.fetch_respiratory_rate_samples(start: episode.start, end: episode.end)
        let spo2 = await reader.fetch_spo2_samples(start: episode.start, end: episode.end)
        let wristTemperature = await reader.fetch_wrist_temperature_samples(start: episode.start, end: episode.end)
        let report = SleepRecoveryMath.night_report(
            episode: episode,
            heartRateSamples: heartRate,
            hrvSdnnSamples: hrv,
            respiratoryRateSamples: respiratory,
            spo2Samples: spo2
        )
        let clippedSegments = SleepRecoveryMath.segments_in_episode(segments, episode: episode)
        let wakes = SleepRecoveryMath.wake_statistics(segments: clippedSegments)
        return NightDetail(
            report: report,
            segments: clippedSegments,
            wakeCount: wakes.count,
            wakeTotalSeconds: wakes.totalSeconds,
            heartRateSamples: SampleSeriesMath.downsample(heartRate, targetCount: Self.nightSeriesTargetCount),
            hrvSdnnSamples: SampleSeriesMath.downsample(hrv, targetCount: Self.nightSeriesTargetCount),
            respiratoryRateSamples: SampleSeriesMath.downsample(respiratory, targetCount: Self.nightSeriesTargetCount),
            spo2Samples: SampleSeriesMath.downsample(spo2, targetCount: Self.nightSeriesTargetCount),
            wristTemperatureCelsiusSamples: SampleSeriesMath.downsample(wristTemperature, targetCount: Self.nightSeriesTargetCount)
        )
    }
}
