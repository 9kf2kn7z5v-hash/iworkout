import SwiftUI
import Charts
import UIKit
import iWorkoutShared

/// Tracé de séance avec repères de distance, moyenne et relief mesuré.
enum HealthFitPlotStyle {
    case heart, pace, speed, power, elevation, cloud

    func ordinate(_ value: Double) -> Double {
        self == .pace ? -value : value
    }

    var colors: [Color]? {
        switch self {
        case .heart: [.blue, .green, .yellow, .orange, .red]
        case .pace, .speed: [.red, .orange, .yellow, .green]
        default: nil
        }
    }
}

struct HealthFitPlot: View {
    let segments: [MetricChartSegment]
    let axis: MetricChartAxis
    let total: Double
    let style: HealthFitPlotStyle
    let tint: Color
    var average: Double? = nil
    var elevation: [MetricChartPoint] = []
    @Binding var selection: Double?
    var scrubbing: Binding<Bool>? = nil
    var height: CGFloat = 210

    private var points: [MetricChartPoint] { segments.flatMap(\.points) }
    private var domain: ClosedRange<Double> {
        let values = points.map { style.ordinate($0.value) }.filter(\.isFinite)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        switch style {
        case .speed, .power:
            return min(0, low)...max(1, high * 1.12)
        case .pace:
            return min(low * 2, low - 1)...max(high * 0.88, high + 1)
        case .elevation:
            return min(0, low * 1.1)...max(100, high * 1.12)
        case .heart, .cloud:
            let padding = max((high - low) * 0.07, max(abs(low) * 0.01, 0.1))
            return (low - padding)...(max(low, high) + padding)
        }
    }

    private var ticks: [Double] {
        guard total.isFinite, total > 0 else { return [0] }
        let target = total / 2.5
        let candidates: [Double] = axis == .distance
            ? [0.1, 0.2, 0.5, 1, 2, 4, 5, 10, 20, 40, 100, 200]
            : [15, 30, 60, 120, 300, 600, 900, 1200, 1800, 3600, 7200, 14400]
        var step = candidates.min { abs(log($0 / target)) < abs(log($1 / target)) } ?? target
        if axis == .distance {
            let previous = floor(total / step) * step
            if previous < total && total - previous < total * 0.23,
               let alternative = candidates.filter({ $0 < step && total / $0 <= 4.5 }).last {
                step = alternative
            }
        }
        var result = [0.0]
        var x = step
        while x < total - step * 0.35 && result.count < 5 {
            result.append(x)
            x += step
        }
        result.append(total)
        return result
    }

    private var selected: MetricChartPoint? {
        guard let selection else { return nil }
        return MetricChartSeries.display_point(selection, segments: segments, axis: axis, singletonTolerance: total * 0.02)
    }

    private func snap(_ x: Double) -> Double? {
        guard let point = MetricChartSeries.display_point(x, segments: segments, axis: axis, singletonTolerance: total * 0.02) else { return nil }
        return MetricChartSeries.x_value(point, axis: axis)
    }

    var body: some View {
        Group {
            if let scrubbing {
                chart.paged_metric_chart($selection, isScrubbing: scrubbing, snap: snap)
            } else {
                chart.selectable_metric_chart($selection, snap: snap)
            }
        }
        .frame(height: height)
    }

