import Foundation
import iWorkoutShared

/// Tout ce que l'app sait d'une nuit.
struct SleepReport: Sendable {
    let night: SleepRecoveryMath.Episode
    let detail: NightDetail
    let figures: SleepFigures
    let score: SleepNight?
    let breathing: SleepBreathing?
    let naps: [SleepRecoveryMath.Episode]
    /// Coucher et lever habituels : médiane des 14 nuits d'avant, en secondes depuis minuit du jour du réveil.
    let usualBedtime: TimeInterval?
    let usualRise: TimeInterval?
}

/// Nuits des dernières semaines, lues dans Santé. L'accueil lit la dernière ; les autres
/// ne sont détaillées que si on les ouvre.
@MainActor @Observable
final class SleepCenter {
    static let shared = SleepCenter()
    /// Nuits consultables, de la plus ancienne à la plus récente.
    private(set) var nights: [SleepRecoveryMath.Episode] = []
    private(set) var isLoaded = false
    /// Rapports et FC, rangés par heure de fin de nuit.
    private(set) var reports: [Date: SleepReport] = [:]
    private(set) var hearts: [Date: SleepHeart] = [:]

    @ObservationIgnored private var source = Source()
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// Mêmes fenêtres que le widget « Ma journée » : les deux affichent le même score.
    private nonisolated static let scoreSpan = 21 * 86_400.0, variabilitySpan = 30 * 86_400.0, span = 52 * 86_400.0

    private struct Source: Sendable {
        var segments: [SleepRecoveryMath.SleepSegment] = []
        var episodes: [SleepRecoveryMath.Episode] = []
        var nights: [SleepRecoveryMath.Episode] = []
        var variability: [MetricSample] = []
    }

    var latest: SleepReport? { nights.last.flatMap { reports[$0.end] } }

    func refresh(force: Bool = false) async {
        if let reading {
            await reading.value
            // Une demande forcée suit de nouvelles mesures : la lecture en cours a pu les manquer.
            if !force { return }
            if let next = self.reading { return await next.value }
        }
        if !force, let lastRead, Date().timeIntervalSince(lastRead) < 60 { return }
        let task = Task { await read() }
        reading = task
        await task.value
        reading = nil
    }

    /// De nouvelles mesures attendent : la prochaine ouverture relit la nuit.
    func expire() { lastRead = nil }

    private func read() async {
        let now = Date(), found = await Self.load(now: now, demo: LaunchArguments.is_demo_mode)
        // Santé verrouillée ne renvoie rien : la dernière lecture reste affichée.
        guard let last = found.nights.last else { isLoaded = true; return }
        let changed = found.segments != source.segments
        let report = await Self.report(last, source: found, now: now, demo: LaunchArguments.is_demo_mode)
        source = found
        // La nuit la plus récente se complète encore après le réveil : elle est toujours relue.
        if changed { reports = [:]; hearts = [:] }
        reports[last.end] = report
        nights = found.nights.suffix(30)
        isLoaded = true
        lastRead = now
    }

    /// Détaille une nuit déjà listée.
    func open(_ night: SleepRecoveryMath.Episode) async {
        guard reports[night.end] == nil else { return }
        let report = await Self.report(night, source: source, now: night.end, demo: LaunchArguments.is_demo_mode)
        if nights.contains(night) { reports[night.end] = report }
    }

    /// FC de chaque nuit, pour situer celle qui est affichée.
    func compare_hearts() async {
        let missing = nights.filter { hearts[$0.end] == nil }
        guard !missing.isEmpty else { return }
        #if DEBUG
        if LaunchArguments.is_demo_mode {
            for (index, night) in missing.enumerated() {
                let wave = 2 * sin(Double(index) * 1.3)
                hearts[night.end] = SleepHeart(low: 45 + wave, mean: 52 + wave, high: 71 + 2 * wave)
            }
            return
        }
        #endif
        let found = await HealthKitRecoveryReader().fetch_heart_ranges(missing.map { DateInterval(start: $0.start, end: $0.end) })
        hearts.merge(found) { $1 }
    }

    // MARK: - Lecture, hors du fil de l'interface

