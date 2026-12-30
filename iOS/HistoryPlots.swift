import SwiftUI
import Charts
import iWorkoutShared

/// Valeur d'un jour, d'une semaine ou d'un mois.
struct PeriodBar: Identifiable, Equatable, Sendable {
    let date: Date
    let value: Double
    var id: Date { date }
}

/// Barres par période sur un vrai axe de dates : un jour sans séance reste visible.
struct PeriodBarChart: View {
    let bars: [PeriodBar]
    let unit: Calendar.Component
    let tint: Color
    let format: (Double) -> String
    var height: CGFloat = 160
    var identifier = "period-bars"
    /// Dernière barre en cours : exclue de la moyenne.
    var currentIsPartial = false
    var showsMean = true
    /// Valeurs en heures : graduations « 30 min », « 1 h 30 ».
    var isDuration = false
    @State private var selection: Date?

    private var selected: PeriodBar? {
        guard let selection else { return nil }
        return bars.last { $0.date <= selection } ?? bars.first
    }
    private var mean: Double? {
        guard showsMean else { return nil }
        // Les mois d'avant la première course ne sont pas des mois sans course.
        let complete = (currentIsPartial ? bars.dropLast() : bars[...]).drop { $0.value == 0 }
        return complete.count >= 2 ? complete.reduce(0) { $0 + $1.value } / Double(complete.count) : nil
    }

