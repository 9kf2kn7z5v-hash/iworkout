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
    /// Identité du tracé : comparer deux dessins ne reparcourt pas leurs points.
    let id = UUID()
    let lines: [[PlotVertex]]
    let relief: [PlotVertex]
    let averageY: Double?
    let colorMinY: Double
    let colorMaxY: Double
    let lower: Double
    let span: Double

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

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
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    } else {
                        context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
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
    @Environment(\.isPrinted) private var isPrinted

    var body: some View {
        if !isPrinted { readout }
    }

    private var readout: some View {
        Text(value ?? tr("Touche le graphique pour lire une valeur"))
            .font(.caption.monospacedDigit())
            .foregroundStyle(value == nil ? Color.secondary : tint)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .accessibilityIdentifier(value == nil ? "metric-selection-placeholder" : identifier)
    }
}

/// Courbe d'une métrique : tracé, repères, moyenne, relief et lecture sous le doigt.
///
/// Les gestes viennent de `ChartTouchSurface` : le défilement de la page reste prioritaire.
/// VoiceOver parcourt les mesures par pas d'un vingtième de la séance.
struct MetricPlot: View {
    let name: String
    let plot: SessionFigures.Plot
    let axis: MetricChartAxis
    let total: Double
    let style: HealthFitPlotStyle
    let tint: Color
    var average: Double? = nil
    var relief: [MetricChartPoint] = []
    var unitSystem: UnitSystem = .metric
    let format: (Double) -> String
    var identifier = "detail-metric-chart"
    var readoutIdentifier = "metric-selection-value"
    var scrubbing: Binding<Bool>? = nil
    var height: CGFloat = 210

    @State private var selection: Double?
    @State private var drawing: PlotDrawing?

    private struct Key: Equatable {
        let plot: UUID
        let axis: MetricChartAxis
        let average: Double?
        let relief: Int
    }

    private var segments: [MetricChartSegment] { plot.segments(axis) }
    private var selected: MetricChartPoint? {
        selection.flatMap { MetricChartSeries.display_point($0, segments: segments, axis: axis, singletonTolerance: total * 0.02) }
    }

    /// Repères dans l'unité choisie, placés à leur abscisse réelle.
    private var ticks: [(position: Double, label: String)] {
        guard axis == .distance else {
            return WorkoutChartTicks.values(total: total, distance: false).map { ($0, workoutTimeTick($0)) }
        }
        let imperial = unitSystem == .imperial
        let unit = imperial ? UnitConversion.kilometers_per_mile : 1
        return WorkoutChartTicks.values(total: total / unit, distance: true).map { value in
            (value * unit, Formatters.number_string(value, decimals: value.rounded() == value ? 0 : 1) + (imperial ? " mi" : " km"))
        }
    }

    private func reading(_ point: MetricChartPoint) -> String {
        let place: String
        if axis == .distance, let km = point.km {
            let imperial = unitSystem == .imperial
            place = Formatters.number_string(imperial ? km / UnitConversion.kilometers_per_mile : km, decimals: 2) + (imperial ? " mi" : " km")
        } else {
            place = Formatters.duration_string(seconds: point.elapsedSeconds)
        }
        return format(point.value) + " · " + place
    }

    private var summary: String {
        guard let stats = plot.stats else { return "" }
        return tr("moyenne \(format(average ?? stats.mean)), de \(format(stats.min)) à \(format(stats.max))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            graph
            ChartSelectionReadout(value: selected.map(reading), tint: tint, identifier: readoutIdentifier)
        }
        .task(id: Key(plot: plot.id, axis: axis, average: average, relief: relief.count)) {
            drawing = PlotDrawing(segments: segments, elevation: relief, axis: axis, total: total, style: style, average: average)
        }
        .onChange(of: axis) { selection = nil }
    }

    private var graph: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let plotHeight = max(1, height - 23)
            VStack(spacing: 3) {
                ZStack {
                    if let drawing {
                        PlotCanvas(drawing: drawing, style: style, tint: tint).equatable().iw_draw()
                    }
                    if let selected, let x = MetricChartSeries.x_value(selected, axis: axis), total > 0, let drawing {
                        let position = min(width, max(0, x / total * width))
                        Rectangle().fill(Color.secondary).frame(width: 1, height: plotHeight).position(x: position, y: plotHeight / 2)
                        Circle().fill(tint).frame(width: 8, height: 8)
                            .overlay(Circle().stroke(.white, lineWidth: 1.5))
                            .position(x: position, y: (1 - (style.ordinate(selected.value) - drawing.lower) / drawing.span) * plotHeight)
                    }
                    ChartTouchSurface(scrubbing: scrubbing, release: { selection = nil }) { x in
                        guard width > 0 else { return }
                        select(min(1, max(0, x / width)) * total)
                    }
                }
                .frame(height: plotHeight)
                .clipped()
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.secondary.opacity(0.4)).frame(height: 0.5)
                    ForEach(ticks, id: \.position) { tick in
                        Text(tick.label).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                            .fixedSize()
                            .position(x: min(max(25, total > 0 ? tick.position / total * width : 25), max(25, width - 25)), y: 11)
                    }
                }.frame(height: 20)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(name)
        .accessibilityValue(selected.map(reading) ?? summary)
        .accessibilityHint(tr("Balaye vers le haut ou vers le bas pour parcourir les mesures."))
        .accessibilityAdjustableAction { direction in
            let from = selection ?? (direction == .increment ? -total / 20 : total + total / 20)
            select(min(total, max(0, from + (direction == .increment ? total : -total) / 20)))
        }
    }

    private func select(_ x: Double) {
        guard total > 0, let point = MetricChartSeries.display_point(x, segments: segments, axis: axis, singletonTolerance: total * 0.02),
              let value = MetricChartSeries.x_value(point, axis: axis), value != selection else { return }
        selection = value
        ChartSelectionFeedback.shared.changed()
    }
}

// Les coordonnées du geste sont locales à la zone de tracé, comme celles de value(atX:).
@MainActor
final class ChartSelectionFeedback {
    static let shared = ChartSelectionFeedback()
    private let generator = UISelectionFeedbackGenerator()
    /// Doigt posé, direction inconnue : la page ou la fiche va peut-être descendre, rien ne vibre.
    var isMuted = false
    func changed() {
        guard !isMuted else { return }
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
                        ChartTouchSurface(release: { selected = nil }) { location in
                                guard let date = proxy.value(atX: min(max(0, location), plot.width), as: Date.self),
                                      let nearest = samples.min(by: { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }),
                                      nearest.timestamp != selected?.timestamp else { return }
                                selected = nearest
                                ChartSelectionFeedback.shared.changed()
                            }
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
                        ChartTouchSurface(release: { selected = nil }) { location in
                                guard let label = proxy.value(atX: min(max(0, location), plot.width), as: String.self),
                                      label != selected, values.contains(where: { $0.label == label }) else { return }
                                selected = label
                                ChartSelectionFeedback.shared.changed()
                            }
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
        inspectChart(selection, scrubbing: isScrubbing, snap: snap)
    }

    func selectable_metric_chart(_ selection: Binding<Double?>,
                                 snap: @escaping (Double) -> Double? = { $0 }) -> some View {
        inspectChart(selection, snap: snap)
    }
}
