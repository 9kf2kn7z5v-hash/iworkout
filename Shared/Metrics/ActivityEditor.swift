import Foundation

/// A virtual edit list. The original sessions remain in their own store.
/// Spans retain their source times, even when the edited timeline is compacted.
public struct ActivityEdit: Codable, Sendable, Identifiable {
    public struct Span: Codable, Sendable {
        public let source: UUID
        public let originalStart: Date
        public let originalEnd: Date
        public let outputStart: Date
        public var outputEnd: Date { outputStart.addingTimeInterval(originalEnd.timeIntervalSince(originalStart)) }
    }

    public var session: RunningSession
    public var spans: [Span]
    public var notes: [String]
    public var id: UUID { session.id }
    public var removedOverlap: TimeInterval = 0
    public var trackBreaks: Set<Date>?
    public var parentID: UUID?

    /// A cut, privacy mask or bad GPS fix must not create a straight connector.
    public var tracks: [[GPSSample]] {
        let speed = GPSMath.display_speed_limit(activityTypeName: session.activityTypeName)
        return spans.flatMap { span in
            let points = session.gpsPoints.timeSlice(span.outputStart, span.outputEnd,
                                                    closed: span.outputEnd == session.endDate, date: \.timestamp)
            guard let trackBreaks, !trackBreaks.isEmpty else { return GPSMath.display_segments(Array(points), maxSpeed: speed) }
            var output: [[GPSSample]] = []
            var run: [GPSSample] = []
            for point in points {
                if trackBreaks.contains(point.timestamp), !run.isEmpty {
                    output += GPSMath.display_segments(run, maxSpeed: speed)
                    run = []
                }
                run.append(point)
            }
            output += GPSMath.display_segments(run, maxSpeed: speed)
            return output
        }
    }

    public func gpx() -> String {
        var segments = tracks
        var route = session
        route.gpsPoints = segments.first ?? []
        let name = route.name ?? route.activityTypeName
        var gpx = SessionExporters.gpx_string(session: route, name: name)
        guard !segments.isEmpty else { return gpx }
        segments.removeFirst()
        var parts = ""
        for points in segments {
            route.gpsPoints = points
            let xml = SessionExporters.gpx_string(session: route, name: name)
            if let begin = xml.range(of: "    <trkseg>"), let end = xml.range(of: "    </trkseg>") {
                parts += String(xml[begin.lowerBound..<end.upperBound]) + "\n"
            }
        }
        if let position = gpx.range(of: "  </trk>")?.lowerBound { gpx.insert(contentsOf: parts, at: position) }
        return gpx
    }
}

private extension Array {
    func timeSlice(_ start: Date, _ end: Date, closed: Bool, date: KeyPath<Element, Date>) -> ArraySlice<Element> {
        func boundary(_ when: Date, after: Bool) -> Int {
            var low = 0, high = count
            while low < high {
                let mid = low + (high - low) / 2
                let t = self[mid][keyPath: date]
                if t < when || (after && t == when) { low = mid + 1 } else { high = mid }
            }
            return low
        }
        return self[boundary(start, after: false)..<boundary(end, after: closed)]
    }
}

/// Cumulative distances and steps can be interpolated at the two cut points.
/// Instantaneous sensor values, including heart rate, are never interpolated.
public struct EditDistanceAxis: Sendable {
    public let samples: [MetricSample]
    public var total: Double { samples.last?.value ?? 0 }

    public init(session: RunningSession) {
        self.init(samples: DistanceSeriesResolver.resolve(session).samples, start: session.startDate, end: session.endDate)
    }

    fileprivate init(samples: [MetricSample], start: Date, end: Date) {
        var points = SessionRecords.normalized_distance_series(samples).filter { $0.timestamp >= start && $0.timestamp <= end }
        if let first = points.first, first.timestamp > start {
            points.insert(MetricSample(timestamp: start, value: 0), at: 0)
        }
        self.samples = points
    }

    public func date(at meters: Double) -> Date? {
        guard meters.isFinite, meters >= 0, meters <= total, let first = samples.first else { return nil }
        if meters <= first.value { return first.timestamp }
        var lower = 0, upper = samples.count - 1
        while upper - lower > 1 {
            let mid = (lower + upper) / 2
            if samples[mid].value < meters { lower = mid } else { upper = mid }
        }
        let a = samples[lower], b = samples[upper]
        guard a.value < b.value else { return nil }
        return a.timestamp.addingTimeInterval(b.timestamp.timeIntervalSince(a.timestamp) * ((meters - a.value) / (b.value - a.value)))
    }

