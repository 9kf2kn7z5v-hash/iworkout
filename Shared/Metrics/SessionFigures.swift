import Foundation

/// Courbes et distributions d'une séance, préparées une seule fois hors de l'interface.
/// Les vues n'ont plus qu'à dessiner : aucune série n'est reparcourue pendant un geste.
public struct SessionFigures: Sendable {
    public enum Curve: String, CaseIterable, Sendable {
        case heart, power, pace, speed, elevation, cadence, stride, oscillation, contact
    }

    /// Une métrique sur ses deux axes. Statistiques calculées avant décimation.
    public struct Plot: Sendable {
        /// Change à chaque préparation : évite de comparer les points pour savoir s'il faut redessiner.
        public let id = UUID()
        public let time: [MetricChartSegment]
        public let distance: [MetricChartSegment]
        public let stats: ChartSeriesStats?

        public var isEmpty: Bool { time.isEmpty }
        public func segments(_ axis: MetricChartAxis) -> [MetricChartSegment] { axis == .time ? time : distance }
    }

    /// Point d'une distribution lissée.
    public struct Density: Identifiable, Sendable {
        public let x: Double
        public let weight: Double
        public var id: Double { x }
    }

    public struct Energy: Identifiable, Sendable {
        public let id: Int
        public let date: Date
        public let value: Double
        /// Change après une interruption : la courbe n'est pas reliée.
        public let block: Int
    }

    public struct HeartEnergy: Identifiable, Sendable {
        public let id: Int
        public let heart: Double
        public let rate: Double
    }

    public let data: SessionChartData
    public let plots: [Curve: Plot]
    /// Relief placé sous les autres courbes.
    public let relief: [MetricChartPoint]
    public let paceSource: PaceSpeedSeries.Source
    public let speedSource: PaceSpeedSeries.Source
    public let geometry: RouteGeometry?
    /// Distance plate de même coût énergétique, base de l'allure équivalente. Nil sans altitude exploitable.
    public let equivalentMeters: Double?
    /// Distance équivalente à plat au sens du kilomètre-effort (distance + D+ × 10).
    public let effortMeters: Double?
    public let halves: RunningMath.DistanceHalves?
    public let heartDensity: [Density]
    /// Précision horizontale des positions (m).
    public let accuracyDensity: [Density]
    public let accuracyMedian: Double?
    public let accuracyCount: Int
    public let energyRate: [Energy]
    public let energyTotal: [Energy]
    public let energyPeak: Double?
    public let energyByHeart: [HeartEnergy]
    public let powerBins: [PowerProfile.Bin]
    public let powerEfforts: [PowerProfile.Effort]

    public var axis: MetricChartAxis { data.hasDistanceSamples ? .distance : .time }
    public func total(_ axis: MetricChartAxis) -> Double { axis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds }
    public subscript(_ curve: Curve) -> Plot { plots[curve] ?? Plot(time: [], distance: [], stats: nil) }

