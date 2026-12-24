import SwiftUI
import Charts
import UIKit
import iWorkoutShared

private func workoutTimeTick(_ seconds: Double) -> String {
    let minutes = Int(seconds.rounded()) / 60
    let remainder = Int(seconds.rounded()) % 60
    if seconds >= 3600 {
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
    if minutes > 0 { return remainder == 0 ? "\(minutes) min" : "\(minutes) min \(remainder) s" }
    return "\(remainder) s"
}

/// Tracé de séance avec repères de distance, moyenne et relief mesuré.
enum HealthFitPlotStyle: Sendable {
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

private struct PlotVertex: Equatable, Sendable {
    let x: Double
    let y: Double
}

private struct PlotDrawing: Equatable, Sendable {
    let lines: [[PlotVertex]]
    let relief: [PlotVertex]
    let averageY: Double?
    let colorMinY: Double
    let colorMaxY: Double
    let lower: Double
    let span: Double

    init(segments: [MetricChartSegment], elevation: [MetricChartPoint], axis: MetricChartAxis,
         total: Double, style: HealthFitPlotStyle, average: Double?) {
        let all = segments.flatMap(\.points).map { style.ordinate($0.value) }.filter(\.isFinite)
        let low = all.min() ?? 0
        let high = all.max() ?? 1
        let lower: Double
        let upper: Double
        switch style {
        case .speed, .power:
            lower = min(0, low); upper = max(1, high * 1.12)
        case .pace:
            lower = min(low * 2, low - 1); upper = max(high * 0.88, high + 1)
        case .elevation:
            lower = min(0, low * 1.1); upper = max(100, high * 1.12)
        case .heart, .cloud:
            let padding = max((high - low) * 0.07, max(abs(low) * 0.01, 0.1))
            lower = low - padding; upper = high + padding
        }
        let span = max(0.0001, upper - lower)
        self.lower = lower
        self.span = span
        let extent = max(0.01, total)
        lines = segments.map { segment in
            segment.points.compactMap { point in
                guard let x = MetricChartSeries.x_value(point, axis: axis), x.isFinite, point.value.isFinite else { return nil }
                return PlotVertex(x: min(1, max(0, x / extent)), y: (style.ordinate(point.value) - lower) / span)
            }
        }
        let drawnValues = lines.flatMap { $0.map(\.y) }
        colorMinY = drawnValues.min() ?? 0
        colorMaxY = drawnValues.max() ?? 1
        let altitudes = elevation.map(\.value).filter(\.isFinite)
        let minAlt = altitudes.min() ?? 0
        let altSpan = max(0.0001, (altitudes.max() ?? minAlt) - minAlt)
        relief = elevation.compactMap { point in
            guard let x = MetricChartSeries.x_value(point, axis: axis), x.isFinite, point.value.isFinite else { return nil }
            return PlotVertex(x: min(1, max(0, x / extent)), y: 0.025 + 0.09 * (point.value - minAlt) / altSpan)
        }
        averageY = average.flatMap { $0.isFinite ? (style.ordinate($0) - lower) / span : nil }
    }
}

/// Tracé immédiat. Les coordonnées sont préparées hors des gestes de lecture.
private struct PlotCanvas: View, Equatable {
    let drawing: PlotDrawing
    let style: HealthFitPlotStyle
    let tint: Color

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.drawing == rhs.drawing && lhs.style == rhs.style && lhs.tint == rhs.tint
    }

    var body: some View {
        Canvas { context, size in
            func point(_ vertex: PlotVertex) -> CGPoint {
                CGPoint(x: vertex.x * size.width, y: (1 - vertex.y) * size.height)
            }
            func path(_ vertices: [PlotVertex]) -> Path {
                var result = Path()
                guard let first = vertices.first else { return result }
                result.move(to: point(first))
                for vertex in vertices.dropFirst() { result.addLine(to: point(vertex)) }
                return result
            }
            if style != .elevation, let first = drawing.relief.first, let last = drawing.relief.last {
                var area = path(drawing.relief)
                area.addLine(to: CGPoint(x: last.x * size.width, y: size.height))
                area.addLine(to: CGPoint(x: first.x * size.width, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .color(.secondary.opacity(0.18)))
            }
            if let y = drawing.averageY, (0...1).contains(y) {
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: (1 - y) * size.height))
                rule.addLine(to: CGPoint(x: size.width, y: (1 - y) * size.height))
                context.stroke(rule, with: .color(.secondary.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            for vertices in drawing.lines {
                if style == .cloud || vertices.count == 1 {
                    for vertex in vertices {
                        let p = point(vertex)
                        context.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(tint))
                    }
                } else {
                    let line = path(vertices)
                    if style == .elevation, let first = vertices.first, let last = vertices.last {
                        var area = line
                        area.addLine(to: CGPoint(x: last.x * size.width, y: size.height))
                        area.addLine(to: CGPoint(x: first.x * size.width, y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: .color(tint.opacity(0.12)))
                    }
                    if let colors = style.colors {
                        context.stroke(line, with: .linearGradient(Gradient(colors: colors),
                            startPoint: CGPoint(x: 0, y: (1 - drawing.colorMinY) * size.height),
                            endPoint: CGPoint(x: 0, y: (1 - max(drawing.colorMinY + 0.0001, drawing.colorMaxY)) * size.height)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    } else {
                        context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Hauteur stable pour la lecture d’une mesure, même avant le premier toucher.
struct ChartSelectionReadout: View {
    let value: String?
    var tint: Color = .secondary
    var identifier = "metric-selection-readout"

    var body: some View {
        Text(value ?? "Touchez le graphique pour lire une valeur")
            .font(.caption.monospacedDigit())
            .foregroundStyle(value == nil ? Color.secondary : tint)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .accessibilityIdentifier(value == nil ? "metric-selection-placeholder" : identifier)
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

    @State private var drawing: PlotDrawing?
    private var drawingKey: String {
        let first = segments.first?.points.first
        let last = segments.last?.points.last
        return "\(axis.rawValue)-\(total)-\(style)-\(average ?? -1)-\(segments.count)-\(first?.id ?? -1)-\(last?.id ?? -1)-\(last?.value ?? -1)-\(elevation.count)"
    }

    private var ticks: [Double] {
        WorkoutChartTicks.values(total: total, distance: axis == .distance)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let plotHeight = max(1, height - 23)
            VStack(spacing: 3) {
                ZStack {
                    if let drawing {
                        PlotCanvas(drawing: drawing, style: style, tint: tint).equatable()
                    }
                    if let selection, total > 0 {
                        let x = min(width, max(0, selection / total * width))
                        Path { path in
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: plotHeight))
                        }.stroke(Color.secondary, lineWidth: 1)
                        if let drawing,
                           let point = MetricChartSeries.display_point(selection, segments: segments, axis: axis, singletonTolerance: total * 0.02) {
                            let y = (style.ordinate(point.value) - drawing.lower) / drawing.span
                            Circle().fill(tint).frame(width: 8, height: 8)
                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                .position(x: x, y: (1 - y) * plotHeight)
                        }
                    }
                    Color.clear.contentShape(Rectangle())
                        // Le glissement immédiat entrait en compétition avec le
                        // ScrollView parent. Les taps lisent un point; le maintien
                        // active le scrubbing continu sans capturer un swipe vertical.
                        .simultaneousGesture(SpatialTapGesture().onEnded { select($0.location.x, width: width) })
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.2, maximumDistance: 8)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { phase in
                                guard scrubbing != nil else { return }
                                if case .second(true, let drag?) = phase {
                                    scrubbing?.wrappedValue = true
                                    select(drag.location.x, width: width)
                                }
                            }.onEnded { _ in scrubbing?.wrappedValue = false })
                }
                .frame(height: plotHeight)
                .clipped()
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.secondary.opacity(0.4)).frame(height: 0.5)
                    ForEach(ticks, id: \.self) { tick in
                        let label = axis == .distance
                            ? Formatters.number_string(tick, decimals: tick.rounded() == tick ? 0 : 1) + " km"
                            : workoutTimeTick(tick)
                        Text(label).font(.caption).foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: min(max(25, total > 0 ? tick / total * width : 25), max(25, width - 25)), y: 11)
                    }
                }.frame(height: 20)
            }
        }
        .frame(height: height)
        .task(id: drawingKey) {
            drawing = PlotDrawing(segments: segments, elevation: elevation, axis: axis, total: total, style: style, average: average)
        }
    }

    private func select(_ x: CGFloat, width: CGFloat) {
        guard width > 0, total > 0,
              let point = MetricChartSeries.display_point(min(1, max(0, x / width)) * total,
                segments: segments, axis: axis, singletonTolerance: total * 0.02),
              let value = MetricChartSeries.x_value(point, axis: axis), value != selection else { return }
        selection = value
        ChartSelectionFeedback.shared.changed()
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
            result = workoutTimeTick(raw)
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
    private var selection_readout: some View {
        let value = selected_point.flatMap { point in
            MetricChartSeries.x_value(point, axis: axis).map { x_readout_label($0) + " · " + formatValue(point.value) }
        }
        return ChartSelectionReadout(value: value, tint: tint, identifier: "metric-selection-value")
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
                            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                                guard let date = proxy.value(atX: min(max(0, event.location.x), plot.width), as: Date.self),
                                      let nearest = samples.min(by: { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }) else { return }
                                selected = nearest
                                ChartSelectionFeedback.shared.changed()
                            })
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.2, maximumDistance: 8)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { phase in
                                    guard case .second(true, let drag?) = phase,
                                          let date = proxy.value(atX: min(max(0, drag.location.x), plot.width), as: Date.self),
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
                            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                                guard let label = proxy.value(atX: min(max(0, event.location.x), plot.width), as: String.self),
                                      values.contains(where: { $0.label == label }) else { return }
                                selected = label
                                ChartSelectionFeedback.shared.changed()
                            })
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.2, maximumDistance: 8)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { phase in
                                    guard case .second(true, let drag?) = phase,
                                          let label = proxy.value(atX: min(max(0, drag.location.x), plot.width), as: String.self),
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
                        .simultaneousGesture(SpatialTapGesture().onEnded { event in
                            let x = min(max(0, event.location.x), plot.width)
                            if let raw = proxy.value(atX: x, as: Double.self), let value = snap(raw), value != selection.wrappedValue {
                                selection.wrappedValue = value
                                ChartSelectionFeedback.shared.changed()
                            }
                        })
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.2, maximumDistance: 8)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { phase in
                                guard case .second(true, let drag?) = phase else { return }
                                let x = min(max(0, drag.location.x), plot.width)
                                if let raw = proxy.value(atX: x, as: Double.self), let value = snap(raw), value != selection.wrappedValue {
                                    selection.wrappedValue = value
                                    ChartSelectionFeedback.shared.changed()
                                }
                            })
                        .frame(width: plot.width, height: plot.height)
                        .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }
}
