import Foundation
import Testing
import iWorkoutShared

@Suite("Sources et records")
struct AuditMetricsTests {
    @Test("Records et maxima limités à la date de référence")
    func futureRecords() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var past = RunningSession(id: UUID(), startDate: now.addingTimeInterval(-1000), endDate: now.addingTimeInterval(-400), sourceDevice: "test")
        past.distanceMeters = 2000
        past.activeDuration = 600
        var future = RunningSession(id: UUID(), startDate: now.addingTimeInterval(1), endDate: now.addingTimeInterval(601), sourceDevice: "test")
        future.distanceMeters = 10000
        future.activeDuration = 600
        let report = FleetRecords.compute(sessions: [past, future], trimpBySessionID: [:], performanceBySessionID: [:], endDate: now)
        #expect(report.longestDistanceMeters == 2000)
        #expect(report.highestAvgSpeedKmh == 12)
    }

    @Test("Puissance absente ou invalide sans moyenne inventée")
    func power() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var session = RunningSession(id: UUID(), startDate: now, endDate: now.addingTimeInterval(60), sourceDevice: "test")
        session.powerSamples = [MetricSample(timestamp: now, value: .nan), MetricSample(timestamp: now.addingTimeInterval(1), value: -5)]
        StatsAggregator.apply_statistics(to: &session)
        #expect(session.avgPower == nil)
        #expect(SessionChartData.build(session: session, analysis: nil).powerPoints.isEmpty)
    }

    @Test("Dénivelé absent et métadonnée partielle")
    func elevation() {
        let report = ElevationAnalyzer.compute(points: [], hkAscendedMeters: 12, hkDescendedMeters: .nan)
        #expect(report.positiveElevationM == 12)
        #expect(report.positiveElevationAvailable == true)
        #expect(report.negativeElevationAvailable == false)
    }
}