    public init(_ session: RunningSession) {
        let distance = DistanceSeriesResolver.resolve(session).samples
        let data = SessionChartData.build(session: session, distanceSeries: distance)
        self.data = data
        let start = session.startDate
        let pauses = Self.pauses(session)
        let lookup = KMLookup(series: distance)
        func plot(_ points: [MetricChartPoint], _ stats: ChartSeriesStats?) -> Plot {
            let time = MetricChartSeries.segments(points, axis: .time, pauses: pauses)
            guard data.hasDistanceSamples else { return Plot(time: time, distance: [], stats: stats) }
            // Les ruptures temporelles restent des ruptures sur l'axe des distances.
            let distance = time.flatMap { MetricChartSeries.segments($0.points, axis: .distance) }
                .enumerated().map { MetricChartSegment(id: $0.offset, points: $0.element.points) }
            return Plot(time: time, distance: distance, stats: stats)
        }
        func plot(_ points: [ChartSeriesPoint], _ stats: ChartSeriesStats?, factor: Double = 1) -> Plot {
            plot(MetricChartSeries.prepare(points.map {
                ChartSeriesPoint(id: $0.id, timestamp: $0.timestamp, km: lookup.km(at: $0.timestamp), value: $0.value * factor)
            }, sessionStart: start), stats.map { ChartSeriesStats(min: $0.min * factor, mean: $0.mean * factor, max: $0.max * factor) })
        }
        let pace = PaceSpeedSeries.resolve(session: session, metric: .pace, kmLookup: lookup, sessionStart: start)
        let speed = PaceSpeedSeries.resolve(session: session, metric: .speed, kmLookup: lookup, sessionStart: start)
        paceSource = pace.source
        speedSource = speed.source
        let elevation = plot(data.elevationPoints, data.elevationStats)
        plots = [
            .heart: plot(data.heartRatePoints, data.heartRateStats),
            .power: plot(data.powerPoints, data.powerStats),
            .pace: plot(pace.points, pace.stats),
            .speed: plot(speed.points, speed.stats),
            .elevation: elevation,
            .cadence: plot(data.cadencePoints, data.cadenceStats),
            .stride: plot(data.strideLengthPoints, data.strideLengthStats, factor: 100),
            .oscillation: plot(data.verticalOscillationCmPoints, data.verticalOscillationCmStats),
            .contact: plot(data.groundContactMsPoints, data.groundContactMsStats)
        ]
        relief = elevation.time.flatMap(\.points)
        geometry = RouteGeometry(points: session.gpsPoints, activityTypeName: session.activityTypeName)
        equivalentMeters = GradeAdjustment.equivalent_meters(session)
        effortMeters = GradeAdjustment.effort_meters(session)
        halves = RunningMath.distance_halves(session: session, samples: distance)
        heartDensity = Self.heart_density(session.heartRateSamples)
        let accuracies = session.gpsPoints.map(\.horizontalAccuracy).filter { $0.isFinite && $0 > 0 }
        accuracyDensity = Self.accuracy_density(accuracies)
        accuracyMedian = RunningMath.median(accuracies)
        accuracyCount = accuracies.count
        let intervals = (session.activeEnergyIntervals ?? []).filter {
            $0.kilocalories.isFinite && $0.kilocalories >= 0 && $0.end >= $0.start
        }.sorted { $0.start < $1.start }
        (energyRate, energyTotal) = Self.energy(intervals)
        energyPeak = energyRate.map(\.value).max()
        energyByHeart = Self.energy_by_heart(intervals, heart: session.heartRateSamples)
        powerBins = PowerProfile.distribution(session.powerSamples, start: start, end: session.endDate, pauses: session.pauses)
        powerEfforts = PowerProfile.best_efforts(session.powerSamples, start: start, end: session.endDate, pauses: session.pauses,
                                                 durations: [1, 15, 60, 300, 600, 1200, 1800, 2700, 3600, 5400])
    }

    static func pauses(_ session: RunningSession) -> [ClosedRange<Double>] {
        session.pauses.compactMap { pause in
            let start = max(0, pause.start.timeIntervalSince(session.startDate))
            let end = min(session.endDate.timeIntervalSince(session.startDate), pause.end.timeIntervalSince(session.startDate))
            return end > start ? start...end : nil
        }
    }

    /// Répartition des battements, lissée sur ± 3 bpm.
    static func heart_density(_ samples: [MetricSample]) -> [Density] {
        var counts: [Int: Double] = [:]
        for sample in samples where sample.value.isFinite && (30...240).contains(sample.value) {
            counts[Int(sample.value.rounded()), default: 0] += 1
        }
        guard let low = counts.keys.min(), let high = counts.keys.max() else { return [] }
        return (max(30, low - 8)...min(240, high + 8)).map { bpm in
            Density(x: Double(bpm), weight: counts.reduce(0) { sum, entry in
                let gap = Double(bpm - entry.key) / 3
                return sum + entry.value * exp(-0.5 * gap * gap)
            })
        }
    }