    var body: some View {
        // Lus une fois : la barre touchée était recherchée de nouveau pour chaque barre.
        let selected = self.selected, fill = self.fill, readout = self.readout
        VStack(alignment: .leading, spacing: 6) {
            Text(readout)
                .font(IWTheme.labelMedium()).monospacedDigit()
                .foregroundStyle(selected == nil ? IWTheme.textSecondary : IWTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.75)
            Chart {
                ForEach(bars) { bar in
                    BarMark(x: .value(tr("Période"), bar.date, unit: unit), y: .value(tr("Valeur"), bar.value), width: .ratio(IWTheme.isLiquid ? 0.54 : 0.66))
                        .foregroundStyle(fill.opacity(selected == nil || selected?.date == bar.date ? 1 : 0.4))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: IWTheme.isLiquid || IWTheme.isEditorial ? 5 : 3, topTrailingRadius: IWTheme.isLiquid || IWTheme.isEditorial ? 5 : 3))
                }
                if let mean, mean > 0 {
                    RuleMark(y: .value(tr("Moyenne"), mean))
                        .foregroundStyle(IWTheme.textSecondary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartXAxis {
                // Un libellé par barre, vide au besoin : le système centre chacun entre deux libellés présents.
                AxisMarks(values: marks) { value in
                    AxisValueLabel(centered: true, collisionResolution: .disabled) {
                        Text(bars.indices.contains(value.index) && value.index % step == 0 ? label(bars[value.index].date) : " ")
                            .font(.caption2).foregroundStyle(IWTheme.textSecondary).fixedSize()
                    }
                }
            }
            .chartYAxis {
                if isDuration {
                    AxisMarks(position: .trailing, values: Formatters.hour_ticks(max: bars.map(\.value).max() ?? 0)) { level($0) }
                } else {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { level($0) }
                }
            }
            .inspectChart($selection)
            .iw_draw(rising: true)
            .id(bars.first?.date)
            .frame(height: height)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(readout)
        }
        .onChange(of: bars) {
            selection = nil
        }
    }

    @AxisMarkBuilder private func level(_ value: AxisValue) -> some AxisMark {
        AxisGridLine().foregroundStyle(IWTheme.separator)
        AxisValueLabel {
            if let raw = value.as(Double.self) {
                Text(isDuration ? Formatters.short_hours(raw) : Formatters.number_string(raw, decimals: raw < 10 && raw != raw.rounded() ? 1 : 0))
                    .font(.caption2).foregroundStyle(IWTheme.textSecondary).lineLimit(1).fixedSize()
            }
        }
    }

    private var fill: AnyShapeStyle {
        IWTheme.isLiquid ? AnyShapeStyle(LinearGradient(colors: [tint, tint.opacity(0.45)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(tint)
    }

    private var readout: String {
        if let selected { return "\(period(selected.date)) · \(format(selected.value))" }
        return mean.map { tr("Moyenne · \(format($0))") } ?? tr("Touche une barre pour lire sa valeur")
    }

    /// Début de chaque barre, puis fin de la dernière, pour centrer aussi son libellé.
    private var marks: [Date] {
        let dates = bars.map(\.date)
        guard let last = dates.last, let end = Calendar.current.dateInterval(of: unit, for: last)?.end else { return dates }
        return dates + [end]
    }

    /// Une barre sur `step` porte un libellé.
    private var step: Int {
        bars.count <= 8 || (unit == .month && bars.count <= 12) ? 1 : unit == .day ? 7 : max(1, Int((Double(bars.count) / 8).rounded(.up)))
    }

    private func label(_ date: Date) -> String {
        switch unit {
        case .month: return date.formatted(.dateTime.locale(.app).month(bars.count > 6 ? .narrow : .abbreviated))
        case .day where bars.count <= 8: return date.formatted(.dateTime.locale(.app).weekday(.abbreviated))
        default: return date.formatted(.dateTime.locale(.app).day().month(.defaultDigits))
        }
    }

    private func period(_ date: Date) -> String {
        switch unit {
        case .month: return date.formatted(.dateTime.locale(.app).month(.wide).year())
        case .weekOfYear: return tr("Semaine du \(date.formatted(.dateTime.locale(.app).day().month(.wide)))")
        default: return date.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide))
        }
    }
}

/// Graduations d'allure rondes : jamais « 5'50" » puis « 6'40" ».
enum PaceTicks {
    static func values(_ low: Double, _ high: Double) -> [Double] {
        let span = max(1, high - low)
        let step = [5.0, 10, 15, 30, 60, 120, 300, 600].first { span / $0 <= 4.5 } ?? (span / 4 / 600).rounded(.up) * 600
        return Array(stride(from: (low / step).rounded(.up) * step, through: high + 0.001, by: step))
    }
}

/// Mesure datée, une par séance.
struct DatedValue: Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let value: Double
}

extension DatedValue {
    /// Mesure d'un jour, sans séance. L'identifiant vient de la date : tiré au hasard à chaque affichage,
    /// il faisait redessiner toute la courbe et effaçait la valeur lue sous le doigt.
    init(date: Date, value: Double) {
        let bits = date.timeIntervalSinceReferenceDate.bitPattern.bigEndian
        let half = withUnsafeBytes(of: bits) { Array($0) }
        self.init(id: UUID(uuid: (half[0], half[1], half[2], half[3], half[4], half[5], half[6], half[7], 0, 0, 0, 0, 0, 0, 0, 0)), date: date, value: value)
    }
}

/// Mesures par séance et moyenne mobile sur 28 jours. Les points restent visibles :
/// la courbe ne remplace pas les données.
struct TrendPlot: View {
    let values: [DatedValue]
    let average: [PeriodBar]
    let tint: Color
    let format: (Double) -> String
    var tick: ((Double) -> String)? = nil
    /// Allure : la valeur la plus basse est la meilleure et se place en haut.
    var reversed = false
    /// Dates couvertes par l'axe ; sans elle, l'étendue des mesures.
    var period: ClosedRange<Date>? = nil
    private var ticks: [Double] {
        let all = values.map(\.value) + average.map(\.value)
        guard let low = all.min(), let high = all.max() else { return [] }
        return reversed ? PaceTicks.values(low, high) : []
    }
    /// Étendue des valeurs : une plage étroite demande des décimales, sinon la même graduation se répète.
    private var decimals: Int {
        let all = values.map(\.value) + average.map(\.value)
        guard let low = all.min(), let high = all.max() else { return 0 }
        return Formatters.axis_decimals(span: high - low)
    }
    var height: CGFloat = 150
    var identifier = "trend-plot"
    @State private var selection: Date?

