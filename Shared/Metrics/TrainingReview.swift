import Foundation

/// Découpage d'une séance selon son plan. Une séance guidée par iWorkout fournit les étapes
/// réellement courues ; sinon les frontières sont déduites des seuils du plan.
public struct TrainingReview: Sendable {
    public struct Row: Identifiable, Sendable {
        public let id: Int
        public let block: TrainingBlock
        public let seconds: Double
        public let meters: Double?
        public let heartRate: Double?
        public let heartChange: Double?
        public let targetMean: Double?
        public let inRange: Bool?
        /// Part du temps mesuré passée dans la cible, relevée pendant la séance guidée.
        public var targetShare: Double? = nil
        /// Étape quittée avant son objectif.
        public var isCut = false
        public var pace: Double? {
            guard let meters, meters >= 20 else { return nil }
            return RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: meters)
        }
    }

    public let rows: [Row]
    public let plannedCount: Int
    public let drift: Double?
    public let interruptedReason: String?
    public var targetCount: Int { rows.compactMap(\.inRange).count }
    public var matched: Int { rows.filter { $0.inRange == true }.count }

    /// Ne compare que les efforts ayant exactement les mêmes objectifs et cibles.
    public var repetitions: (count: Int, mean: Double, variation: Double, finalDelta: Double)? {
        let work = rows.filter { $0.block.role == .work && $0.pace != nil }
        guard let pattern = work.max(by: { a, b in
            work.filter { $0.block.id == a.block.id }.count < work.filter { $0.block.id == b.block.id }.count
        })?.block else { return nil }
        let paces = work.filter {
            $0.block.goal == pattern.goal && $0.block.value == pattern.value &&
            $0.block.target == pattern.target && $0.block.lower == pattern.lower &&
            $0.block.upper == pattern.upper && $0.block.zone == pattern.zone
        }.compactMap(\.pace)
        guard paces.count >= 2, let first = paces.first, let last = paces.last,
              let mean = RunningMath.mean(paces), mean > 0 else { return nil }
        let variance = paces.reduce(0.0) { $0 + pow($1 - mean, 2) } / Double(paces.count)
        return (paces.count, mean, sqrt(variance) / mean * 100, last - first)
    }

    public static func compute(_ plan: TrainingProgram, session s: RunningSession, zones: HeartRateZones,
                               manualDurations: [Int: Double] = [:]) throws -> Self {
        let blocks = try plan.expanded(zones: zones)
        let distances = DistanceSeriesResolver.resolve(s).samples
        let rates = s.heartRateSamples.filter { (40...230).contains($0.value) }.sorted { $0.timestamp < $1.timestamp }
        let power = s.powerSamples.sorted { $0.timestamp < $1.timestamp }
        let cadence = s.cadenceSamples.sorted { $0.timestamp < $1.timestamp }
        let active = RunningMath.active_duration(start: s.startDate, end: s.endDate, pauses: s.pauses)
        let drift = HRDriftCalculator.compute(.init(startDate: s.startDate, endDate: s.endDate, pauses: s.pauses,
            heartRateSamples: rates, distanceSamples: distances, powerSamples: power, activeDuration: active))
        let elevation = blocks.contains { $0.goal == .ascent }
          ? ElevationAnalyzer.gps_segments(TrackSeries.normalized_points(s.gpsPoints)).map { ($0.start, $0.end, max(0, $0.delta)) } : []
        let climbs = cumulative(elevation)
        let calories = cumulative((s.activeEnergyIntervals ?? []).sorted { $0.start < $1.start }
            .map { ($0.start, $0.end, $0.kilocalories) })

        // Les étapes courues ne valent que pour ce programme exact.
        let guided = s.guided.flatMap { $0.steps == blocks ? $0 : nil }
        let laps = Dictionary((guided?.laps ?? []).map { ($0.step, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [Row] = []
        var cursor = s.startDate
        var issue: String?
        for (index, block) in blocks.enumerated() {
            try Task.checkCancellation()
            var end: Date?
            let lap = laps[index]
            if guided != nil {
                guard let lap else { issue = tr("Programme quitté avant cette étape."); break }
                if lap.end - lap.start < 0.5 { continue }
            }
            let manual = lap.map { $0.end - $0.start } ?? manualDurations[index]
            if block.goal == .time || manual != nil {
                var remaining = manual ?? block.value
                for (a, b) in SplitCalculator.active_intervals(start: cursor, end: s.endDate, pauses: s.pauses) {
                    if b.timeIntervalSince(a) >= remaining {
                        end = a.addingTimeInterval(remaining)
                        break
                    }
                    remaining -= b.timeIntervalSince(a)
                }
            } else {
                let series: [MetricSample]
                switch block.goal {
                case .meters: series = distances
                case .ascent: series = climbs
                case .calories: series = calories
                default: series = []
                }
                if let baseline = interpolated(series, at: cursor) {
                    let target = baseline + block.value
                    let i = boundary(series) { $0.value >= target }
                    if i > 0 && i < series.count {
                        let a = series[i - 1], b = series[i]
                        let span = b.timestamp.timeIntervalSince(a.timestamp)
                        if span <= 60 && b.value > a.value {
                            end = a.timestamp.addingTimeInterval(span * (target - a.value) / (b.value - a.value))
                        }
                    }
                }
            }

            guard let end, end > cursor, end <= s.endDate else {
                issue = block.goal == .open ? tr("Indique la durée de l’étape manuelle pour poursuivre.")
                  : tr("Étape non terminée ou mesures insuffisantes pour la délimiter.")
                break
            }
            let seconds = RunningMath.active_duration(start: cursor, end: end, pauses: s.pauses)
            guard seconds > 0 else { issue = tr("Durée active insuffisante."); break }
            let distance = interpolated(distances, at: cursor).flatMap { start in
                interpolated(distances, at: end).map { $0 - start }
            }

            func covered(_ samples: [MetricSample], _ from: Date, _ to: Date) -> Double? {
                let lower = max(0, boundary(samples) { $0.timestamp >= from } - 1)
                let upper = min(samples.count, boundary(samples) { $0.timestamp >= to } + 1)
                let stats = RunningMath.covered_statistics(samples: Array(samples[lower..<upper]),
                    start: from, end: to, pauses: s.pauses)
                return stats.coveredSeconds >= 0.8 * RunningMath.active_duration(start: from, end: to, pauses: s.pauses)
                    ? stats.mean : nil
            }

            let heart = covered(rates, cursor, end)
            var change: Double?
            if block.role.recovery && seconds >= 30,
               let a = covered(rates, cursor, cursor.addingTimeInterval(10)),
               let b = covered(rates, end.addingTimeInterval(-10), end) {
                change = b - a
            }
            let actual: Double?
            switch block.target {
            case .none: actual = nil
            case .heart, .heartZone: actual = heart
            case .watts, .powerZone: actual = covered(power, cursor, end)
            case .cadence: actual = covered(cadence, cursor, end)
            case .pace: actual = distance.flatMap { RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: $0) }
            case .speed: actual = distance.flatMap { RunningMath.speed_kmh(distance_meters: $0, seconds: seconds) }
            }
            let inRange = actual.flatMap { value in block.range(zones, at: 0.5).map { $0.contains(value) } }
            rows.append(Row(id: index, block: block, seconds: seconds, meters: distance, heartRate: heart,
                            heartChange: change, targetMean: actual, inRange: inRange,
                            targetShare: lap.flatMap { $0.measuredSeconds > 0 ? $0.targetSeconds / $0.measuredSeconds : nil },
                            isCut: lap?.isCut ?? false))
            cursor = end
        }
        return Self(rows: rows, plannedCount: blocks.count, drift: drift?.heartRateDriftPercent, interruptedReason: issue)
    }

    private static func cumulative(_ intervals: [(Date, Date, Double)]) -> [MetricSample] {
        var result: [MetricSample] = []
        var value = 0.0
        for (start, end, amount) in intervals {
            guard end > start, amount >= 0, amount.isFinite else { break }
            if let last = result.last, last.timestamp != start { break }
            if result.isEmpty { result.append(.init(timestamp: start, value: 0)) }
            value += amount
            result.append(.init(timestamp: end, value: value))
        }
        return result
    }

    private static func boundary(_ samples: [MetricSample], _ predicate: (MetricSample) -> Bool) -> Int {
        var lo = 0, hi = samples.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if predicate(samples[mid]) { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }

    private static func interpolated(_ samples: [MetricSample], at date: Date) -> Double? {
        let i = boundary(samples) { $0.timestamp >= date }
        guard i < samples.count else { return nil }
        let b = samples[i]
        if b.timestamp == date { return b.value }
        guard i > 0 else { return nil }
        let a = samples[i - 1]
        let gap = b.timestamp.timeIntervalSince(a.timestamp)
        guard gap > 0 && gap <= 60 else { return nil }
        return a.value + date.timeIntervalSince(a.timestamp) / gap * (b.value - a.value)
    }

    /// Le programme dérivé est explicitement kilométrique, sans supposer le
    /// contenu des intervalles d'origine à partir d'une simple allure moyenne.
    public static func reuse(_ s: RunningSession) -> TrainingProgram {
        let name = tr("Reprise du \(s.startDate.text(date: .numeric, time: .omitted))")
        if s.isStrength { return TrainingProgram(name: name, reusing: s.strength ?? StrengthLog()) }
        let splits = SplitCalculator.compute_kilometer_splits(.init(startDate: s.startDate, endDate: s.endDate,
            pauses: s.pauses, distanceSamples: DistanceSeriesResolver.resolve(s).samples,
            stepCountSamples: [], heartRateSamples: [], cadenceSamples: [], powerSamples: [], gpsPoints: [],
            totalDistanceMeters: s.distanceMeters, activeDuration: s.activeDuration))
        var blocks = splits.compactMap { split -> TrainingBlock? in
            guard let pace = split.paceSecPerKm, (65...3595).contains(pace), split.distanceM >= 1 else { return nil }
            return TrainingBlock(.free, .meters, split.distanceM.rounded(), target: .pace,
                                 lower: pace.rounded() - 5, upper: pace.rounded() + 5)
        }
        let activity = WorkoutSport(session: s) ?? .run
        if blocks.isEmpty || blocks.count != splits.count || blocks.count > 250 {
            blocks = [s.distanceMeters >= 1 ? TrainingBlock(.free, .meters, s.distanceMeters.rounded())
                : TrainingBlock(.free, .time, max(1, s.activeDuration.rounded()))]
        }
        let pace = s.avgPaceSecPerKm ?? 360
        return TrainingProgram(name: name,
            blocks: blocks, easyPace: (60...3600).contains(pace) ? pace.rounded() : 360, activity: activity)
    }
}