    /// Répartition de la précision GPS. Les valeurs sont regroupées avant lissage : le coût
    /// ne dépend plus du nombre de positions.
    static func accuracy_density(_ values: [Double]) -> [Density] {
        guard let low = values.min(), let high = values.max() else { return [] }
        let bandwidth = max(0.1, (high - low) / max(4, pow(Double(values.count), 0.2) * 2))
        let step = max(bandwidth / 8, 0.01)
        var counts: [Int: Double] = [:]
        for value in values { counts[Int((value / step).rounded()), default: 0] += 1 }
        let start = max(0, low - 3 * bandwidth), end = high + 3 * bandwidth
        let scale = Double(values.count) * bandwidth * sqrt(2 * .pi)
        return (0...80).map { index in
            let x = start + (end - start) * Double(index) / 80
            let sum = counts.reduce(0.0) { partial, entry in
                let gap = (x - Double(entry.key) * step) / bandwidth
                return partial + entry.value * exp(-0.5 * gap * gap)
            }
            return Density(x: x, weight: sum / scale)
        }
    }

    /// Dépense par minute et dépense cumulée, regroupées en 240 points au plus. Une
    /// interruption de plus de 10 s coupe la courbe ; aucune valeur n'est prolongée.
    static func energy(_ intervals: [EnergyInterval], limit: Int = 240) -> (rate: [Energy], total: [Energy]) {
        guard let first = intervals.first, let last = intervals.map(\.end).max() else { return ([], []) }
        let span = max(10, last.timeIntervalSince(first.start) / Double(limit))
        var rate: [Energy] = [], total: [Energy] = []
        var sum = 0.0, block = 0
        var from = first.start, seconds = 0.0, kilocalories = 0.0, end = first.start
        func close() {
            guard seconds > 0 else { return }
            rate.append(Energy(id: rate.count, date: from.addingTimeInterval(end.timeIntervalSince(from) / 2), value: kilocalories * 60 / seconds, block: block))
            total.append(Energy(id: total.count, date: end, value: sum, block: block))
        }
        for interval in intervals {
            let duration = interval.end.timeIntervalSince(interval.start)
            if interval.start.timeIntervalSince(end) > 10 {
                close()
                if seconds > 0 { block += 1 }
                (from, seconds, kilocalories) = (interval.start, 0, 0)
            } else if seconds > 0, interval.end.timeIntervalSince(from) > span {
                close()
                (from, seconds, kilocalories) = (interval.start, 0, 0)
            }
            if seconds == 0, total.last?.block != block {
                total.append(Energy(id: total.count, date: interval.start, value: sum, block: block))
            }
            seconds += max(0, duration)
            kilocalories += interval.kilocalories
            sum += interval.kilocalories
            end = max(end, interval.end)
        }
        close()
        return (rate, total)
    }

    /// Dépense et fréquence cardiaque mesurées au même moment (15 s au plus d'écart).
    static func energy_by_heart(_ intervals: [EnergyInterval], heart: [MetricSample], limit: Int = 500) -> [HeartEnergy] {
        let pulse = heart.filter { $0.value.isFinite && $0.value > 0 }.sorted { $0.timestamp < $1.timestamp }
        guard !pulse.isEmpty else { return [] }
        var pairs: [(Double, Double)] = []
        var index = 0
        for interval in intervals {
            let duration = interval.end.timeIntervalSince(interval.start)
            guard duration > 0 else { continue }
            let middle = interval.start.addingTimeInterval(duration / 2)
            while index + 1 < pulse.count,
                  abs(pulse[index + 1].timestamp.timeIntervalSince(middle)) < abs(pulse[index].timestamp.timeIntervalSince(middle)) {
                index += 1
            }
            guard abs(pulse[index].timestamp.timeIntervalSince(middle)) <= 15 else { continue }
            pairs.append((pulse[index].value, interval.kilocalories * 60 / duration))
        }
        return TrackSimplifier.thinned(pairs, count: limit).enumerated().map { HeartEnergy(id: $0.offset, heart: $0.element.0, rate: $0.element.1) }
    }
}