    private var chart: some View {
        let range = domain
        let altitudes = elevation.filter { $0.value.isFinite && MetricChartSeries.x_value($0, axis: axis) != nil }
        let altMin = altitudes.map(\.value).min() ?? 0
        let altMax = altitudes.map(\.value).max() ?? altMin
        let span = range.upperBound - range.lowerBound
        return Chart {
            if style != .elevation {
                ForEach(altitudes) { point in
                    if let x = MetricChartSeries.x_value(point, axis: axis) {
                        let fraction = altMax > altMin ? (point.value - altMin) / (altMax - altMin) : 0
                        AreaMark(x: .value("Position", x), yStart: .value("Relief", range.lowerBound),
                                 yEnd: .value("Relief", range.lowerBound + span * (0.025 + 0.09 * fraction)))
                            .foregroundStyle(Color.secondary.opacity(0.18))
                    }
                }
            }
            if let average, average.isFinite {
                RuleMark(y: .value("Moyenne", style.ordinate(average)))
                    .foregroundStyle(Color.secondary.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
            }
            ForEach(segments) { segment in
                ForEach(segment.points) { point in
                    if let x = MetricChartSeries.x_value(point, axis: axis) {
                        let y = style.ordinate(point.value)
                        if style == .cloud || segment.points.count == 1 {
                            PointMark(x: .value("Position", x), y: .value("Valeur", y))
                                .foregroundStyle(tint)
                                .symbolSize(7)
                        } else {
                            if style == .elevation {
                                AreaMark(x: .value("Position", x), yStart: .value("Valeur", range.lowerBound),
                                         yEnd: .value("Valeur", y), series: .value("Zone", segment.id))
                                    .foregroundStyle(tint.opacity(0.12))
                            }
                            LineMark(x: .value("Position", x), y: .value("Valeur", y), series: .value("Segment", segment.id))
                                .foregroundStyle(style.colors.map {
                                    AnyShapeStyle(LinearGradient(colors: $0, startPoint: .bottom, endPoint: .top))
                                } ?? AnyShapeStyle(tint))
                                .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }
            if let selected, let x = MetricChartSeries.x_value(selected, axis: axis) {
                RuleMark(x: .value("Sélection", x)).foregroundStyle(Color.secondary)
                PointMark(x: .value("Position", x), y: .value("Valeur", style.ordinate(selected.value)))
                    .foregroundStyle(tint).symbolSize(36)
            }
        }
        .chartLegend(.hidden)
        .chartPlotStyle { $0.clipped() }
        .chartXScale(domain: 0...max(0.01, total))
        .chartYScale(domain: range)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisTick().foregroundStyle(Color.secondary.opacity(0.5))
                if let x = value.as(Double.self) {
                    AxisValueLabel(anchor: x == 0 ? .topLeading : (x == total ? .topTrailing : .top)) {
                        Text(axis == .distance
                             ? Formatters.number_string(x, decimals: x.rounded() == x ? 0 : 1) + " km"
                             : Formatters.duration_string(seconds: x))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// IW-UI-01-C04 §3 : système de graphiques commun des métriques de course.
// - LineMark : courbe, interrompue entre les segments (données absentes / pauses) ;
// - RuleMark : curseur vertical ; PointMark : valeur au point sélectionné ;
// - chartXSelection : appui ou glissement ;
// - axe [ Distance | Temps ] et sélection propre à chaque graphique.

/// Composant réutilisable d'un graphique de métrique de séance.
struct IWMetricChart: View {
    let tint: Color
    /// Points préparés (temps écoulé + km cumulés réels + valeur) ; le
    /// découpage en segments continus est fait ici selon l'axe sélectionné.
    let points: [MetricChartPoint]
    /// Min/moyenne/max calculés sur la série complète (avant décimation).
    let stats: ChartSeriesStats?
    let axis: MetricChartAxis
    /// Domaine d'abscisse réel (0 → distance totale en km, ou 0 → durée en s).
    let xDomain: ClosedRange<Double>
    @State private var interactionX: Double?
    /// Dernière abscisse sélectionnée : la sélection Charts est éphémère
    /// (remise à nil au relâchement du geste) ; on conserve le dernier point
    /// pour un curseur lisible après le geste (et capturable en test).
    @State private var lastSelectionX: Double?
    /// Format de la valeur f(x) avec unité explicite.
    let formatValue: (Double) -> String
    /// Format des graduations d'axe Y (nil = numérique).
    var yTick: ((Double) -> String)? = nil
    /// Axe Y inversé (allure : les plus rapides vers le haut).
    var reversedYAxis: Bool = false
    /// Libellé d'unité de la métrique (axe Y et lecture).
    let unitLabel: String
    let unavailableMessage: String
    var pauseIntervals: [ClosedRange<Double>] = []
    var pointCloud = false
    var fixedYDomain: ClosedRange<Double>? = nil

    /// Segments continus de l'axe sélectionné (la courbe ne relie jamais deux
    /// portions séparées par un trou de mesure).
    private var segments: [MetricChartSegment] {
        MetricChartSeries.segments(points, axis: axis, pauses: pauseIntervals)
    }

    /// Abscisse affichée : la sélection en cours, sinon le dernier point
    /// sélectionné avant le relâchement du geste.
    private var display_selection_x: Double? {
        if let interactionX {
            return interactionX
        }
        return lastSelectionX
    }

    var body: some View {
        if segments.isEmpty {
            UnavailableNote(message: unavailableMessage, systemImage: "chart.line.downtrend.xyaxis")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if pointCloud, let stats {
                    HStack {
                        cloud_stat("Moyenne", value: stats.mean)
                        cloud_stat("Maximum", value: stats.max)
                    }
                } else if let mean = stats?.mean {
                    Text(formatValue(mean))
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(tint)
                        .accessibilityLabel("Moyenne, \(formatValue(mean))")
                }
                chart
                selection_readout
                if !pointCloud { stat_chips }
            }
        }
    }

    private func cloud_stat(_ title: String, value: Double) -> some View {
        VStack(spacing: 2) {
            Text(formatValue(value)).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
            Text(title).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }.frame(maxWidth: .infinity)
    }

    /// Légende des valeurs sous le graphique, avec unités explicites.
    private var stat_chips: some View {
        StatChipsRow(
            stats: [
                (label: "Min", value: chip_value(stats?.min)),
                (label: "Moyenne", value: chip_value(stats?.mean)),
                (label: "Max", value: chip_value(stats?.max))
            ],
            tint: tint
        )
    }

    private func chip_value(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = formatValue(value)
        }
        return result
    }

    /// Courbe + échelles ; le domaine Y est explicite quand la série tracée est
    /// constante (le domaine automatique dégénère et fait échouer une assertion
    /// de Charts : « Linear scale domain must contain two values »).
    @ViewBuilder
    private var chart: some View {
        if let fixedYDomain {
            scaled_chart.chartYScale(domain: fixedYDomain)
        } else if let safeDomain = explicit_y_domain {
            scaled_chart.chartYScale(domain: safeDomain)
        } else {
            scaled_chart.chartYScale(domain: .automatic(includesZero: false, reversed: reversedYAxis))
        }
    }

    private var scaled_chart: some View {
        chart_content
            // Tous les segments reçoivent la même teinte : seule la PLAGE est
            // imposée (jamais le domaine explicite — un domaine de catégorie à
            // une valeur déclenche une assertion interne de Charts sur iOS 27).
            .chartForegroundStyleScale(range: [tint])
            .chartLegend(.hidden)
            .selectable_metric_chart($interactionX) { x in
                guard let point = MetricChartSeries.display_point(x, segments: segments, axis: axis,
                    singletonTolerance: (xDomain.upperBound - xDomain.lowerBound) * 0.02) else { return nil }
                return MetricChartSeries.x_value(point, axis: axis)
            }
            .onChange(of: interactionX) { _, newValue in
                // Conserve la dernière sélection non nulle (le geste la remet
                // à nil au relâchement).
                if let newValue {
                    lastSelectionX = newValue
                }
            }
            .onChange(of: axis) {
                // L'abscisse est dans l'unité de l'ancien axe : le curseur
                // conservé n'a plus de sens après Distance ↔ Temps.
                lastSelectionX = nil
                interactionX = nil
            }
            .chartXScale(domain: xDomain)
            .iw_chart_style(yTick: yTick, xTick: x_tick_label, xValues: WorkoutChartTicks.values(total: xDomain.upperBound, distance: axis == .distance), height: 190)
    }

    private var chart_content: some View {
        let chartSegments = segments
        let baseline = area_baseline
        return Chart {
            ForEach(chartSegments) { segment in
                ForEach(segment.points) { point in
                    if pointCloud || segment.points.count == 1 {
                        PointMark(
                            x: .value(axis_label, x_of(point)),
                            y: .value(unitLabel, point.value)
                        )
                        .foregroundStyle(tint)
                        .symbolSize(7)
                    } else {
                        AreaMark(
                            x: .value(axis_label, x_of(point)),
                            yStart: .value(unitLabel, baseline),
                            yEnd: .value(unitLabel, point.value),
                            series: .value("Zone", segment.id)
                        )
                        .foregroundStyle(LinearGradient(
                            colors: [tint.opacity(0.24), tint.opacity(0.025)],
                            startPoint: reversedYAxis ? .bottom : .top,
                            endPoint: reversedYAxis ? .top : .bottom
                        ))
                        LineMark(
                            x: .value(axis_label, x_of(point)),
                            y: .value(unitLabel, point.value)
                        )
                        .foregroundStyle(by: .value("Segment", segment.id))
                        .interpolationMethod(.linear)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            if let selected = selected_point, let displaySelectionX = MetricChartSeries.x_value(selected, axis: axis) {
                RuleMark(x: .value("Sélection", displaySelectionX))
                    .foregroundStyle(IWTheme.textSecondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(
                    x: .value("Sélection", displaySelectionX),
                    y: .value(unitLabel, selected.value)
                )
                .foregroundStyle(tint)
                .symbolSize(18)
            }
        }
    }

    /// La surface reste dans la plage mesurée, y compris pour l'allure inversée.
    private var area_baseline: Double {
        let values = points.map(\.value).filter(\.isFinite)
        return reversedYAxis ? (values.max() ?? 0) : (values.min() ?? 0)
    }

    /// Domaine Y explicite quand TOUTES les valeurs tracées sont identiques :
    /// élargi de ±5 % (au moins ±1) pour conserver un domaine à deux bornes.
    private var explicit_y_domain: ClosedRange<Double>? {
        var minValue: Double?
        var maxValue: Double?
        for segment in segments {
            for point in segment.points {
                if let currentMin = minValue {
                    if point.value < currentMin {
                        minValue = point.value
                    }
                } else {
                    minValue = point.value
                }
                if let currentMax = maxValue {
                    if point.value > currentMax {
                        maxValue = point.value
                    }
                } else {
                    maxValue = point.value
                }
            }
        }
        var result: ClosedRange<Double>?
        if let minValue, let maxValue, minValue == maxValue {
            let padding = max(1.0, abs(minValue) * 0.05)
            result = (minValue - padding)...(minValue + padding)
        }
        return result
    }

    /// Libellé de graduation d'abscisse dans l'unité de l'axe (km ou mm:ss / hh:mm:ss).
    private func x_tick_label(_ raw: Double) -> String {
        var result = ""
        if axis == .distance {
            if raw < 0.01 {
                // Origine de l'axe km : toujours affichée en km (jamais « 0 m »).
                result = "0 km"
            } else {
                result = Formatters.distance_string(meters: raw * 1000.0)
            }
        } else {
            result = Formatters.duration_string(seconds: raw)
        }
        return result
    }

    private var axis_label: String {
        if axis == .distance {
            return "Distance (km)"
        }
        return "Temps écoulé"
    }

    /// Abscisse d'un point dans l'unité de l'axe (jamais nil ici : les points
    /// sans abscisse réelle ont été écartés à la préparation des segments).
    private func x_of(_ point: MetricChartPoint) -> Double {
        var result = 0.0
        if let value = MetricChartSeries.x_value(point, axis: axis) {
            result = value
        }
        return result
    }

    /// Lecture sous le graphique : abscisse sélectionnée + valeur f(x).
    @ViewBuilder
    private var selection_readout: some View {
        if let selected = selected_point, let displaySelectionX = MetricChartSeries.x_value(selected, axis: axis) {
            HStack(spacing: 8) {
                Text(x_readout_label(displaySelectionX))
                Text(formatValue(selected.value))
                    .foregroundStyle(tint)
                    .accessibilityIdentifier("metric-selection-value")
                Spacer()
            }
            .font(IWTheme.label())
            .monospacedDigit()
            .foregroundStyle(IWTheme.textSecondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("metric-selection-readout")
        }
    }

    private func x_readout_label(_ x: Double) -> String {
        var result = ""
        if axis == .distance {
            result = Formatters.distance_string(meters: x * 1000.0)
        } else {
            result = Formatters.duration_string(seconds: x)
        }
        return result
    }

    private var selected_point: MetricChartPoint? {
        guard let x = display_selection_x else { return nil }
        return MetricChartSeries.display_point(x, segments: segments, axis: axis,
            singletonTolerance: (xDomain.upperBound - xDomain.lowerBound) * 0.02)
    }
}


// Les coordonnées du geste sont locales à la zone de tracé, comme celles de value(atX:).
@MainActor
final class ChartSelectionFeedback {
    static let shared = ChartSelectionFeedback()
    private let generator = UISelectionFeedbackGenerator()
    func changed() {
        generator.selectionChanged()
        generator.prepare()
    }
}

/// Lecture des séries horodatées des fiches Santé et de la nuit.
private struct DateMetricInteraction: ViewModifier {
    let samples: [MetricSample]
    let format: (Double) -> String
    @State private var selected: MetricSample?

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    ZStack(alignment: .topLeading) {
                        if let selected, let x = proxy.position(forX: selected.timestamp) {
                            Rectangle().fill(IWTheme.textSecondary.opacity(0.55))
                                .frame(width: 1, height: plot.height)
                                .position(x: x, y: plot.height / 2)
                            Text(format(selected.value))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(4)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                                .position(x: min(max(x, 38), max(38, plot.width - 38)), y: 12)
                        }
                        Color.clear.contentShape(Rectangle())
                            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { event in
                                guard let date = proxy.value(atX: min(max(0, event.location.x), plot.width), as: Date.self),
                                      let nearest = samples.min(by: { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }),
                                      nearest.timestamp != selected?.timestamp else { return }
                                selected = nearest
                                ChartSelectionFeedback.shared.changed()
                            })
                    }
                    .frame(width: plot.width, height: plot.height)
                    .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }
}

struct ChartCategoryValue {
    let label: String
    let value: Double
}

private struct CategoryMetricInteraction: ViewModifier {
    let values: [ChartCategoryValue]
    let format: (Double) -> String
    @State private var selected: String?

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    ZStack {
                        if let selected, let entry = values.first(where: { $0.label == selected }) {
                            Text("\(entry.label) · \(format(entry.value))")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(4)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                        Color.clear.contentShape(Rectangle())
                            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { event in
                                guard let label = proxy.value(atX: min(max(0, event.location.x), plot.width), as: String.self),
                                      label != selected, values.contains(where: { $0.label == label }) else { return }
                                selected = label
                                ChartSelectionFeedback.shared.changed()
                            })
                    }
                    .frame(width: plot.width, height: plot.height)
                    .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }
}

extension View {
    func selectable_category_metric_chart(_ values: [ChartCategoryValue], format: @escaping (Double) -> String) -> some View {
        modifier(CategoryMetricInteraction(values: values, format: format))
    }
}

extension View {
    func selectable_date_metric_chart(_ samples: [MetricSample], format: @escaping (Double) -> String) -> some View {
        modifier(DateMetricInteraction(samples: samples, format: format))
    }
}

extension View {
    /// Un glissement immédiat reste disponible pour la pagination. Le maintien
    /// sur le tracé permet ensuite de parcourir les mesures.
    func paged_metric_chart(_ selection: Binding<Double?>, isScrubbing: Binding<Bool>,
                            snap: @escaping (Double) -> Double?) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    let select: (CGFloat) -> Void = { location in
                        guard plot.width > 0,
                              let raw = proxy.value(atX: min(max(0, location), plot.width), as: Double.self),
                              let value = snap(raw), value != selection.wrappedValue else { return }
                        selection.wrappedValue = value
                        ChartSelectionFeedback.shared.changed()
                    }
                    Color.clear
                        .contentShape(Rectangle())
                        .simultaneousGesture(SpatialTapGesture().onEnded { select($0.location.x) })
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.2, maximumDistance: 8)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { phase in
                                    if case .second(true, let drag?) = phase {
                                        isScrubbing.wrappedValue = true
                                        select(drag.location.x)
                                    }
                                }
                                .onEnded { _ in isScrubbing.wrappedValue = false }
                        )
                        .frame(width: plot.width, height: plot.height)
                        .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }

    func selectable_metric_chart(_ selection: Binding<Double?>,
                                 snap: @escaping (Double) -> Double? = { $0 }) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    Color.clear
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { event in
                                    let x = min(max(0, event.location.x), plot.width)
                                    if let raw = proxy.value(atX: x, as: Double.self),
                                       let value = snap(raw), value != selection.wrappedValue {
                                        selection.wrappedValue = value
                                        ChartSelectionFeedback.shared.changed()
                                    }
                                }
                        )
                        .frame(width: plot.width, height: plot.height)
                        .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }
}