    /// Sans mesure par séance, la courbe elle-même se lit au toucher.
    private var selected: PeriodBar? {
        guard let selection else { return nil }
        let points = values.isEmpty ? average : values.map { PeriodBar(date: $0.date, value: $0.value) }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    /// Moyenne mobile pondérée de demi-vie 14 jours. Un point par jour : deux séances le même
    /// jour feraient tomber la courbe à la verticale.
    static func average(_ values: [DatedValue], calendar: Calendar = .current) -> [PeriodBar] {
        guard values.count >= 4 else { return [] }
        var sum = 0.0, weight = 0.0, previous: Date?, result: [PeriodBar] = []
        for item in values {
            let decay = previous.map { pow(0.5, item.date.timeIntervalSince($0) / (14 * 86_400)) } ?? 1
            sum = sum * decay + item.value
            weight = weight * decay + 1
            if let previous, calendar.isDate(previous, inSameDayAs: item.date) { result.removeLast() }
            result.append(PeriodBar(date: item.date, value: sum / weight))
            previous = item.date
        }
        return result
    }

    /// Période affichée, ou étendue des mesures.
    private var span: ClosedRange<Date> {
        let all = values.map(\.date) + average.map(\.date)
        let first = all.min() ?? .now, last = all.max() ?? .now
        let range = period ?? first...last
        // Une marge évite de couper le premier et le dernier point.
        let margin = max(3_600, range.upperBound.timeIntervalSince(range.lowerBound) * 0.015)
        return range.lowerBound.addingTimeInterval(-margin)...range.upperBound.addingTimeInterval(margin)
    }

    private var dateFormat: Date.FormatStyle {
        span.upperBound.timeIntervalSince(span.lowerBound) > 150 * 86_400 ? .dateTime.locale(.app).month(.abbreviated) : .dateTime.locale(.app).day().month(.abbreviated)
    }

    var body: some View {
        let selected = self.selected, ticks = self.ticks, readout = self.readout
        VStack(alignment: .leading, spacing: 6) {
            Text(readout).font(IWTheme.labelMedium()).monospacedDigit()
                .foregroundStyle(selected == nil ? IWTheme.textSecondary : IWTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.75)
            Chart {
                ForEach(values) { item in
                    PointMark(x: .value(tr("Date"), item.date), y: .value(tr("Valeur"), item.value))
                        .foregroundStyle(tint.opacity(average.isEmpty ? 1 : 0.35)).symbolSize(average.isEmpty ? 40 : 18)
                }
                ForEach(average) { item in
                    LineMark(x: .value(tr("Date"), item.date), y: .value(tr("Valeur"), item.value))
                        .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if let selected {
                    RuleMark(x: .value(tr("Date"), selected.date)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value(tr("Date"), selected.date), y: .value(tr("Valeur"), selected.value)).foregroundStyle(tint).symbolSize(70)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: reversed))
            .chartXScale(domain: span)
            .iw_draw()
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) { Text(date, format: dateFormat).font(.caption2).foregroundStyle(IWTheme.textSecondary) }
                    }
                }
            }
            .chartYAxis {
                let decimals = self.decimals
                if ticks.isEmpty {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { level($0, decimals) }
                } else {
                    AxisMarks(position: .trailing, values: ticks) { level($0, decimals) }
                }
            }
            .inspectChart($selection)
            .frame(height: height)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(readout)
        }
        .onChange(of: values) { selection = nil }
    }

    @AxisMarkBuilder private func level(_ value: AxisValue, _ decimals: Int) -> some AxisMark {
        AxisGridLine().foregroundStyle(IWTheme.separator)
        AxisValueLabel {
            if let raw = value.as(Double.self) { Text(tick?(raw) ?? Formatters.number_string(raw, decimals: decimals)).font(.caption2).foregroundStyle(IWTheme.textSecondary).lineLimit(1).fixedSize() }
        }
    }

    private var readout: String {
        if let selected {
            return "\(selected.date.formatted(.dateTime.locale(.app).day().month(.wide).year())) · \(format(selected.value))"
        }
        return average.last.map { tr("Tendance récente · \(format($0.value))") } ?? tr("\(values.count) séances, touche un point pour le lire")
    }
}

/// Fond et fatigue sur le même axe, puis leur différence sur un tracé séparé.
struct LoadPlot: View {
    let days: [TrainingLoad.Day]
    var reliableFrom: Date? = nil
    var showsForm = true
    /// Durée demandée, en jours. L'axe la couvre même si l'historique lisible est plus court :
    /// sans cela, trois durées différentes montraient la même courbe.
    var span: Int? = nil
    @State private var selection: Date?

    private var range: ClosedRange<Date> {
        let last = days.last?.date ?? Date(), first = days.first?.date ?? last
        let start = span.flatMap { Calendar.current.date(byAdding: .day, value: 1 - $0, to: last) }
        return min(first, start ?? first)...max(last, first.addingTimeInterval(86_400))
    }