    public func meters(at date: Date) -> Double? {
        guard let a = samples.first, let b = samples.last else { return nil }
        if date <= a.timestamp { return a.value }
        if date >= b.timestamp { return b.value }
        var lower = 0, upper = samples.count - 1
        while upper - lower > 1 {
            let mid = (lower + upper) / 2
            if samples[mid].timestamp < date { lower = mid } else { upper = mid }
        }
        let left = samples[lower], right = samples[upper]
        let t = date.timeIntervalSince(left.timestamp) / right.timestamp.timeIntervalSince(left.timestamp)
        return left.value + t * (right.value - left.value)
    }

    /// Portion continue la plus rapide sur une distance donnée, temps d'arrêt compris comme
    /// dans un chronométrage officiel. Nil si la séance est plus courte.
    public func fastest(_ meters: Double) -> PauseInterval? {
        guard meters.isFinite, meters > 0, meters <= total, let first = samples.first else { return nil }
        var best: PauseInterval?
        func consider(_ low: Double) {
            guard low >= first.value - 0.001, low + meters <= total + 0.001,
                  let a = date(at: max(first.value, low)), let b = date(at: min(total, low + meters)), b > a else { return }
            if best.map({ b.timeIntervalSince(a) < $0.duration }) ?? true { best = .init(start: a, end: b) }
        }
        for sample in samples {
            consider(sample.value)
            consider(sample.value - meters)
        }
        return best
    }

    fileprivate func append(span: ActivityEdit.Span, to series: inout [MetricSample], base: Double) -> Double? {
        let start = span.originalStart, end = span.originalEnd
        guard samples.count >= 2, let low = meters(at: start), let high = meters(at: end) else { return nil }
        if series.last?.timestamp != span.outputStart { series.append(.init(timestamp: span.outputStart, value: base)) }
        for item in samples.timeSlice(start, end, closed: false, date: \.timestamp) where item.timestamp > start {
            let t = span.outputStart.addingTimeInterval(item.timestamp.timeIntervalSince(start))
            series.append(.init(timestamp: t, value: base + item.value - low))
        }
        series.append(.init(timestamp: span.outputEnd, value: base + high - low))
        return high - low
    }
}

public enum ActivityEditor {
    public enum Failure: LocalizedError {
        case empty, missingDistance, invalidDistance, invalidSelection, duplicate, differentSport, overlap, missingDuration
        public var errorDescription: String? {
            switch self {
            case .empty: tr("La sélection ne conserve aucune durée exploitable.")
            case .missingDistance: tr("La série de distance ou le GPS ne couvre pas assez la séance pour la découper. La copie intégrale reste possible.")
            case .invalidDistance: tr("Indique une distance strictement positive pour une seule séance.")
            case .invalidSelection: tr("Place les deux bornes dans la séance, dans l’ordre chronologique.")
            case .duplicate: tr("La même activité est sélectionnée plusieurs fois.")
            case .differentSport: tr("Sélectionne des activités du même sport pour fusionner leurs mesures.")
            case .overlap: tr("Une activité est entièrement incluse dans une autre. Retire le doublon.")
            case .missingDuration: tr("Les pauses ne sont pas horodatées. Impossible de répartir fidèlement le temps actif sur une partie de la séance.")
            }
        }
    }

    public enum Operation: Sendable {
        case copy
        case keep(PauseInterval)
        case remove([PauseInterval])
        case split([Date])
        case merge([RunningSession], preserveGaps: Bool)
    }

    public struct Adjustments: Sendable {
        public var distance: Double?
        public var privacyRadius: Double = 0
        public var privacyCenter: GPSSample?
        public var hideAllLocations = false
        public var altitudeOffset: Double = 0
        public var filterGPS = false
        public init() {}
    }

    /// Missing intervals are not evidence of a stop. A signal gap of >15 s breaks detection.
    public static func stops(_ session: RunningSession, thresholdMs: Double, minimum: TimeInterval) -> [PauseInterval] {
        let samples = DistanceSeriesResolver.resolve(session).samples
        var stops = session.pauses
        var start: Date?
        func finish(_ end: Date) {
            if let start, end.timeIntervalSince(start) >= minimum { stops.append(.init(start: start, end: end)) }
            start = nil
        }
        for (a, b) in zip(samples, samples.dropFirst()) {
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            if dt > 0, dt <= 15, b.value - a.value <= dt * thresholdMs {
                if start == nil { start = a.timestamp }
            } else { finish(a.timestamp) }
        }
        if let end = samples.last?.timestamp { finish(end) }
        return union(stops, within: session)
    }