    private nonisolated static func load(now: Date, demo: Bool) async -> Source {
        await Task.detached(priority: .userInitiated) {
            var source = Source()
            #if DEBUG
            if demo { source.segments = DemoSleep.segments(now: now) }
            #endif
            if !demo {
                let reader = HealthKitRecoveryReader(), start = now.addingTimeInterval(-span)
                async let segments = reader.fetch_sleep_segments(start: start, end: now)
                async let variability = reader.fetch_hrv_sdnn_samples(start: start, end: now)
                (source.segments, source.variability) = await (segments, variability)
            }
            source.episodes = SleepRecoveryMath.episodes_from_segments(source.segments).filter { $0.end <= now }
            source.nights = SleepFigures.nights(source.episodes)
            return source
        }.value
    }

    private nonisolated static func report(_ night: SleepRecoveryMath.Episode, source: Source, now: Date, demo: Bool) async -> SleepReport? {
        await Task.detached(priority: .userInitiated) {
            // Le temps « au lit » peut déborder de la nuit.
            let around = source.segments.filter { $0.end > night.start - 6 * 3_600 && $0.start < night.end + 6 * 3_600 }
            var detail: NightDetail, breathing: SleepBreathing?
            #if DEBUG
            if demo { (detail, breathing) = (Self.simulated(night, around), SleepBreathing(disturbances: 1.8, isElevated: false, alerts: 0)) }
            else {
                async let measures = RecoveryService.night_detail(episode: night, segments: around, reader: HealthKitRecoveryReader(), lightens: false)
                async let breath = HealthKitRecoveryReader().fetch_sleep_breathing(start: night.start, end: night.end)
                (detail, breathing) = await (measures, breath)
            }
            #else
            async let measures = RecoveryService.night_detail(episode: night, segments: around, reader: HealthKitRecoveryReader(), lightens: false)
            async let breath = HealthKitRecoveryReader().fetch_sleep_breathing(start: night.start, end: night.end)
            (detail, breathing) = await (measures, breath)
            #endif
            guard let figures = SleepFigures(night: night, segments: around, heart: detail.heartRateSamples) else { return nil }
            let score = SleepNight(source.segments.filter { $0.end > now - scoreSpan && $0.start < now },
                                   hrv: source.variability.filter { $0.timestamp > now - variabilitySpan && $0.timestamp <= now }, now: now)
            let before = source.nights.filter { $0.end < night.start }.suffix(14)
            let clocks = before.compactMap { past -> (TimeInterval, TimeInterval)? in
                SleepFigures(night: past, segments: source.segments.filter { $0.end > past.start - 6 * 3_600 && $0.start < past.end + 6 * 3_600 })
                    .map { (SleepFigures.clock($0.bedtime, wakingDay: past.end), SleepFigures.clock($0.rise, wakingDay: past.end)) }
            }
            return SleepReport(night: night, detail: detail, figures: figures, score: score?.start == night.start ? score : nil, breathing: breathing,
                               naps: SleepFigures.naps(around: night, in: source.episodes, excluding: source.nights),
                               usualBedtime: clocks.count >= 5 ? RunningMath.median(clocks.map(\.0)) : nil,
                               usualRise: clocks.count >= 5 ? RunningMath.median(clocks.map(\.1)) : nil)
        }.value
    }

    #if DEBUG
    private nonisolated static func simulated(_ night: SleepRecoveryMath.Episode, _ segments: [SleepRecoveryMath.SleepSegment]) -> NightDetail {
        let heart = DemoSleep.series(night, every: 5, mean: 52, swing: 7), hrv = DemoSleep.series(night, every: 45, mean: 64, swing: 14)
        let breath = DemoSleep.series(night, every: 15, mean: 14.3, swing: 1.4), oxygen = DemoSleep.series(night, every: 40, mean: 96, swing: 1.6)
        let clipped = SleepRecoveryMath.segments_in_episode(segments, episode: night), wakes = SleepRecoveryMath.wake_statistics(segments: clipped)
        return NightDetail(report: SleepRecoveryMath.night_report(episode: night, heartRateSamples: heart, hrvSdnnSamples: hrv, respiratoryRateSamples: breath, spo2Samples: oxygen),
                           segments: clipped, wakeCount: wakes.count, wakeTotalSeconds: wakes.totalSeconds, heartRateSamples: heart, hrvSdnnSamples: hrv,
                           respiratoryRateSamples: breath, spo2Samples: oxygen, wristTemperatureCelsiusSamples: [MetricSample(timestamp: night.start, value: 35.6)])
    }
    #endif
}
