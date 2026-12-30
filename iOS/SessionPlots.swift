import Charts
import SwiftUI
import iWorkoutShared

// Tracés de la fiche de séance. Ils reçoivent des valeurs déjà préparées par
// `SessionFigures` ou par l'analyse : aucun calcul de série n'a lieu dans une vue.

// MARK: - Charge

/// Part de la charge cardiaque dans les trois domaines d'intensité.
struct TrainingFocusPanel: View {
    let report: TrimpCalculator.Report

    private var rows: [(String, Double, Color)] {
        let zones = report.trimpByZone
        return [(tr("Zone 5 · très intense"), zones[5] ?? 0, IWTheme.zoneColors[4]),
                (tr("Zones 3 et 4 · soutenu"), (zones[3] ?? 0) + (zones[4] ?? 0), IWTheme.zoneColors[3]),
                (tr("Zones 1 et 2 · facile"), (zones[1] ?? 0) + (zones[2] ?? 0), IWTheme.zoneColors[1])]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Text(tr("Origine de la charge")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                GuideDot(title: tr("Origine de la charge"))
            }
            ForEach(rows, id: \.0) { row in
                let fraction = report.totalTrimp > 0 ? min(1, max(0, row.1 / report.totalTrimp)) : 0
                ShareBar(title: row.0, fraction: fraction, detail: nil, color: row.2)
            }
            Text(tr("Répartition du TRIMP, la charge cardiaque de la séance, selon tes zones configurées."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

/// Part d'un total : libellé, pourcentage et barre.
struct ShareBar: View {
    let title: String
    let fraction: Double
    var detail: String?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(IWTheme.textPrimary)
                Spacer(minLength: 8)
                if let detail { Text(detail).foregroundStyle(IWTheme.textSecondary) }
                Text(Formatters.number_string(fraction * 100, decimals: 0) + tr(" %")).fontWeight(.semibold)
                    .foregroundStyle(IWTheme.textPrimary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
            .font(.footnote.monospacedDigit())
            Arrival { progress in
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(IWTheme.separator)
                        Capsule().fill(color).frame(width: max(fraction > 0 ? 4 : 0, proxy.size.width * fraction * progress))
                    }
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Profil de l'effort

/// Séance comparée aux habitudes, chaque axe étant ramené à sa propre moyenne.
struct EffortRadarPlot: View {
    struct Axis: Identifiable {
        let id: Int
        let title: String
        let color: Color
        /// Rapport à la moyenne : 1 = comme d'habitude.
        let ratio: Double
        let value: String
        let usual: String
    }

    let axes: [Axis]

    /// Seuls les axes mesurés cette fois ET habituellement sont comparables.
    static func axes(values: [Double?], typical: [Double?], unitSystem: UnitSystem) -> [Axis] {
        let kinds: [(String, Color, (Double) -> String)] = [
            (tr("Vitesse"), IWTheme.metricPace, { Formatters.speed_string(kmh: $0, unitSystem: unitSystem) }),
            (tr("Puissance"), IWTheme.metricPower, { Formatters.number_string($0, decimals: 0) + " W" }),
            (tr("FC"), IWTheme.metricHeartRate, { Formatters.number_string($0, decimals: 0) + " bpm" }),
            (tr("Dénivelé +"), IWTheme.metricElevation, { Formatters.number_string($0, decimals: 0) + " m" }),
            (tr("Distance"), IWTheme.metricDistance, { Formatters.distance_string(meters: $0 * 1000, unitSystem: unitSystem) }),
            (tr("Durée"), IWTheme.metricCadence, { Formatters.duration_string(seconds: $0 * 60) })
        ]
        return kinds.indices.compactMap { index in
            guard index < values.count, index < typical.count, let value = values[index], let usual = typical[index],
                  value.isFinite, value >= 0, usual.isFinite, usual > 0 else { return nil }
            return Axis(id: index, title: kinds[index].0, color: kinds[index].1, ratio: value / usual,
                        value: kinds[index].2(value), usual: kinds[index].2(usual))
        }
    }

    private func position(_ index: Int, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = Double(index) * 2 * .pi / Double(axes.count) - .pi / 2
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    private func polygon(_ radius: (Int) -> CGFloat, center: CGPoint) -> Path {
        Path { path in
            for index in axes.indices {
                let point = position(index, radius: radius(index), center: center)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }

    var body: some View {
        // Le bord vaut deux fois l'habitude, ou davantage si une valeur la dépasse.
        let limit = max(2, axes.map(\.ratio).max() ?? 2)
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = min(proxy.size.width * 0.29, proxy.size.height * 0.34)
            ZStack {
                polygon({ _ in radius }, center: center).stroke(IWTheme.separator, lineWidth: 1)
                ForEach(axes.indices, id: \.self) { index in
                    Path { path in
                        path.move(to: center)
                        path.addLine(to: position(index, radius: radius, center: center))
                    }.stroke(IWTheme.separator, lineWidth: 1)
                }
                Arrival { progress in
                    ZStack {
                        polygon({ radius * CGFloat(axes[$0].ratio / limit) }, center: center).fill(IWTheme.accent.opacity(0.18))
                        polygon({ radius * CGFloat(axes[$0].ratio / limit) }, center: center).stroke(IWTheme.accent, lineWidth: 1.5)
                    }
                    .scaleEffect(progress).opacity(progress)
                }
                polygon({ _ in radius / CGFloat(limit) }, center: center)
                    .stroke(IWTheme.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                ForEach(axes.indices, id: \.self) { index in
                    let point = position(index, radius: radius + 30, center: center)
                    VStack(spacing: 0) {
                        Text(axes[index].title).foregroundStyle(axes[index].color)
                        Text(axes[index].value).foregroundStyle(IWTheme.textPrimary).monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .fixedSize()
                    .position(x: min(max(46, point.x), max(46, proxy.size.width - 46)), y: point.y)
                }
            }
        }
        .frame(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Profil de l’effort comparé aux séances habituelles"))
        .accessibilityValue(axes.map { tr("\($0.title) \($0.value), d’habitude \($0.usual)") }.joined(separator: ". "))
    }
}

// MARK: - Cœur

/// Répartition du temps selon la fréquence cardiaque.
struct HeartRateDensityPlot: View {
    let density: [SessionFigures.Density]
    let zones: HeartRateZones
    @State private var selection: Double?

    private var lower: Double { density.first?.x ?? 0 }
    private var upper: Double { max(lower + 1, density.last?.x ?? 1) }
    private var limits: [HeartRateZone] {
        zones.zones.sorted { $0.index < $1.index }.filter { $0.upperBoundBpm > lower && $0.upperBoundBpm < upper }
    }

    private func color(_ index: Int) -> Color { IWTheme.zoneColors[min(4, max(0, index - 1))] }

    /// Dégradé calé sur les bornes de zones réelles, pas sur la largeur du graphique.
    private var gradient: LinearGradient {
        var stops: [Gradient.Stop] = []
        var from = lower
        for zone in zones.zones.sorted(by: { $0.index < $1.index }) where zone.upperBoundBpm > lower && from < upper {
            let to = min(upper, zone.upperBoundBpm)
            stops.append(.init(color: color(zone.index), location: (from - lower) / (upper - lower)))
            stops.append(.init(color: color(zone.index), location: (to - lower) / (upper - lower)))
            from = to
        }
        return LinearGradient(stops: stops.isEmpty ? [.init(color: IWTheme.metricHeartRate, location: 0)] : stops, startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        let total = density.reduce(0) { $0 + $1.weight }
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(density) { point in
                    AreaMark(x: .value(tr("FC"), point.x), y: .value(tr("Fréquence"), point.weight)).opacity(0.3)
                    LineMark(x: .value(tr("FC"), point.x), y: .value(tr("Fréquence"), point.weight)).lineStyle(StrokeStyle(lineWidth: 2))
                }
                .foregroundStyle(gradient)
                ForEach(limits, id: \.index) { zone in
                    RuleMark(x: .value(tr("Borne"), zone.upperBoundBpm))
                        .foregroundStyle(IWTheme.textSecondary.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if let selection { RuleMark(x: .value(tr("Sélection"), selection)).foregroundStyle(IWTheme.textSecondary) }
            }
            .chartXScale(domain: lower...upper)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisTick()
                    AxisValueLabel()
                }
            }
            .chartYAxis(.hidden)
            .inspectChart($selection) { $0.rounded() }
            .iw_draw()
            .frame(height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Répartition de la fréquence cardiaque"))
            .accessibilityValue(density.max { $0.weight < $1.weight }.map { tr("Le plus souvent autour de \(Int($0.x)) bpm") } ?? "")
            ChartSelectionReadout(value: selection.flatMap { bpm in
                density.first { $0.x == bpm }.map { point in
                    tr("\(Int(bpm)) bpm · Z\(zones.zone_index(for_bpm: bpm)) · \(Formatters.number_string(total > 0 ? point.weight / total * 100 : 0, decimals: 1)) % des mesures")
                }
            }, tint: selection.map { color(zones.zone_index(for_bpm: $0)) } ?? .secondary)
        }
    }
}

/// L'anneau se remplit dans le sens des aiguilles d'une montre.
private struct RingArrival: ViewModifier {
    func body(content: Content) -> some View { Arrival(duration: 1.1) { content.clipShape(Sweep(open: $0)) } }
}

/// Temps passé dans chaque zone cardiaque.
struct ZoneRing: View {
    let zoneSeconds: [Int: TimeInterval]
    let zones: [HeartRateZone]

    var body: some View {
        let shown = zones.sorted { $0.index > $1.index }
        let total = shown.reduce(0.0) { $0 + (zoneSeconds[$1.index] ?? 0) }
        VStack(spacing: 12) {
            Chart(shown.filter { (zoneSeconds[$0.index] ?? 0) > 0 }, id: \.index) { zone in
                SectorMark(angle: .value(tr("Durée"), zoneSeconds[zone.index] ?? 0), innerRadius: .ratio(0.76), angularInset: 1.2)
                    .cornerRadius(3)
                    .foregroundStyle(IWTheme.zoneColors[min(4, max(0, zone.index - 1))])
            }
            .chartLegend(.hidden)
            .frame(height: 124)
            .modifier(RingArrival())
            .accessibilityHidden(true)
            ForEach(shown, id: \.index) { zone in
                let seconds = zoneSeconds[zone.index] ?? 0
                ShareBar(title: "Z\(zone.index) · \(zone.title)", fraction: total > 0 ? min(1, seconds / total) : 0,
                         detail: Formatters.duration_string(seconds: seconds), color: IWTheme.zoneColors[min(4, max(0, zone.index - 1))])
            }
        }
    }
}

/// Fréquence cardiaque dans les trois minutes qui suivent l'arrêt.
struct AfterEffortPlot: View {
    let samples: [MetricSample]
    let end: Date
    /// Dernière mesure de la séance ; nil si elle date de plus de 15 s avant l'arrêt.
    let last: Double?
    @State private var selection: Double?

    private func seconds(_ sample: MetricSample) -> Double { sample.timestamp.timeIntervalSince(end) }

    var body: some View {
        let drops = last.map { SessionResponse.recovery(from: $0, end: end, after: samples).sorted { $0.key < $1.key } } ?? []
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Label(tr("Récupération cardiaque"), systemImage: "heart.text.square")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricHeartRate)
                GuideDot(title: tr("Récupération cardiaque"))
            }
            if let last { OverviewRow(title: tr("À l’arrêt"), value: Formatters.number_string(last, decimals: 0) + " bpm") }
            ForEach(drops, id: \.key) { item in
                OverviewRow(title: tr("Après \(item.key) min"), value: (item.value >= 0 ? "−" : "+") + Formatters.number_string(abs(item.value), decimals: 0) + " bpm")
            }
            Chart {
                ForEach(samples, id: \.timestamp) { sample in
                    LineMark(x: .value(tr("Temps"), seconds(sample)), y: .value(tr("FC"), sample.value))
                        .foregroundStyle(IWTheme.metricHeartRate.opacity(0.5))
                    PointMark(x: .value(tr("Temps"), seconds(sample)), y: .value(tr("FC"), sample.value))
                        .foregroundStyle(IWTheme.metricHeartRate).symbolSize(16)
                }
                if let selection { RuleMark(x: .value(tr("Sélection"), selection)).foregroundStyle(IWTheme.textSecondary) }
            }
            .chartXScale(domain: 0...190)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: [0.0, 60, 120, 180]) { value in
                    AxisGridLine()
                    AxisValueLabel { if let seconds = value.as(Double.self) { Text(seconds == 0 ? tr("Arrêt") : "+\(Int(seconds / 60)) min") } }
                }
            }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
            .inspectChart($selection) { x in
                samples.min { abs(seconds($0) - x) < abs(seconds($1) - x) }.map(seconds)
            }
            .iw_draw()
            .frame(height: 140)
            .accessibilityLabel(tr("Fréquence cardiaque après l’arrêt"))
            ChartSelectionReadout(value: selection.flatMap { x in
                samples.first { seconds($0) == x }.map { tr("\(Int($0.value.rounded())) bpm · \(Int(x)) s après l’arrêt") }
            }, tint: IWTheme.metricHeartRate)
            if last == nil {
                Text(tr("La baisse n’est pas calculée : aucune mesure dans les 15 dernières secondes de la séance."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }
}

// MARK: - Splits

/// Écart de chaque kilomètre à l'allure médiane, avec une mesure superposée.
struct SplitsPlot: View {
    enum Overlay: String, CaseIterable, Identifiable {
        case none = "Aucune", heart = "Fréquence cardiaque", power = "Puissance", cadence = "Cadence"
        var id: String { rawValue }
        var color: Color {
            switch self {
            case .none: .clear
            case .heart: IWTheme.metricHeartRate
            case .power: IWTheme.metricPower
            case .cadence: IWTheme.metricCadence
            }
        }
        func value(_ split: SessionSplit) -> Double? {
            let value: Double? = switch self {
            case .none: nil
            case .heart: split.avgHeartRate
            case .power: split.avgPowerW
            case .cadence: split.avgCadence
            }
            return value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }
        func text(_ value: Double) -> String {
            Formatters.number_string(value, decimals: 0) + (self == .heart ? " bpm" : self == .power ? " W" : tr(" pas/min"))
        }
    }

    let splits: [SessionSplit]
    let unitSystem: UnitSystem
    var overlay: Overlay = .heart
    var height: CGFloat = 165
    @State private var selection: Double?

    private var full: [SessionSplit] {
        splits.filter { $0.kind == .kilometer && ($0.paceSecPerKm.map { $0.isFinite && $0 > 0 } ?? false) }
    }

    private func pace(_ value: Double) -> String { Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem) }

    var body: some View {
        let full = self.full
        let paces = full.compactMap(\.paceSecPerKm)
        if let median = RunningMath.median(paces), let best = paces.min() {
            let extent = max(5, paces.map { abs(median - $0) }.max() ?? 5) * 1.1
            let compared = full.compactMap { split in overlay.value(split).map { (split.index, $0) } }
            let range = Self.range(compared.map(\.1))
            let chosen = selection.flatMap { x in full.min { abs(Double($0.index) - x) < abs(Double($1.index) - x) } }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(tr(grouped: "Médiane  \(pace(median))"))
                    Spacer()
                    Text(tr(grouped: "Meilleur  \(pace(best))"))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                Chart {
                    ForEach(full) { split in
                        if let value = split.paceSecPerKm {
                            BarMark(x: .value("Km", Double(split.index)), y: .value(tr("Écart à la médiane"), median - value),
                                    width: .fixed(max(4, min(26, 260 / CGFloat(full.count)))))
                                .cornerRadius(3)
                                .foregroundStyle(value <= median ? IWTheme.metricDistance : IWTheme.metricPace.opacity(0.75))
                                .opacity(chosen == nil || chosen?.index == split.index ? 1 : 0.45)
                        }
                    }
                    // Un km isolé ou parfaitement stable ne fait pas une courbe.
                    if let range, compared.count >= 2 {
                        ForEach(compared, id: \.0) { item in
                            let y = -extent + (item.1 - range.lowerBound) / (range.upperBound - range.lowerBound) * 2 * extent
                            LineMark(x: .value("Km", Double(item.0)), y: .value(tr("Mesure superposée"), y))
                                .foregroundStyle(overlay.color)
                            PointMark(x: .value("Km", Double(item.0)), y: .value(tr("Mesure superposée"), y))
                                .foregroundStyle(overlay.color).symbolSize(18)
                        }
                    }
                    RuleMark(y: .value(tr("Médiane"), 0)).foregroundStyle(IWTheme.textSecondary.opacity(0.5))
                }
                .chartXScale(domain: 0.5...(Double(full.last?.index ?? 1) + 0.5))
                .chartYScale(domain: -extent...extent)
                .chartXAxis {
                    AxisMarks(values: ticks(full)) { value in
                        AxisValueLabel { if let x = value.as(Double.self) { Text("\(Int(x))") } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: [-extent * 0.9, 0, extent * 0.9]) { value in
                        AxisValueLabel { if let y = value.as(Double.self) { Text(pace(median - y)) } }
                    }
                    if let range, compared.count >= 2 {
                        AxisMarks(position: .trailing, values: [-extent, 0, extent]) { value in
                            AxisValueLabel {
                                if let y = value.as(Double.self) {
                                    Text(overlay.text(range.lowerBound + (y + extent) / (2 * extent) * (range.upperBound - range.lowerBound)))
                                        .foregroundStyle(overlay.color)
                                }
                            }
                        }
                    }
                }
                .inspectChart($selection) { x in
                    full.min { abs(Double($0.index) - x) < abs(Double($1.index) - x) }.map { Double($0.index) }
                }
                .iw_draw()
                .frame(height: height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Allure de chaque kilomètre"))
                .accessibilityValue(tr(grouped: "Médiane \(pace(median)), meilleur kilomètre \(pace(best))"))
                ChartSelectionReadout(value: chosen.map(readout), tint: IWTheme.metricDistance)
                if overlay != .none, compared.count >= 2 {
                    Label(tr(stored: overlay.rawValue), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.caption).foregroundStyle(overlay.color)
                }
            }
        } else {
            UnavailableNote(message: tr("Aucun kilomètre complet dont le temps soit connu."), systemImage: "chart.bar.xaxis",
                            unlock: tr("enregistrer la distance pendant la séance, sur au moins 1 km."))
        }
    }

    private static func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max(), high > low else { return nil }
        let margin = (high - low) * 0.1
        return (low - margin)...(high + margin)
    }

    private func ticks(_ splits: [SessionSplit]) -> [Double] {
        let step = max(1, Int((Double(splits.count) / 8).rounded(.up)))
        return splits.enumerated().filter { ($0.offset + 1) % step == 0 || splits.count <= 8 }.map { Double($0.element.index) }
    }

    private func readout(_ split: SessionSplit) -> String {
        var parts = ["Km \(split.index)"]
        if let value = split.paceSecPerKm { parts.append(pace(value)) }
        if let heart = split.avgHeartRate { parts.append(Overlay.heart.text(heart)) }
        if let power = split.avgPowerW { parts.append(Overlay.power.text(power)) }
        return parts.joined(separator: " · ")
    }
}

/// Première et seconde moitié, chacune à sa valeur réelle.
struct HalfComparisonPlot: View {
    let first: String
    let second: String
    let firstBetter: Bool
    /// Part de chaque barre, relative à la meilleure moitié.
    let fractions: (Double, Double)

    var body: some View {
        VStack(spacing: 10) {
            row(tr("1ʳᵉ moitié"), first, fractions.0, firstBetter)
            row(tr("2ᵉ moitié"), second, fractions.1, !firstBetter)
        }
    }

    private func row(_ title: String, _ value: String, _ fraction: Double, _ better: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(IWTheme.textSecondary)
                Spacer()
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .font(.subheadline)
            GeometryReader { proxy in
                Capsule().fill(better ? IWTheme.metricElevation : IWTheme.metricPace.opacity(0.7))
                    .frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Énergie

struct EnergyHistoryPlot: View {
    let points: [SessionFigures.Energy]
    let start: Date
    let end: Date
    let cumulative: Bool
    @State private var selection: Date?

    private var chosen: SessionFigures.Energy? {
        selection.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(points) { point in
                    if cumulative {
                        AreaMark(x: .value(tr("Heure"), point.date), y: .value("kcal", point.value), series: .value(tr("Bloc"), point.block))
                            .foregroundStyle(IWTheme.metricPace.opacity(0.18))
                    }
                    LineMark(x: .value(tr("Heure"), point.date), y: .value("kcal", point.value), series: .value(tr("Bloc"), point.block))
                        .foregroundStyle(IWTheme.metricPace)
                    if points.count < 40, !cumulative {
                        PointMark(x: .value(tr("Heure"), point.date), y: .value("kcal", point.value)).foregroundStyle(IWTheme.metricPace).symbolSize(12)
                    }
                }
                if let chosen { RuleMark(x: .value(tr("Sélection"), chosen.date)).foregroundStyle(IWTheme.textSecondary) }
            }
            .chartXScale(domain: start...max(start.addingTimeInterval(1), end))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.locale(.app).hour().minute()) } }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
            .inspectChart($selection)
            .iw_draw()
            .frame(height: 180)
            .accessibilityLabel(cumulative ? tr("Énergie active cumulée") : tr("Dépense active par minute"))
            ChartSelectionReadout(value: chosen.map {
                Formatters.number_string($0.value, decimals: cumulative ? 0 : 1) + (cumulative ? " kcal · " : " kcal/min · ")
                    + $0.date.text(date: .omitted, time: .shortened)
            }, tint: IWTheme.metricPace)
        }
    }
}

struct EnergyHeartPlot: View {
    let points: [SessionFigures.HeartEnergy]
    @State private var selection: Double?

    /// Dépense moyenne mesurée autour de la fréquence choisie (± 2 bpm).
    private func mean(_ bpm: Double) -> Double? {
        RunningMath.mean(points.filter { abs($0.heart - bpm) <= 2 }.map(\.rate))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(points) { point in
                    PointMark(x: .value(tr("FC (bpm)"), point.heart), y: .value("kcal/min", point.rate))
                        .foregroundStyle(IWTheme.metricPace.opacity(0.55)).symbolSize(12)
                }
                if let selection { RuleMark(x: .value(tr("Sélection"), selection)).foregroundStyle(IWTheme.textSecondary) }
            }
            .chartXScale(domain: .automatic(includesZero: false))
            .chartXAxisLabel("bpm").chartYAxisLabel("kcal/min")
            .inspectChart($selection) { x in points.min { abs($0.heart - x) < abs($1.heart - x) }?.heart.rounded() }
            .iw_draw()
            .frame(height: 180)
            .accessibilityLabel(tr("Dépense selon la fréquence cardiaque"))
            ChartSelectionReadout(value: selection.flatMap { bpm in
                mean(bpm).map { tr("\(Int(bpm)) bpm · \(Formatters.number_string($0, decimals: 1)) kcal/min en moyenne") }
            }, tint: IWTheme.metricPace)
        }
    }
}

// MARK: - Puissance

struct PowerDistributionPlot: View {
    let bins: [PowerProfile.Bin]
    @State private var selection: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(bins) { bin in
                    BarMark(x: .value(tr("Puissance"), bin.watts + 12.5), y: .value(tr("Durée"), bin.seconds / 60), width: .fixed(max(4, min(14, 280 / CGFloat(max(1, bins.count))))))
                        .cornerRadius(3)
                        .foregroundStyle(IWTheme.metricPower)
                        .opacity(selection == nil || bin.watts == selection ? 1 : 0.45)
                }
            }
            .chartYAxisLabel("min").chartXAxisLabel("W")
            .inspectChart($selection) { x in bins.min { abs($0.watts + 12.5 - x) < abs($1.watts + 12.5 - x) }?.watts }
            .iw_draw()
            .frame(height: 180)
            .accessibilityLabel(tr("Temps passé à chaque puissance"))
            ChartSelectionReadout(value: bins.first { $0.watts == selection }.map {
                "\(Int($0.watts))–\(Int($0.watts) + 25) W · " + Formatters.duration_string(seconds: $0.seconds)
            }, tint: IWTheme.metricPower)
        }
    }
}

/// Meilleure puissance moyenne tenue selon la durée, en échelle logarithmique.
struct PowerCurvePlot: View {
    let efforts: [PowerProfile.Effort]
    @State private var selection: Double?

    static func label(_ seconds: Double) -> String {
        if seconds < 60 { return "\(Int(seconds.rounded())) s" }
        let minutes = Int((seconds / 60).rounded())
        return minutes < 120 ? "\(minutes) min" : tr("\(minutes / 60) h")
    }

    private var ticks: [Double] {
        var result: [Double] = []
        for effort in efforts.sorted(by: { $0.seconds < $1.seconds }) {
            let x = log10(effort.seconds)
            if result.last.map({ x - $0 >= 0.5 }) ?? true { result.append(x) }
        }
        return result
    }

    var body: some View {
        let chosen = efforts.first { log10($0.seconds) == selection }
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(efforts) { effort in
                    LineMark(x: .value(tr("Durée"), log10(effort.seconds)), y: .value(tr("Puissance"), effort.watts))
                    PointMark(x: .value(tr("Durée"), log10(effort.seconds)), y: .value(tr("Puissance"), effort.watts))
                        .symbolSize(chosen?.seconds == effort.seconds ? 70 : 24)
                }
                .foregroundStyle(IWTheme.metricPower)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    AxisGridLine()
                    AxisValueLabel { if let x = value.as(Double.self) { Text(Self.label(pow(10, x))) } }
                }
            }
            .chartYAxisLabel("W")
            .inspectChart($selection) { x in
                efforts.map { log10($0.seconds) }.min { abs($0 - x) < abs($1 - x) }
            }
            .iw_draw()
            .frame(height: 190)
            .accessibilityLabel(tr("Meilleure puissance moyenne selon la durée"))
            ChartSelectionReadout(value: chosen.map {
                tr("\(Self.label($0.seconds)) · \(Formatters.number_string($0.watts, decimals: 0)) W en moyenne")
            }, tint: IWTheme.metricPower)
        }
    }
}