    private static func union(_ ranges: [PauseInterval], within session: RunningSession) -> [PauseInterval] {
        var result: [PauseInterval] = []
        for interval in ranges.sorted(by: { $0.start < $1.start }) {
            let a = max(session.startDate, interval.start), b = min(session.endDate, interval.end)
            guard b > a else { continue }
            if let last = result.last, last.end >= a {
                result[result.count - 1] = .init(start: last.start, end: max(last.end, b))
            } else { result.append(.init(start: a, end: b)) }
        }
        return result
    }

    public static func apply(_ operation: Operation, to source: RunningSession,
                             adjustments: Adjustments = .init(), parent: ActivityEdit? = nil) throws -> [ActivityEdit] {
        let start = source.startDate, end = source.endDate
        guard end > start else { throw Failure.empty }
        func span(_ a: Date, _ b: Date, _ output: Date) -> ActivityEdit.Span {
            .init(source: source.id, originalStart: a, originalEnd: b, outputStart: output)
        }
        var groups: [[ActivityEdit.Span]] = []
        var sources = [source]
        var overlap: TimeInterval = 0
        switch operation {
        case .copy:
            groups = [[span(start, end, start)]]
        case .keep(let selection):
            guard start <= selection.start, end >= selection.end, selection.duration > 0 else { throw Failure.invalidSelection }
            groups = [[span(selection.start, selection.end, selection.start)]]
        case .remove(let ranges):
            let cuts = union(ranges, within: source)
            guard !cuts.isEmpty else { throw Failure.invalidSelection }
            var cursor = start
            var spans: [ActivityEdit.Span] = []
            for range in cuts {
                if range.start > cursor { spans.append(span(cursor, range.start, spans.last?.outputEnd ?? cursor)) }
                cursor = range.end
            }
            if cursor < end { spans.append(span(cursor, end, spans.last?.outputEnd ?? cursor)) }
            groups = [spans]
        case .split(let dates):
            let cuts = Set(dates).sorted()
            guard !cuts.isEmpty, cuts.allSatisfy({ $0 > start && $0 < end }) else { throw Failure.invalidSelection }
            groups = zip([start] + cuts, cuts + [end]).map { [span($0.0, $0.1, $0.0)] }
        case .merge(let others, let preserveGaps):
            guard !others.isEmpty else { throw Failure.empty }
            sources += others
            sources.sort { $0.startDate == $1.startDate ? $0.endDate < $1.endDate : $0.startDate < $1.startDate }
            var ids = Set<UUID>()
            var spans: [ActivityEdit.Span] = []
            for s in sources {
                guard ids.insert(s.id).inserted else { throw Failure.duplicate }
                if let uuid = s.healthKitUUID.flatMap(UUID.init(uuidString:)), uuid != s.id, !ids.insert(uuid).inserted {
                    throw Failure.duplicate
                }
                guard s.activityTypeName.localizedCaseInsensitiveCompare(source.activityTypeName) == .orderedSame else { throw Failure.differentSport }
                let a = max(s.startDate, spans.last?.originalEnd ?? s.startDate)
                guard a < s.endDate else { throw Failure.overlap }
                overlap += a.timeIntervalSince(s.startDate)
                spans.append(.init(source: s.id, originalStart: a, originalEnd: s.endDate,
                                   outputStart: preserveGaps ? a : (spans.last?.outputEnd ?? a)))
            }
            groups = [spans]
        }
        guard !groups.isEmpty else { throw Failure.empty }
        if let distance = adjustments.distance, !distance.isFinite || distance <= 0 || groups.count != 1 { throw Failure.invalidDistance }
        let prepared = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, Input($0)) })
        return try groups.map { spans in
            try Task.checkCancellation()
            var edit = try render(spans, prepared, source: source)
            edit.removedOverlap = overlap
            if overlap > 0 { edit.notes.append("Chevauchement retiré de la séance la plus récente · " + Formatters.duration_string(seconds: overlap)) }
            if let parent, parent.id == source.id {
                // Keep the original time references and masking boundaries of earlier edits.
                edit.parentID = parent.id
                var seen = Set<String>()
                edit.notes = (parent.notes + edit.notes).filter { seen.insert($0).inserted }
                var inherited: [ActivityEdit.Span] = []
                var breaks = Set<Date>()
                for current in spans {
                    guard current.source == parent.id else { inherited.append(current); continue }
                    let shift = current.outputStart.timeIntervalSince(current.originalStart)
                    for t in parent.trackBreaks ?? [] where t >= current.originalStart && t <= current.originalEnd {
                        breaks.insert(t.addingTimeInterval(shift))
                    }
                    for prior in parent.spans {
                        let a = max(current.originalStart, prior.outputStart)
                        let b = min(current.originalEnd, prior.outputEnd)
                        guard b > a else { continue }
                        let undo = prior.originalStart.timeIntervalSince(prior.outputStart)
                        inherited.append(.init(source: prior.source, originalStart: a.addingTimeInterval(undo),
                                               originalEnd: b.addingTimeInterval(undo), outputStart: a.addingTimeInterval(shift)))
                    }
                }
                edit.spans = inherited
                edit.trackBreaks = breaks
            }
            try correct(&edit, adjustments)
            return edit
        }
    }

    private struct Input {
        let session: RunningSession
        let distance: EditDistanceAxis
        let steps: EditDistanceAxis

        init(_ raw: RunningSession) {
            var s = raw
            s.gpsPoints = TrackSeries.normalized_points(raw.gpsPoints)
            for key in series {
                s[keyPath: key] = raw[keyPath: key].filter { $0.value.isFinite }.sorted { $0.timestamp < $1.timestamp }
            }
            session = s
            distance = EditDistanceAxis(session: s)
            steps = EditDistanceAxis(samples: s.stepCountSamples, start: s.startDate, end: s.endDate)
        }
    }

    private static var series: [WritableKeyPath<RunningSession, [MetricSample]>] {
        [\.heartRateSamples, \.powerSamples, \.cadenceSamples, \.strideLengthSamples, \.groundContactTimeMsSamples,
         \.verticalOscillationCmSamples, \.runningSpeedSamples, \.paceSamples]
    }

    private static func render(_ spans: [ActivityEdit.Span], _ sources: [UUID: Input], source: RunningSession) throws -> ActivityEdit {
        guard let first = spans.first, let last = spans.last, first.outputStart < last.outputEnd else { throw Failure.empty }
        var result = RunningSession(id: UUID(), startDate: first.outputStart, endDate: last.outputEnd, sourceDevice: "Copie locale")
        result.dataSource = "iworkout-edit"
        result.activityTypeName = source.activityTypeName
        result.locationTypeName = source.locationTypeName
        result.name = source.name
        result.comment = source.comment
        result.intent = source.intent
        result.heartRateZones = source.heartRateZones
        result.vo2maxAtDate = source.vo2maxAtDate.flatMap { $0.sampleDate <= last.outputEnd ? $0 : nil }
        var notes: [String] = []
        var steps = 0.0, activeEnergy = 0.0, totalEnergy = 0.0
        var stepsComplete = true, distanceComplete = true, activeComplete = true, totalComplete = true
        var intervals: [EnergyInterval] = []
        var cursor = first.outputStart
        var allWhole = true
        for (index, span) in spans.enumerated() {
            try Task.checkCancellation()
            guard let input = sources[span.source] else { throw Failure.empty }
            let s = input.session, start = span.originalStart, end = span.originalEnd
            let whole = start == s.startDate && end == s.endDate
            allWhole = allWhole && whole
            let offset = span.outputStart.timeIntervalSince(start)
            if span.outputStart > cursor {
                result.pauses.append(.init(start: cursor, end: span.outputStart))
                result.gpsGaps.append(span.outputStart.timeIntervalSince(cursor))
            }
            cursor = span.outputEnd
            if offset != 0, !notes.contains("Chronologie raccourcie. Les horaires après une coupe sont décalés.") {
                notes.append("Chronologie raccourcie. Les horaires après une coupe sont décalés.")
            }
            if !whole, abs(s.activeDuration - RunningMath.active_duration(start: s.startDate, end: s.endDate, pauses: s.pauses)) > 2 {
                throw Failure.missingDuration
            }
            result.activeDuration += whole ? s.activeDuration : RunningMath.active_duration(start: start, end: end, pauses: s.pauses)
            for pause in s.pauses {
                let a = max(start, pause.start), b = min(end, pause.end)
                if a < b { result.pauses.append(.init(start: a.addingTimeInterval(offset), end: b.addingTimeInterval(offset))) }
            }
            let closed = end == s.endDate && (index == spans.count - 1 || span.outputEnd < spans[index + 1].outputStart)
            for key in series {
                let slice = s[keyPath: key].timeSlice(start, end, closed: closed, date: \.timestamp)
                result[keyPath: key].append(contentsOf: slice.map { .init(timestamp: $0.timestamp.addingTimeInterval(offset), value: $0.value) })
            }
            for point in s.gpsPoints.timeSlice(start, end, closed: closed, date: \.timestamp) {
                result.gpsPoints.append(point.moved(offset: offset))
            }
            if let log = s.strength?.slice(start, end, offset: offset, whole: whole), !log.isEmpty {
                result.strength = result.strength?.joined(log) ?? log
            }
            result.weather += s.weather.filter { offset == 0 && (whole || ($0.observedAt >= start && $0.observedAt < end)) }
            let distanceIndex = result.distanceSamples.count
            let meters = input.distance.append(span: span, to: &result.distanceSamples, base: result.distanceMeters)
            if whole {
                let declared = s.distanceMeters > 0 ? s.distanceMeters : (meters ?? 0)
                if let meters, meters > 0, abs(declared - meters) <= declared * 0.05 {
                    if abs(declared - meters) > 0.001 {
                        for i in distanceIndex..<result.distanceSamples.count {
                            let old = result.distanceSamples[i]
                            let normalized = result.distanceMeters + (old.value - result.distanceMeters) * declared / meters
                            result.distanceSamples[i] = .init(timestamp: old.timestamp, value: normalized)
                        }
                        if spans.count > 1 { notes.append("Série de distance ajustée au total déclaré pour la portion \(index + 1).") }
                    }
                } else { distanceComplete = false }
                result.distanceMeters += declared
            } else {
                guard let meters,
                      s.distanceMeters <= 0 || input.distance.total >= 0.95 * s.distanceMeters,
                      let final = input.distance.samples.last, end.timeIntervalSince(final.timestamp) <= 120 else { throw Failure.missingDistance }
                result.distanceMeters += meters
            }
            if let count = input.steps.append(span: span, to: &result.stepCountSamples, base: steps) {
                steps += count
            } else { stepsComplete = false }
            if let kcal = s.totalEnergyKcal, whole { totalEnergy += kcal } else { totalComplete = false }
            var measured = 0.0
            var observed = false
            for energy in s.activeEnergyIntervals ?? [] {
                let a = max(start, energy.start), b = min(end, energy.end)
                guard b > a else { continue }
                let fraction = b.timeIntervalSince(a) / energy.end.timeIntervalSince(energy.start)
                let kcal = energy.kilocalories * fraction
                measured += kcal
                observed = true
                intervals.append(.init(start: a.addingTimeInterval(offset), end: b.addingTimeInterval(offset), kilocalories: kcal))
            }
            if let kcal = s.activeEnergyKcal, whole { activeEnergy += kcal }
            else if observed { activeEnergy += measured }
            else { activeComplete = false }
        }
        if !distanceComplete { result.distanceSamples = [] }
        if !stepsComplete { result.stepCountSamples = [] }
        result.activeEnergyIntervals = intervals.isEmpty ? nil : intervals
        result.activeEnergyKcal = activeComplete ? activeEnergy : nil
        result.totalEnergyKcal = totalComplete ? totalEnergy : nil
        let original = spans.count == 1 && first.originalStart == source.startDate && first.originalEnd == source.endDate
        if original {
            // Preserve aggregate-only data when copying. Never carry the HealthKit UUID or sync identity.
            result.avgHeartRate = source.avgHeartRate
            result.maxHeartRate = source.maxHeartRate
            result.minHeartRate = source.minHeartRate
            result.startHeartRate = source.startHeartRate
            result.endHeartRate = source.endHeartRate
            result.avgPower = source.avgPower
            result.maxPower = source.maxPower
            result.avgCadence = source.avgCadence
            result.minCadence = source.minCadence
            result.maxCadence = source.maxCadence
            result.maxSpeedKmh = source.maxSpeedKmh
            result.totalSteps = source.totalSteps
            result.stepCountSource = source.stepCountSource
            result.avgStepLengthMeters = source.avgStepLengthMeters
            result.zoneSeconds = source.zoneSeconds
            result.hkElevationAscendedMeters = source.hkElevationAscendedMeters
            result.hkElevationDescendedMeters = source.hkElevationDescendedMeters
            result.gpsGaps = source.gpsGaps
            result.rejectedPointCount = source.rejectedPointCount
            result.gpsQuality = source.gpsQuality
            result.deviceInfo = source.deviceInfo
            result.mediaEvents = source.mediaEvents
            result.connectivitySamples = source.connectivitySamples
            result.watchBatteryStart = source.watchBatteryStart
            result.watchBatteryEnd = source.watchBatteryEnd
            result.phoneBatteryStart = source.phoneBatteryStart
            result.phoneBatteryEnd = source.phoneBatteryEnd
            result.distanceSamples = source.distanceSamples
            result.stepCountSamples = source.stepCountSamples
        } else {
            notes.append("Distance et pas interpolés aux coupes. Calories partielles estimées au prorata des intervalles mesurés. Les totaux impossibles à recalculer sont omis.")
            result.totalSteps = stepsComplete ? steps : nil
            let stepSources = Set(sources.values.map { $0.session.stepCountSource })
            result.stepCountSource = stepsComplete ? (stepSources.count == 1 ? source.stepCountSource : .calculated) : nil
            recalculate(&result)
            if allWhole {
                let wholeSessions = spans.compactMap { sources[$0.source]?.session }
                combineAggregates(wholeSessions, into: &result, notes: &notes)
            }
        }
        return .init(session: result, spans: spans, notes: notes)
    }

    private static func combineAggregates(_ sessions: [RunningSession], into result: inout RunningSession, notes: inout [String]) {
        func sum(_ key: KeyPath<RunningSession, Double?>) -> Double? {
            let values = sessions.compactMap { $0[keyPath: key] }
            return values.count == sessions.count ? values.reduce(0, +) : nil
        }
        let duration = result.activeDuration
        func weighted(_ key: KeyPath<RunningSession, Double?>) -> Double? {
            guard duration > 0, sessions.allSatisfy({ $0[keyPath: key] != nil }) else { return nil }
            return sessions.reduce(0) { $0 + ($1[keyPath: key] ?? 0) * $1.activeDuration } / duration
        }
        if let total = sum(\.totalSteps) {
            result.totalSteps = total
            result.avgCadence = CadenceCalculator.average_spm(totalSteps: total, activeSeconds: duration)
        }
        result.hkElevationAscendedMeters = sum(\.hkElevationAscendedMeters)
        result.hkElevationDescendedMeters = sum(\.hkElevationDescendedMeters)
        var estimated: [String] = []
        if sessions.contains(where: { $0.heartRateSamples.isEmpty }), let avg = weighted(\.avgHeartRate) {
            result.avgHeartRate = avg
            estimated.append("FC")
        }
        if sessions.contains(where: { $0.powerSamples.isEmpty }), let avg = weighted(\.avgPower) {
            result.avgPower = avg
            estimated.append("puissance")
        }
        if !estimated.isEmpty {
            notes.append("Moyenne estimée par durée active à partir des résumés · " + estimated.joined(separator: ", "))
        }
        result.maxHeartRate = (sessions.compactMap(\.maxHeartRate) + [result.maxHeartRate].compactMap { $0 }).max()
        result.minHeartRate = (sessions.compactMap(\.minHeartRate) + [result.minHeartRate].compactMap { $0 }).min()
        result.maxPower = (sessions.compactMap(\.maxPower) + [result.maxPower].compactMap { $0 }).max()
        if sessions.allSatisfy({ $0.heartRateZones == result.heartRateZones && !$0.zoneSeconds.isEmpty }) {
            result.zoneSeconds = sessions.reduce(into: [:]) { totals, s in
                for (zone, seconds) in s.zoneSeconds { totals[zone, default: 0] += seconds }
            }
        }
    }

    private static func recalculate(_ s: inout RunningSession) {
        let start = s.startDate, end = s.endDate, pauses = s.pauses
        func mean(_ samples: [MetricSample]) -> Double? {
            RunningMath.covered_statistics(samples: samples, start: start, end: end, pauses: pauses).mean
        }
        let heart = s.heartRateSamples.filter { $0.value > 0 }
        s.avgHeartRate = mean(heart)
        s.maxHeartRate = heart.map(\.value).max()
        s.minHeartRate = heart.map(\.value).min()
        s.startHeartRate = heart.first?.value
        s.endHeartRate = heart.last?.value
        s.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(heart_rate_samples: heart, zones: s.heartRateZones, end: end, start: start, pauses: pauses)
        s.avgPower = mean(s.powerSamples)
        s.maxPower = s.powerSamples.map(\.value).max()
        if !s.stepCountSamples.isEmpty {
            s.cadenceSamples = SampleSeriesMath.cadence_series_windowed(s.stepCountSamples, sessionStart: start, pauses: pauses)
        }
        s.avgCadence = CadenceCalculator.average_spm(totalSteps: s.totalSteps, activeSeconds: s.activeDuration) ?? mean(s.cadenceSamples)
        s.minCadence = s.cadenceSamples.map(\.value).min()
        s.maxCadence = s.cadenceSamples.map(\.value).max()
        s.avgStepLengthMeters = RunningMath.mean(s.strideLengthSamples.map(\.value))
        s.maxSpeedKmh = s.runningSpeedSamples.map(\.value).filter { $0 > 0 }.max().map { $0 * 3.6 }
        if s.distanceSamples.count >= 2 {
            s.paceSamples = TrackSeries.distance_pace_samples(s.distanceSamples, pauses: pauses)
        }
    }

    private static func correct(_ edit: inout ActivityEdit, _ adjustments: Adjustments) throws {
        var s = edit.session
        if let distance = adjustments.distance {
            if s.distanceSamples.isEmpty, edit.spans.count == 1 {
                s.distanceSamples = DistanceSeriesResolver.resolve(s).samples
            }
            let seriesTotal = s.distanceSamples.last?.value ?? 0
            if seriesTotal > 0 {
                s.distanceSamples = s.distanceSamples.map { .init(timestamp: $0.timestamp, value: $0.value * distance / seriesTotal) }
            }
            s.distanceMeters = distance
            s.paceSamples = TrackSeries.distance_pace_samples(s.distanceSamples, pauses: s.pauses)
            edit.notes.append("Distance corrigée manuellement. Les mesures de vitesse du capteur sont conservées.")
        }
        if adjustments.filterGPS {
            let before = s.gpsPoints.count
            let filtered = edit.tracks.flatMap { $0 }
            s.gpsPoints = filtered
            s.rejectedPointCount += before - filtered.count
            s.gpsQuality = nil
            edit.notes.append("\(before - filtered.count) points GPS écartés. La distance enregistrée est conservée.")
        }
        if adjustments.altitudeOffset.isFinite && adjustments.altitudeOffset != 0 {
            s.gpsPoints = s.gpsPoints.map { $0.moved(altitude: adjustments.altitudeOffset) }
            edit.notes.append("Altitude corrigée de \(Formatters.number_string(adjustments.altitudeOffset)) m.")
        }
        if adjustments.privacyRadius > 0 || adjustments.hideAllLocations {
            let centers = [s.gpsPoints.first, s.gpsPoints.last, adjustments.privacyCenter].compactMap { $0 }
            var hidden = false
            var breaks = edit.trackBreaks ?? []
            s.gpsPoints.removeAll { point in
                let mask = adjustments.hideAllLocations || centers.contains { center in
                    RunningMath.haversine_meters(from_lat: point.latitude, from_lon: point.longitude,
                                                  to_lat: center.latitude, to_lon: center.longitude) <= adjustments.privacyRadius
                }
                if !mask && hidden { breaks.insert(point.timestamp) }
                hidden = mask
                return mask
            }
            edit.trackBreaks = breaks
            s.weather = []
            s.gpsQuality = nil
            edit.notes.append("Positions masquées et météo géolocalisée retirée. Vérifie le tracé et tes notes avant tout partage.")
        }
        edit.session = s
    }
}

private extension GPSSample {
    func moved(offset: Double = 0, altitude change: Double = 0) -> GPSSample {
        .init(timestamp: timestamp.addingTimeInterval(offset), latitude: latitude, longitude: longitude,
              altitude: hasValidAltitude ? altitude + change : altitude, horizontalAccuracy: horizontalAccuracy,
              speedMs: speedMs, verticalAccuracy: verticalAccuracy)
    }
}