    private var selected: TrainingLoad.Day? {
        guard let selection else { return days.last }
        return days.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selected {
                HStack(alignment: .top, spacing: 14) {
                    value(tr("Fond · 42 j"), selected.fitness, IWTheme.seriesFitness)
                    value(tr("Fatigue · 7 j"), selected.fatigue, IWTheme.seriesFatigue)
                    value(tr("Forme"), selected.form, nil)
                    Spacer(minLength: 0)
                    Text(selected.date, format: .dateTime.locale(.app).day().month(.abbreviated)).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            Chart {
                ForEach(days) { day in
                    LineMark(x: .value(tr("Date"), day.date), y: .value(tr("Charge"), day.fitness), series: .value(tr("Série"), tr("Fond")))
                        .foregroundStyle(IWTheme.seriesFitness)
                    LineMark(x: .value(tr("Date"), day.date), y: .value(tr("Charge"), day.fatigue), series: .value(tr("Série"), tr("Fatigue")))
                        .foregroundStyle(IWTheme.seriesFatigue)
                }
                if let reliableFrom, let first = days.first?.date, reliableFrom > first {
                    RectangleMark(xStart: .value(tr("Début"), first), xEnd: .value(tr("Fin"), reliableFrom))
                        .foregroundStyle(IWTheme.separator.opacity(0.35))
                }
                if selection != nil, let selected {
                    RuleMark(x: .value(tr("Date"), selected.date)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .lineStyleForLoad()
            .chartXScale(domain: range)
            .chartXAxis { axis(labels: !showsForm) }
            .chartYAxis { levels }
            .inspectChart($selection)
            .iw_draw()
            .frame(height: 150)
            .accessibilityIdentifier("load-plot")
            .accessibilityLabel(summary)
            if showsForm {
                Chart {
                    ForEach(days) { day in
                        AreaMark(x: .value(tr("Date"), day.date), yStart: .value(tr("Zéro"), 0), yEnd: .value(tr("Forme"), day.form))
                            .foregroundStyle(IWTheme.textSecondary.opacity(0.25))
                        LineMark(x: .value(tr("Date"), day.date), y: .value(tr("Forme"), day.form)).foregroundStyle(IWTheme.textSecondary)
                    }
                    RuleMark(y: .value(tr("Équilibre"), 0)).foregroundStyle(IWTheme.textSecondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1))
                    if selection != nil, let selected {
                        RuleMark(x: .value(tr("Date"), selected.date)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXScale(domain: range)
                .chartXAxis { axis(labels: true) }
                .chartYAxis { levels }
                .inspectChart($selection)
                .iw_draw()
                .frame(height: 84)
                .padding(.top, 8)
                .accessibilityLabel(tr(grouped: "Forme : fond moins fatigue. \(selected.map { Formatters.number_string($0.form, decimals: 0) } ?? "")"))
            }
            if let span, days.count < span, let first = days.first?.date {
                Text(tr(grouped: "L’historique lu dans Santé commence le \(first.formatted(.dateTime.locale(.app).day().month(.wide).year()))."))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            if let reliableFrom, let first = days.first?.date, reliableFrom > first {
                Text(tr("Zone grisée : moins de 42 jours d’historique, les moyennes ne sont pas encore stables."))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private var summary: String {
        guard let selected else { return tr("Aucune charge") }
        return tr("Fond \(Int(selected.fitness)), fatigue \(Int(selected.fatigue)), forme \(Int(selected.form))")
    }

    private func value(_ title: String, _ value: Double, _ color: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let color { Capsule().fill(color).frame(width: 12, height: 3) }
                Text(title).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            Text(Formatters.number_string(value, decimals: 0)).font(IWTheme.cardValue()).foregroundStyle(IWTheme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func axis(labels: Bool) -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(IWTheme.separator.opacity(0.6))
            if labels {
                AxisValueLabel {
                    if let date = value.as(Date.self) { Text(date, format: .dateTime.locale(.app).day().month(.abbreviated)).font(.caption2).foregroundStyle(IWTheme.textSecondary) }
                }
            }
        }
    }

    private var levels: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
            AxisGridLine().foregroundStyle(IWTheme.separator)
            AxisValueLabel().font(.caption2).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

private extension View {
    func lineStyleForLoad() -> some View { chartLegend(.hidden) }
}

/// Répartition en trois intensités, avec valeurs lisibles sans la couleur.
struct IntensityBar: View {
    let values: [Double]
    let labels: [String]
    let detail: (Double) -> String

    var body: some View {
        let total = values.reduce(0, +)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(values.indices, id: \.self) { index in
                        if values[index] > 0 {
                            RoundedRectangle(cornerRadius: 4).fill(IWTheme.intensityColors[index])
                                .frame(width: max(3, (proxy.size.width - 4) * values[index] / max(total, 1)))
                        }
                    }
                }
            }
            .frame(height: 9)
            .iw_draw()
            .accessibilityHidden(true)
            ForEach(values.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    Circle().fill(IWTheme.intensityColors[index]).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(labels[index]).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    Spacer()
                    Text("\(Formatters.number_string(total > 0 ? 100 * values[index] / total : 0, decimals: 0)) % · \(detail(values[index]))")
                        .font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
