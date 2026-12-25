import Foundation
import Testing
import iWorkoutShared

@Suite("Graphiques et unités")
struct ChartAuditTests {
    @Test("Distance clairsemée : conserver les courbes temporelles")
    func sparse_distance_requires_time_axis() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3600)
        let sparse = (0...4).map { MetricSample(timestamp: start.addingTimeInterval(Double($0) * 900), value: Double($0) * 2500) }
        #expect(!SessionChartData.distance_axis_is_usable(sparse, start: start, end: end))
        let dense = (0...60).map { MetricSample(timestamp: start.addingTimeInterval(Double($0) * 60), value: Double($0) * 100) }
        #expect(SessionChartData.distance_axis_is_usable(dense, start: start, end: end))
    }

    private let t = Date(timeIntervalSince1970: 1_700_000_000)
    private func sample(_ seconds: Double, _ value: Double) -> MetricSample {
        MetricSample(timestamp: t.addingTimeInterval(seconds), value: value)
    }

    @Test("Distance sans extrapolation, trou et ordre irrégulier")
    func distance() {
        let lookup = KMLookup(series: [sample(120, 2000), sample(0, 0), sample(20, 200)])
        #expect(lookup.km(at: t) == 0)
        #expect(lookup.km(at: t.addingTimeInterval(10)) == 0.1)
        #expect(lookup.km(at: t.addingTimeInterval(60)) == nil)
        #expect(lookup.km(at: t.addingTimeInterval(-1)) == nil)
    }

    @Test("Vitesse HealthKit en m/s convertie en km/h")
    func speed() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(60), sourceDevice: "test")
        session.runningSpeedSamples = [sample(0, 3), sample(30, 4)]
        let result = PaceSpeedSeries.resolve(session: session, metric: .speed,
            kmLookup: KMLookup(series: []), sessionStart: t)
        #expect(abs((result.points.first?.value ?? 0) - 10.8) < 0.001)
        #expect(abs((result.points.last?.value ?? 0) - 14.4) < 0.001)
        #expect(PaceSpeedSeries.convert_speed_to_pace_sec_per_km([sample(0, .nan)]).isEmpty)
    }

    @Test("Import Santé : allure issue de la vitesse mesurée avant la distance clairsemée")
    func measured_speed_precedes_sparse_distance() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(600), sourceDevice: HealthWorkoutImporter.sourceDevice)
        session.distanceSamples = [sample(0, 0), sample(60, 300), sample(600, 3000)]
        session.runningSpeedSamples = [sample(0, 4), sample(60, 5)]
        let result = PaceSpeedSeries.resolve(session: session, metric: .pace, kmLookup: KMLookup(series: []), sessionStart: t)
        #expect(result.points.map(\.value) == [250, 200])
        #expect(result.source == .derivedFromSpeed)
    }

    @Test("Import Santé : une ancienne cadence estimée sans pas est écartée")
    func imported_estimated_cadence_is_not_measured() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(600), sourceDevice: HealthWorkoutImporter.sourceDevice)
        session.cadenceSamples = [sample(60, 174)]
        #expect(SessionChartData.cadence_source_series(session).isEmpty)
    }

    @Test("Moyenne d’allure de séance indépendante de la fréquence des points")
    func workout_pace_mean() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(600), sourceDevice: HealthWorkoutImporter.sourceDevice)
        session.activeDuration = 600
        session.distanceMeters = 2000
        session.runningSpeedSamples = [sample(0, 4), sample(60, 5)]
        let result = PaceSpeedSeries.resolve(session: session, metric: .pace, kmLookup: KMLookup(series: []), sessionStart: t)
        #expect(result.stats?.mean == 300)
    }

    @Test("Curseur calé sur un point réel et absent dans les trous")
    func cursor() {
        let points = [0.0, 1, 3, 4].enumerated().map {
            MetricChartPoint(id: $0.offset, elapsedSeconds: $0.element * 60, km: $0.element, value: Double($0.offset) + 140)
        }
        let segments = MetricChartSeries.segments(points, axis: .distance)
        #expect(MetricChartSeries.nearest_point(0.7, segments: segments, axis: .distance)?.km == 1)
        #expect(MetricChartSeries.nearest_point(2, segments: segments, axis: .distance) == nil)
    }

    @Test("Une mesure isolée est sélectionnable sans combler les trous")
    func isolated_selection() {
        let points = [MetricChartPoint(id: 0, elapsedSeconds: 10, km: nil, value: 220),
                      MetricChartPoint(id: 1, elapsedSeconds: 300, km: nil, value: 250)]
        let segments = MetricChartSeries.segments(points, axis: .time)
        #expect(MetricChartSeries.display_point(11, segments: segments, axis: .time, singletonTolerance: 5)?.value == 220)
        #expect(MetricChartSeries.display_point(150, segments: segments, axis: .time, singletonTolerance: 5) == nil)
    }

    @Test("Cadence sans interpolation à travers une interruption")
    func cadenceGap() {
        let result = SampleSeriesMath.cadence_series_windowed([sample(0, 0), sample(60, 170), sample(300, 850)], sessionStart: t)
        #expect(result.count == 1)
        #expect(result.first?.value == 170)
    }
    @Test("Cadence : aucune fenêtre traversant une pause")
    func cadence_pause() {
        let steps = [sample(0, 0), sample(60, 170), sample(120, 330)]
        let pause = PauseInterval(start: t.addingTimeInterval(70), end: t.addingTimeInterval(90))
        let cadence = SampleSeriesMath.cadence_series_windowed(steps, sessionStart: t, pauses: [pause])
        #expect(cadence.map(\.value) == [170])
    }
    @Test("Incrément initial borné par son intervalle et moyenne de puissance temporelle")
    func intervalsAndPower() {
        let interval = SampleSeriesMath.RawIntervalSample(start: t, end: t.addingTimeInterval(10), value: 30)
        let counts = SampleSeriesMath.cumulative_count_series([interval], includeInitialZero: true)
        #expect(counts.map(\.value) == [0, 30])
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(30), sourceDevice: "test")
        session.powerSamples = [sample(0, 100), sample(10, 300), sample(30, 200)]
        StatsAggregator.apply_statistics(to: &session)
        let expected = 7000.0 / 30
        #expect(abs((session.avgPower ?? 0) - expected) < 0.001)
        #expect(abs((SessionChartData.build(session: session, analysis: nil).powerStats?.mean ?? 0) - expected) < 0.001)
    }
    @Test("Altitude presque plate dans la précision verticale GPS")
    func elevationNoise() {
        let points = (0..<5).map { index in
            GPSSample(timestamp: t.addingTimeInterval(Double(index) * 10),
                latitude: 48.0 + Double(index) * 0.0001, longitude: 2,
                altitude: [100.0, 103, 99, 102, 100][index], horizontalAccuracy: 5,
                speedMs: 3, verticalAccuracy: 8)
        }
        let report = ElevationAnalyzer.compute(points: points)
        #expect(report.positiveElevationM == 0)
        #expect(report.negativeElevationM == 0)
    }
}

