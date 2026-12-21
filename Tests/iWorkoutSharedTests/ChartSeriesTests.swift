import Foundation
import Testing
import iWorkoutShared

@Suite("Préparation des séries de graphique (IW-UI-01-C01)")
struct ChartSeriesTests {

    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// Séance minimale portant une série FC (les autres séries restent vides).
    private func make_session(heartRate: [MetricSample], gpsPoints: [GPSSample] = []) -> RunningSession {
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(3600), sourceDevice: "watch")
        session.heartRateSamples = heartRate
        session.gpsPoints = gpsPoints
        return session
    }

    /// Série espacée de `period` secondes.
    private func make_samples(count: Int, period: TimeInterval, value: (Int) -> Double) -> [MetricSample] {
        var result: [MetricSample] = []
        for i in 0..<count {
            result.append(MetricSample(timestamp: start.addingTimeInterval(Double(i) * period), value: value(i)))
        }
        return result
    }

    @Test("Décimation : moins de 1000 points, premier point conservé")
    func decimation_limits_points() {
        let samples = make_samples(count: 5000, period: 5) { Double($0) }
        let data = SessionChartData.build(session: make_session(heartRate: samples), analysis: nil)
        #expect(data.heartRatePoints.count <= 1000)
        #expect(data.heartRatePoints.count > 0)
        #expect(data.heartRatePoints.first?.id == 0)
    }

    @Test("Série courte : aucun point perdu par décimation")
    func short_series_untouched() {
        let samples = make_samples(count: 240, period: 5) { Double($0) }
        let data = SessionChartData.build(session: make_session(heartRate: samples), analysis: nil)
        #expect(data.heartRatePoints.count == 240)
    }

    /// Cas clé de la corrective : les statistiques min/moy/max doivent être
    /// calculées sur la série SOURCE complète, pas sur le sous-ensemble
    /// décimé. Ici la décimation (pas 3) ne conserve que les pics de valeur 100,
    /// alors que la moyenne source est 33,33.
    @Test("Statistiques calculées sur les données sources, avant décimation")
    func stats_use_full_source_series() {
        let samples = make_samples(count: 3000, period: 5) { i in
            if i % 3 == 0 {
                return 100.0
            }
            return 0.0
        }
        let data = SessionChartData.build(session: make_session(heartRate: samples), analysis: nil)
        #expect(data.heartRateStats != nil)
        if let stats = data.heartRateStats {
            #expect(stats.min == 0.0)
            #expect(stats.max == 100.0)
            #expect(abs(stats.mean - 100.0 / 3.0) < 0.001)
        }
    }

    @Test("Série vide : statistiques absentes, aucun point")
    func empty_series() {
        let data = SessionChartData.build(session: make_session(heartRate: []), analysis: nil)
        #expect(data.heartRatePoints.isEmpty)
        #expect(data.heartRateStats == nil)
        #expect(data.paceStats == nil)
    }

    @Test("Interpolation de distance : entre deux points, avant le premier, après le dernier")
    func km_lookup_interpolation() {
        let series = [
            MetricSample(timestamp: start, value: 0),
            MetricSample(timestamp: start.addingTimeInterval(100), value: 1000)
        ]
        let lookup = KMLookup(series: series)
        #expect(abs((lookup.km(at: start.addingTimeInterval(50)) ?? -1) - 0.5) < 0.001)
        #expect(abs((lookup.km(at: start.addingTimeInterval(-10)) ?? -1) - 0.0) < 0.001)
        #expect(abs((lookup.km(at: start.addingTimeInterval(200)) ?? -1) - 1.0) < 0.001)
    }

    @Test("Distance indisponible (série unique) : km nil")
    func km_lookup_single_point() {
        let lookup = KMLookup(series: [MetricSample(timestamp: start, value: 500)])
        #expect(lookup.km(at: start) == nil)
    }

    @Test("Profil altimétrique : distance cumulée en km et statistiques sur tous les points GPS")
    func elevation_series_and_stats() {
        // 4 points alignés au nord, altitude croissante 0 → 30 m.
        var points: [GPSSample] = []
        for i in 0..<4 {
            points.append(GPSSample(
                timestamp: start.addingTimeInterval(Double(i) * 10),
                latitude: 48.85 + Double(i) * 0.001,
                longitude: 2.35,
                altitude: Double(i) * 10.0,
                horizontalAccuracy: 5.0,
                speedMs: 3.0
            ))
        }
        let data = SessionChartData.build(session: make_session(heartRate: [], gpsPoints: points), analysis: nil)
        #expect(data.elevationPoints.count == 4)
        #expect(data.elevationPoints.first?.km == 0.0)
        #expect((data.elevationPoints.last?.km ?? -1) > 0)
        if let stats = data.elevationStats {
            #expect(stats.min == 0.0)
            #expect(stats.max == 30.0)
            #expect(abs(stats.mean - 15.0) < 0.001)
        } else {
            Issue.record("Statistiques d'altitude attendues")
        }
    }
}
