import Foundation

/// Une écoute mesurée pendant une séance, comparée au reste de cette même séance.
public struct MediaListen: Codable, Hashable, Sendable, Identifiable {
    public let start: Date
    public let title: String?
    public let artist: String?
    public let kind: String
    /// Temps actif et distance pendant l'écoute.
    public let seconds: Double
    public let meters: Double
    public let meanHeart: Double?
    /// Allure du reste de la séance, nil s'il dure moins de cinq minutes.
    public let restPace: Double?
    /// Origine de l'écoute (`MediaEvent.source`). Nil dans les anciennes empreintes.
    public var source: String? = nil
    /// App qui jouait, si elle est connue.
    public var app: String? { MediaSource.app(source) }
    public var id: Date { start }

    public var pace: Double? { meters >= 50 ? RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: meters) : nil }
    /// Écart en s/km avec le reste de la séance : négatif, on allait plus vite.
    /// Nil quand l'un va plus de deux fois plus vite que l'autre : le reste était surtout de l'arrêt, pas une allure.
    public var gap: Double? {
        guard let pace, let restPace, max(pace, restPace) <= 2 * min(pace, restPace) else { return nil }
        return pace - restPace
    }
}

public enum MediaPace {
    /// En dessous, l'allure d'une écoute ne veut rien dire.
    public static let minimumSeconds = 45.0
    static let minimumRest = 300.0

    public static func listens(_ session: RunningSession, distance resolved: [MetricSample]? = nil) -> [MediaListen] {
        guard !session.mediaEvents.isEmpty else { return [] }
        let distance = resolved ?? DistanceSeriesResolver.resolve(session).samples
        let active = SplitCalculator.active_intervals(start: session.startDate, end: session.endDate, pauses: session.pauses)
        let heart = CoveredIntegral(session.heartRateSamples, start: session.startDate, end: session.endDate, pauses: session.pauses,
                                    maxGap: TrimpCalculator.maxIntervalSeconds,
                                    valid: TrimpCalculator.minPhysiologicalBpm...TrimpCalculator.maxPhysiologicalBpm)
        let totalSeconds = active.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) }
        let totalMeters = (distance.last?.value ?? 0) - (distance.first?.value ?? 0)
        return MediaMatcher.joined(session.mediaEvents).compactMap { event in
            let start = max(event.observedAt, session.startDate), end = min(event.endedAt ?? session.endDate, session.endDate)
            guard end > start else { return nil }
            var seconds = 0.0, meters = 0.0
            for (from, to) in active where to > start && from < end {
                let a = max(from, start), b = min(to, end)
                seconds += b.timeIntervalSince(a)
                if let first = position(a, distance), let last = position(b, distance) { meters += max(0, last - first) }
            }
            guard seconds > 0 else { return nil }
            let rest = totalSeconds - seconds
            return MediaListen(start: start, title: event.title, artist: event.artist, kind: event.mediaKind ?? "unknown",
                               seconds: seconds, meters: meters, meanHeart: heart.mean(start, end)?.value,
                               restPace: rest >= minimumRest && totalMeters - meters >= 300
                                   ? RunningMath.pace_sec_per_km(active_seconds: rest, distance_meters: totalMeters - meters) : nil,
                               source: event.source)
        }
    }

    /// Distance cumulée à une date, interpolée entre deux mesures.
    private static func position(_ date: Date, _ samples: [MetricSample]) -> Double? {
        guard let first = samples.first, let last = samples.last else { return nil }
        if date <= first.timestamp { return first.value }
        if date >= last.timestamp { return last.value }
        var low = 0, high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].timestamp <= date { low = middle } else { high = middle }
        }
        let gap = samples[high].timestamp.timeIntervalSince(samples[low].timestamp)
        return gap > 0 ? samples[low].value + (samples[high].value - samples[low].value) * date.timeIntervalSince(samples[low].timestamp) / gap : samples[low].value
    }

    /// Un titre, ou un artiste, sur plusieurs séances.
    public struct Summary: Identifiable, Hashable, Sendable {
        public let title: String
        public let artist: String?
        public let count: Int
        public let seconds: Double
        public let pace: Double
        /// Écart moyen avec le reste des mêmes séances, pondéré par le temps d'écoute.
        public let gap: Double?
        public var id: String { title + "|" + (artist ?? "") }

        /// L'écoute compte dans cette ligne ; sans artiste, la ligne en réunit un.
        public func contains(_ listen: MediaListen, byArtist: Bool) -> Bool {
            guard listen.seconds >= minimumSeconds, listen.pace != nil else { return false }
            return byArtist ? listen.artist == title : listen.title == title && (listen.artist ?? "") == (artist ?? "")
        }
    }

    /// Titres identifiés, du plus rapide au plus lent par rapport au reste de leurs séances.
    public static func titles(_ listens: [MediaListen], byArtist: Bool = false) -> [Summary] {
        let known = listens.filter { $0.seconds >= minimumSeconds && $0.pace != nil && (byArtist ? $0.artist : $0.title) != nil }
        return Dictionary(grouping: known) { byArtist ? ($0.artist ?? "") : ($0.title ?? "") + "|" + ($0.artist ?? "") }.values.compactMap { items in
            guard let first = items.first, let name = byArtist ? first.artist : first.title else { return nil }
            let seconds = items.reduce(0) { $0 + $1.seconds }
            guard let pace = RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: items.reduce(0) { $0 + $1.meters }) else { return nil }
            let compared = items.filter { $0.gap != nil }, weight = compared.reduce(0) { $0 + $1.seconds }
            return Summary(title: name, artist: byArtist ? nil : first.artist, count: items.count, seconds: seconds, pace: pace,
                           gap: weight > 0 ? compared.reduce(0) { $0 + ($1.gap ?? 0) * $1.seconds } / weight : nil)
        }
        .sorted { ($0.gap ?? .infinity, $0.title) < ($1.gap ?? .infinity, $1.title) }
    }
}
