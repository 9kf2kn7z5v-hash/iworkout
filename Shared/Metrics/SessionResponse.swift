import Foundation

/// Réponse de l'organisme pendant une séance : effets de la fatigue entre le premier et le
/// dernier tiers, délais d'atteinte des zones, allure selon la pente, récupération cardiaque.
public enum SessionResponse {
    public struct Change: Identifiable, Sendable {
        public let name: String
        public let first: Double
        public let last: Double
        public let unit: String
        public let decimals: Int
        public var id: String { name }
        public var delta: Double { 100 * (last - first) / first }
    }

    public struct Zone: Identifiable, Sendable {
        public let index: Int
        public let reached: Double
        public let spent: Double
        public var id: Int { index }
    }

    public struct Terrain: Identifiable, Sendable {
        public let title: String
        public var seconds = 0.0
        public var meters = 0.0
        public var climb = 0.0
        public var id: String { title }
        public var pace: Double? { RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: meters) }
    }

    public struct Detail: Sendable {
        public let halves: RunningMath.DistanceHalves?
        public let changes: [Change]
        public let verticalRatio: Double?
        public let meanPower: Double?
        public let powerVariation: Double?
        public let metersPerBeat: Double?
        public let reservePercent: Double?
        public let zones: [Zone]
        public let terrain: [Terrain]
        public let speedDecoupling: Double?
        public let powerDecoupling: Double?
        public let rejectedHR: Int
    }

    public static func detail(_ s: RunningSession, settings: AppSettings) -> Detail {
        let series = DistanceSeriesResolver.resolve(s).samples
        let heart = s.heartRateSamples.filter { (40...230).contains($0.value) }
        let halves = RunningMath.distance_halves(session: s, samples: series)
        let active = RunningMath.active_duration(start: s.startDate, end: s.endDate, pauses: s.pauses)
        let windows = SplitCalculator.active_intervals(start: s.startDate, end: s.endDate, pauses: s.pauses)
        func wallTime(_ target: Double) -> Date {
            var left = target
            for window in windows {
                let elapsed = window.1.timeIntervalSince(window.0)
                if elapsed >= left { return window.0.addingTimeInterval(left) }
                left -= elapsed
            }
            return s.endDate
        }
        let cutA = wallTime(active / 3), cutB = wallTime(active * 2 / 3)
        func mean(_ samples: [MetricSample], _ from: Date, _ to: Date, _ gap: Double = 30) -> Double? {
            let stats = RunningMath.covered_statistics(samples: samples, start: from, end: to, pauses: s.pauses, maxGapSeconds: gap)
            let expected = RunningMath.active_duration(start: from, end: to, pauses: s.pauses)
            return expected > 0 && stats.coveredSeconds >= 0.8 * expected ? stats.mean : nil
        }
        var changes: [Change] = []
        func change(_ samples: [MetricSample], _ label: String, _ unit: String, decimals: Int = 0, gap: Double = 30) {
            guard active >= 180, let a = mean(samples, s.startDate, cutA, gap),
                  let b = mean(samples, cutB, s.endDate, gap), a > 0, b > 0 else { return }
            changes.append(Change(name: label, first: a, last: b, unit: unit, decimals: decimals))
        }
        change(heart, tr("Fréquence cardiaque"), "bpm")
        change(s.runningSpeedSamples, tr("Vitesse"), "m/s", decimals: 2)
        change(s.powerSamples, tr("Puissance"), "W")
        change(s.cadenceSamples, tr("Cadence"), tr("pas/min"), gap: 90)
        change(s.strideLengthSamples, tr("Longueur de pas"), "m", decimals: 2)
        change(s.verticalOscillationCmSamples, tr("Oscillation verticale"), "cm", decimals: 1)
        change(s.groundContactTimeMsSamples, tr("Contact au sol"), "ms")
        let vertical: Double?
        if let bounce = mean(s.verticalOscillationCmSamples, s.startDate, s.endDate),
           let length = mean(s.strideLengthSamples, s.startDate, s.endDate), bounce > 0, length > 0 {
            vertical = bounce / length
        } else { vertical = nil }
        let pulse = mean(heart, s.startDate, s.endDate)
        var reserve: Double?, efficiency: Double?
        if let pulse, pulse > 0 {
            let range = Double(settings.maxHeartRateBpm) - Double(settings.restingHeartRateBpm)
            if range > 0 { reserve = (pulse - Double(settings.restingHeartRateBpm)) / range * 100 }
            if s.distanceMeters.isFinite, s.distanceMeters > 0 && s.activeDuration > 0 {
                efficiency = s.distanceMeters * 60 / pulse / s.activeDuration
            }
        }

        let power = mean(s.powerSamples, s.startDate, s.endDate)
        var variation: Double?
        if let power, power > 0 {
            let squares = s.powerSamples.map { MetricSample(timestamp: $0.timestamp, value: $0.value * $0.value) }
            if let second = mean(squares, s.startDate, s.endDate) {
                variation = sqrt(max(0, second - power * power)) / power * 100
            }
        }
        let zoneTimes = ZoneCalculator.accumulate_zone_seconds(heart_rate_samples: heart, zones: s.heartRateZones,
            end: s.endDate, start: s.startDate, pauses: s.pauses)
        var first: [Int: Double] = [:]
        for sample in heart.sorted(by: { $0.timestamp < $1.timestamp }) where sample.timestamp >= s.startDate &&
            sample.timestamp < s.endDate && !s.pauses.contains(where: { $0.start <= sample.timestamp && sample.timestamp < $0.end }) {
            let index = s.heartRateZones.zone_index(for_bpm: sample.value)
            if first[index] == nil {
                first[index] = RunningMath.active_duration(start: s.startDate, end: sample.timestamp, pauses: s.pauses)
            }
        }
        let zones = zoneTimes.keys.sorted().compactMap { key -> Zone? in
            guard let start = first[key], let seconds = zoneTimes[key] else { return nil }
            return Zone(index: key, reached: start, spent: seconds)
        }
        let drift = HRDriftCalculator.compute(.init(startDate: s.startDate, endDate: s.endDate, pauses: s.pauses,
                                                   heartRateSamples: heart, distanceSamples: series,
                                                   powerSamples: s.powerSamples, activeDuration: s.activeDuration))
        var bySpeed: Double?
        if let drift, let a = drift.firstHalfSpeedKmh, let b = drift.secondHalfSpeedKmh,
           a > 0 && b > 0 {
            bySpeed = (1 - (b / drift.secondHalfHeartRateBpm) / (a / drift.firstHalfHeartRateBpm)) * 100
        }
        return Detail(halves: halves, changes: changes, verticalRatio: vertical, meanPower: power,
                      powerVariation: variation, metersPerBeat: efficiency, reservePercent: reserve, zones: zones,
                      terrain: terrain(s), speedDecoupling: bySpeed,
                      powerDecoupling: drift?.usedPower == true && power != nil ? drift?.decouplingPercent : nil,
                      rejectedHR: s.heartRateSamples.count - heart.count)
    }

    private static func terrain(_ run: RunningSession) -> [Terrain] {
        var groups = [Terrain(title: tr("Montée")), Terrain(title: tr("Plat")), Terrain(title: tr("Descente"))]
        var origin: GPSSample?, last: GPSSample?
        var meters = 0.0
        for point in TrackSeries.normalized_points(run.gpsPoints) where point.timestamp >= run.startDate && point.timestamp <= run.endDate {
            guard point.hasValidAltitude, point.hasValidCoordinate, (0...30).contains(point.horizontalAccuracy) else {
                origin = nil; last = nil; meters = 0
                continue
            }
            defer { last = point }
            guard let start = origin, let previous = last else { origin = point; continue }
            let delta = point.timestamp.timeIntervalSince(previous.timestamp)
            let move = RunningMath.haversine_meters(from_lat: previous.latitude, from_lon: previous.longitude,
                                                   to_lat: point.latitude, to_lon: point.longitude)
            if delta <= 0 || delta > 30 || move > 13 * delta ||
                run.pauses.contains(where: { $0.start < point.timestamp && $0.end > previous.timestamp }) {
                origin = point; meters = 0
                continue
            }
            meters += move
            guard meters >= 100 else { continue }
            let rise = point.altitude - start.altitude
            let threshold = max(meters * 0.02, point.verticalAccuracy ?? 0, start.verticalAccuracy ?? 0)
            let group = rise > threshold ? 0 : rise < -threshold ? 2 : 1
            groups[group].meters += meters
            groups[group].seconds += point.timestamp.timeIntervalSince(start.timestamp)
            groups[group].climb += rise
            origin = point
            meters = 0
        }
        return groups.filter { $0.seconds > 0 }
    }

    public static func recovery(session: RunningSession, after: [MetricSample]) -> [Int: Double] {
        guard let baseline = session.heartRateSamples.filter({ sample in
            (0...15).contains(session.endDate.timeIntervalSince(sample.timestamp)) && (40...230).contains(sample.value)
        }).max(by: { $0.timestamp < $1.timestamp }) else { return [:] }
        return recovery(from: baseline.value, end: session.endDate, after: after)
    }

    /// Baisse de la fréquence cardiaque 1, 2 et 3 minutes après l'arrêt. Médiane des
    /// mesures à ± 10 s de l'instant ; une minute sans mesure reste absente.
    public static func recovery(from baseline: Double, end: Date, after: [MetricSample]) -> [Int: Double] {
        var result: [Int: Double] = [:]
        for minute in 1...3 {
            let target = end.addingTimeInterval(Double(minute) * 60)
            let nearby = after.filter { abs($0.timestamp.timeIntervalSince(target)) <= 10 && (40...230).contains($0.value) }
            if let value = RunningMath.median(nearby.map(\.value)) { result[minute] = baseline - value }
        }
        return result
    }
}
