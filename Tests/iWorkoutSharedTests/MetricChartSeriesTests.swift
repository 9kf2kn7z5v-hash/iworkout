import Foundation
import Testing
import iWorkoutShared

/// Tests du système de graphiques commun (IW-UI-01-C04 §3) : préparation des
/// points (temps écoulé + km cumulés) et découpage en segments continus selon
/// l'axe sélectionné (rupture uniquement au-delà des seuils documentés).
@Suite("MetricChartSeries (graphiques communs)")
struct MetricChartSeriesTests {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    /// Points bruts déjà porteurs de leurs abscisses réelles (km + horodatage).
    private func chart_points(elapsed: [Double], km: [Double?], value: Double = 1) -> [ChartSeriesPoint] {
        var result: [ChartSeriesPoint] = []
        for index in 0..<elapsed.count {
            result.append(ChartSeriesPoint(
                id: index,
                timestamp: t0.addingTimeInterval(elapsed[index]),
                km: km[index],
                value: value
            ))
        }
        return result
    }

    @Test("Préparation : temps écoulé depuis le début de séance, km conservés")
    func prepare_computes_elapsed_and_keeps_km() {
        let prepared = MetricChartSeries.prepare(
            chart_points(elapsed: [0, 60, 120], km: [0, 1, 2]),
            sessionStart: t0
        )
        #expect(prepared.count == 3)
        #expect(prepared[1].elapsedSeconds == 60)
        #expect(prepared[1].km == 1)
        #expect(prepared[2].elapsedSeconds == 120)
    }

    @Test("Graduations adaptées à dix kilomètres")
    func dynamic_ticks() {
        #expect(WorkoutChartTicks.values(total: 10, distance: true) == [0, 2, 4, 6, 8, 10])
        #expect(WorkoutChartTicks.values(total: 0, distance: true) == [0])
        #expect(WorkoutChartTicks.values(total: 1, distance: true).allSatisfy { $0 <= 1 })
    }

    @Test("Une pause courte coupe la courbe même sur l'axe distance")
    func short_pause_breaks_chart() {
        let points = MetricChartSeries.prepare(
            chart_points(elapsed: [0, 20, 35, 55], km: [0, 0.07, 0.08, 0.15]),
            sessionStart: t0
        )
        let segments = MetricChartSeries.segments(points, axis: .distance, pauses: [22...32])
        #expect(segments.count == 2)
        #expect(segments[0].points.count == 2)
        #expect(segments[1].points.count == 2)
    }

    @Test("Segments (temps) : échantillonnage normal → un seul segment continu")
    func segments_time_continuous_single_segment() {
        // Écart d'échantillonnage de 5 s (bien inférieur au seuil de 90 s).
        let prepared = MetricChartSeries.prepare(
            chart_points(elapsed: [0, 5, 10, 15, 20], km: [0, 0.1, 0.2, 0.3, 0.4]),
            sessionStart: t0
        )
        let segments = MetricChartSeries.segments(prepared, axis: .time)
        #expect(segments.count == 1, "aucune rupture sous le seuil de 90 s")
        #expect(segments.first?.points.count == 5)
    }

    @Test("Segments (temps) : trou de 120 s → deux segments, jamais de ligne fictive")
    func segments_time_gap_splits() {
        let prepared = MetricChartSeries.prepare(
            chart_points(elapsed: [0, 60, 180, 240], km: [0, 1, 2, 3]),
            sessionStart: t0
        )
        let segments = MetricChartSeries.segments(prepared, axis: .time)
        #expect(segments.count == 2, "le trou de 120 s (> 90 s) rompt la courbe")
        #expect(segments[0].points.count == 2)
        #expect(segments[1].points.count == 2)
    }

    @Test("Segments (distance) : points sans km réel écartés, seuil 0,2 km")
    func segments_distance_drops_nil_km_and_splits_on_gap() {
        let prepared = MetricChartSeries.prepare(
            chart_points(elapsed: [0, 10, 20, 60], km: [0, 0.1, nil, 1.0]),
            sessionStart: t0
        )
        let segments = MetricChartSeries.segments(prepared, axis: .distance)
        #expect(segments.count == 2, "point sans km écarté ; saut de 0,9 km (> 0,2) rompt la courbe")
        #expect(segments[0].points.count == 2)
        #expect(segments[1].points.count == 1)
    }

    @Test("Segments (distance) : pas d'échantillonnage > seuil fixe → aucune rupture fausse")
    func segments_distance_adaptive_threshold_keeps_windowed_series() {
        // Série fenêtrée type cadence 60 s à allure de course : ~180 m entre
        // deux points consécutifs (le seuil fixe de 0,2 km serait dépassé).
        var elapsed: [Double] = []
        var km: [Double?] = []
        for index in 0..<20 {
            elapsed.append(Double(index) * 60)
            km.append(Double(index) * 0.18)
        }
        let prepared = MetricChartSeries.prepare(chart_points(elapsed: elapsed, km: km), sessionStart: t0)
        let segments = MetricChartSeries.segments(prepared, axis: .distance)
        #expect(segments.count == 1, "pas normal de 0,18 km : aucun trou, courbe continue")
        #expect(segments.first?.points.count == 20)
    }

    @Test("Segments (distance) : trou réel bien plus grand que le pas → rupture")
    func segments_distance_adaptive_threshold_still_splits_real_gap() {
        // Même pas normal (0,18 km) mais avec un trou de 0,8 km (pause ~4 min).
        var elapsed: [Double] = []
        var km: [Double?] = []
        for index in 0..<10 {
            elapsed.append(Double(index) * 60)
            km.append(Double(index) * 0.18)
        }
        for index in 10..<20 {
            elapsed.append(Double(index) * 60 + 240)
            km.append(2.42 + Double(index - 10) * 0.18)
        }
        let prepared = MetricChartSeries.prepare(chart_points(elapsed: elapsed, km: km), sessionStart: t0)
        let segments = MetricChartSeries.segments(prepared, axis: .distance)
        #expect(segments.count == 2, "le trou de 0,8 km rompt la courbe")
        #expect(segments[0].points.count == 10)
        #expect(segments[1].points.count == 10)
    }

    @Test("x_value : abscisse dans l'unité de l'axe (km ou secondes)")
    func x_value_follows_axis() {
        let prepared = MetricChartSeries.prepare(
            chart_points(elapsed: [30], km: [1.5]),
            sessionStart: t0
        )
        #expect(MetricChartSeries.x_value(prepared[0], axis: .distance) == 1.5)
        #expect(MetricChartSeries.x_value(prepared[0], axis: .time) == 30)
    }
}