extension ChartAuditTests {
    @Test("Biomécanique : unités conservées, mesures invalides absentes")
    func biomechanics() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(60), sourceDevice: "test")
        session.verticalOscillationCmSamples = [sample(0, 8.5), sample(20, .nan), sample(40, -1), sample(60, 9.5)]
        session.groundContactTimeMsSamples = [sample(0, 240), sample(30, 260), sample(40, 0)]
        let chart = SessionChartData.build(session: session, analysis: nil)
        #expect(chart.verticalOscillationCmPoints.map(\.value) == [8.5, 9.5])
        #expect(chart.verticalOscillationCmStats?.mean == 9)
        #expect(chart.groundContactMsPoints.map(\.value) == [240, 260])
        #expect(chart.groundContactMsStats?.mean == 250)
    }
    @Test("Import sans runningSpeed : vitesse GPS réelle malgré une distance clairsemée")
    func gps_speed_fallback() {
        var session = RunningSession(id: UUID(), startDate: t, endDate: t.addingTimeInterval(600), sourceDevice: HealthWorkoutImporter.sourceDevice)
        session.gpsPoints = [3.0, 4.0].enumerated().map { index, speed in
            GPSSample(timestamp: t.addingTimeInterval(Double(index) * 60), latitude: 46, longitude: 1,
                      altitude: 0, horizontalAccuracy: 5, speedMs: speed)
        }
        let result = PaceSpeedSeries.resolve(session: session, metric: .speed, kmLookup: KMLookup(series: []), sessionStart: t)
        #expect(result.source == .gpsSpeed)
        #expect(abs((result.stats?.min ?? 0) - 10.8) < 0.001)
        #expect(abs((result.stats?.max ?? 0) - 14.4) < 0.001)
    }

}

@Test("Les barres conservent les totaux, même au changement d’heure et d’année")
func volumeByPeriod() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
    let start = try #require(calendar.date(from: DateComponents(year: 2026,month: 3,day: 26)))
    let end = try #require(calendar.date(byAdding: .day, value: 6, to: start))
    let runs = (0...6).map { day -> RunningSession in
        let date = calendar.date(byAdding: .day, value: day, to: start)!
        var run = RunningSession(id: UUID(), startDate: date, endDate: date.addingTimeInterval(60), sourceDevice: "test")
        run.distanceMeters = 200
        run.activeDuration = 60
        return run
    }
    let daily = RunVolume.buckets(runs, from: start, until: end, daily: true, calendar: calendar)
    #expect(daily.count == 7)
    #expect(daily.allSatisfy { $0.meters == 200 && $0.seconds == 60 })
    let months = RunVolume.buckets(runs, from: calendar.date(byAdding: .year, value: -1, to: start)!, until: end, daily: false, calendar: calendar)
    #expect(months.count == 14)
    #expect(months.reduce(0) { $0 + $1.meters } == 1400)
    #expect(months.reduce(0) { $0 + $1.seconds } == 420)
}