// MARK: - Signal GPS

struct AccuracyPlot: View {
    let figures: SessionFigures
    @State private var selection: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let median = figures.accuracyMedian {
                OverviewRow(title: tr("Précision médiane"), value: "± " + Formatters.number_string(median, decimals: 1) + " m")
            }
            Chart {
                ForEach(figures.accuracyDensity) { point in
                    AreaMark(x: .value(tr("Précision (m)"), point.x), y: .value(tr("Densité"), point.weight))
                        .foregroundStyle(IWTheme.metricDistance.opacity(0.2))
                    LineMark(x: .value(tr("Précision (m)"), point.x), y: .value(tr("Densité"), point.weight))
                        .foregroundStyle(IWTheme.metricDistance)
                }
                if let median = figures.accuracyMedian {
                    RuleMark(x: .value(tr("Médiane"), median)).foregroundStyle(IWTheme.textSecondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if let selection { RuleMark(x: .value(tr("Sélection"), selection)).foregroundStyle(IWTheme.accent) }
            }
            .chartYAxis(.hidden)
            .inspectChart($selection)
            .iw_draw()
            .frame(height: 140)
            .accessibilityLabel(tr("Répartition de la précision des positions"))
            ChartSelectionReadout(value: selection.map { "± " + Formatters.number_string($0, decimals: 1) + " m" }, tint: IWTheme.metricDistance)
            Text(tr(grouped: "Marge d’erreur annoncée par le GPS sur \(figures.accuracyCount) positions. Plus elle est faible, plus le tracé est fiable."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

// MARK: - Météo et sommeil

struct WeatherSummary: View {
    let weather: WeatherSnapshot
    var exposure: WindExposure? = nil

    private var tiles: [(String, String, String)] {
        func number(_ value: Double, _ unit: String, _ decimals: Int = 0) -> String { Formatters.number_string(value, decimals: decimals) + unit }
        var result = [(tr("Température"), "thermometer.medium", number(weather.temperatureCelsius, " °C"))]
        // Sans ressenti fourni, la source recopie la température : rien de plus à montrer.
        if weather.apparentTemperatureCelsius != weather.temperatureCelsius {
            result.append((tr("Ressenti"), "thermometer.variable", number(weather.apparentTemperatureCelsius, " °C")))
        }
        if let humidity = weather.humidity { result.append((tr("Humidité"), "humidity", number(humidity * 100, tr(" %")))) }
        if let wind = weather.windSpeedMs { result.append((tr("Vent"), "wind", number(wind * 3.6, " km/h"))) }
        if let gust = weather.windGustMs { result.append((tr("Rafales"), "wind.circle", number(gust * 3.6, " km/h"))) }
        if let rain = weather.precipitationIntensityMmH, rain > 0 { result.append((tr("Pluie"), "cloud.rain", number(rain, " mm/h", 1))) }
        if let pressure = weather.pressureHpa { result.append((tr("Pression"), "gauge.medium", number(pressure, " hPa"))) }
        if let uv = weather.uvIndex { result.append(("UV", "sun.max", number(uv, ""))) }
        return result
    }

    var body: some View {
        HStack(spacing: 12) {
            WeatherGlyph(symbol: weather.displaySymbol).font(.system(size: 34)).frame(width: 46, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(weather.condition?.label ?? tr("Ciel non renseigné")).font(.headline).foregroundStyle(IWTheme.textPrimary)
                Text(tr(grouped: "Relevée à \(weather.observedAt.text(date: .omitted, time: .shortened))"))
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), alignment: .leading)], alignment: .leading, spacing: 12) {
            ForEach(tiles, id: \.0) { tile in
                VStack(alignment: .leading, spacing: 3) {
                    Label(tile.0, systemImage: tile.1).font(.caption).foregroundStyle(IWTheme.textSecondary)
                    Text(tile.2).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        if let exposure { WindExposureRow(exposure: exposure) }
        Text(weather.source.label).font(.caption).foregroundStyle(IWTheme.textSecondary)
    }
}

/// Résumé d'une nuit : seules les mesures réellement prises apparaissent.
struct NightSummary: View {
    let detail: NightDetail

    private struct Vital: Identifiable {
        let id: String
        let value: String
        let unit: String
        let guide: MetricGuide
    }

    /// Moyennes de la nuit, sur une seule ligne. Une mesure absente n'occupe pas de place.
    private var vitals: [Vital] {
        func mean(_ name: String, _ samples: [MetricSample], _ unit: String, _ guide: MetricGuide, _ decimals: Int = 0) -> Vital? {
            average(samples).map { Vital(id: name, value: Formatters.number_string($0, decimals: decimals), unit: unit, guide: guide) }
        }
        return [mean(tr("FC"), detail.heartRateSamples, "bpm", .sleepHeart), mean(tr("VFC"), detail.hrvSdnnSamples, "ms", .variability),
                mean(tr("Respiration"), detail.respiratoryRateSamples, "/min", .breathing, 1), mean("SpO₂", detail.oxygenSamples, "%", .oxygen)].compactMap { $0 }
    }

    private func average(_ samples: [MetricSample]) -> Double? { RunningMath.mean(samples.map(\.value).filter(\.isFinite)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !detail.segments.isEmpty {
                HypnogramChart(segments: detail.segments, episodeStart: detail.report.episodeStart, episodeEnd: detail.report.episodeEnd)
            }
            // Durée, phases et réveils sont portés par le graphique ; en toutes lettres sans stades.
            if detail.segments.isEmpty {
                OverviewRow(title: tr("Durée du sommeil"), value: Formatters.duration_string(seconds: detail.report.totalSleepSeconds))
            }
            HStack(alignment: .top, spacing: 6) {
                ForEach(vitals) { vital in
                    GuidedArea(title: vital.id, value: "\(vital.value) \(vital.unit)", guide: vital.guide) {
                        VStack(spacing: 2) {
                            (Text(vital.value).font(.headline).foregroundStyle(IWTheme.textPrimary)
                                + Text("\u{00A0}" + vital.unit).font(.caption2).foregroundStyle(IWTheme.textSecondary)).monospacedDigit()
                            HStack(spacing: 2) {
                                Text(vital.id).font(.caption)
                                Image(systemName: "info.circle").font(.system(size: 9)).accessibilityHidden(true)
                            }
                            .foregroundStyle(IWTheme.textSecondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.top, 4)
            .accessibilityIdentifier("night-vitals")
        }
    }
}
