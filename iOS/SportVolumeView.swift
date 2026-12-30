import Charts
import SwiftUI
import iWorkoutShared

/// Volume par sport, comparé à la période précédente. L'ancienne période est toujours à gauche,
/// dans les totaux comme dans les barres. Les kilomètres à pied de la journée d'abord, puis les sports par temps passé.
struct SportVolumeView: View {
    @Environment(PhoneAppModel.self) private var model
    @State var period: SportVolume.Period = .year
    @State private var volumes: [SportVolume]?

    private struct Request: Equatable { let period: SportVolume.Period, revision: Int }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Picker(tr("Période"), selection: $period) {
                    ForEach(SportVolume.Period.allCases) { Text(tr(stored: $0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(subtitle).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                if period == .year || period == .rolling, !model.daily_walking.isEmpty { DailyWalkingCard(months: model.daily_walking) }
                if let volumes, !volumes.isEmpty {
                    let span = SportVolume.span(period, now: Date())
                    ForEach(volumes) { SportVolumeCard(volume: $0, span: span, comparesToDate: period == .year || period == .month) }
                } else if volumes == nil || (!model.statistics_catalog_loaded && !model.statistics_catalog_failed) {
                    ChartSkeleton(height: 190, label: tr("Lecture de l’historique"))
                } else {
                    UnavailableNote(message: tr("Aucune activité sur ces deux périodes."), systemImage: "figure.run", unlock: tr("choisir une période plus longue."))
                }
            }
            .padding(IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(tr("Volume par sport")).navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh_daily_walking() }
        .task(id: Request(period: period, revision: model.volume_revision)) {
            let activities = model.volume_activities, period = self.period
            let result = await Task.detached(priority: .userInitiated) { SportVolume.compute(activities, period: period) }.value
            if !Task.isCancelled { volumes = result }
        }
    }

    private var subtitle: String {
        switch period {
        case .week: tr("Cette semaine et la précédente")
        case .month: tr("Ce mois et le précédent")
        case .year: tr("Depuis le 1er janvier, comparé à l’année dernière")
        case .rolling: tr("12 derniers mois, comparés aux 12 précédents")
        }
    }

    static func icon(_ sport: String) -> String {
        let value = sport.lowercased()
        if value.contains("marche") { return "figure.walk" }
        if value.contains("randonnée") { return "figure.hiking" }
        if value.contains("cycl") || value.contains("vélo") { return "figure.outdoor.cycle" }
        if value.contains("renforcement") || value.contains("muscul") || value.contains("fonctionnel") { return "dumbbell.fill" }
        if value.contains("natation") { return "figure.pool.swim" }
        if value.contains("yoga") { return "figure.yoga" }
        if value.contains("course") { return "figure.run" }
        return "figure.mixed.cardio"
    }
}

private struct SportVolumeCard: View {
    @Environment(PhoneAppModel.self) private var model
    let volume: SportVolume
    let span: SportVolume.Span
    let comparesToDate: Bool
    @State private var selected: Int?

    private var bucket: SportVolume.Bucket? { selected.flatMap { index in volume.buckets.first { $0.id == index } } }

    private func amount(_ value: Double) -> Double { volume.usesDistance ? model.units.length(value) : value / 3_600 }
    private var unit: String { volume.usesDistance ? model.units.lengthUnit : "h" }
    private func text(_ value: Double) -> String {
        let number = amount(value)
        return "\(model.units.number(number, number >= 100 || number == 0 ? 0 : 1)) \(unit)"
    }

    var body: some View {
        SectionCard(title: tr(stored: volume.sport), systemImage: SportVolumeView.icon(volume.sport), tint: IWTheme.accent) {
            Text(bucket.map { tr("\(Self.period($0, span)) · comparé") } ?? tr("\(Formatters.duration_string(seconds: volume.currentSeconds)) passées, contre \(Formatters.duration_string(seconds: volume.previousSeconds))"))
                .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            HStack(alignment: .firstTextBaseline) {
                total(bucket?.previous ?? volume.previous, span.previousName, IWTheme.textSecondary, .leading)
                Spacer()
                total(bucket?.current ?? volume.current, span.currentName, IWTheme.accent, .trailing)
            }
            Chart(volume.buckets) { item in
                bar(item, item.previous, span.previousName)
                bar(item, item.current, span.currentName)
            }
            // L'ordre du domaine fixe la place des barres : la période précédente à gauche.
            .chartForegroundStyleScale(domain: [span.previousName, span.currentName], range: [IWTheme.textSecondary.opacity(0.6), IWTheme.accent])
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXScale(domain: -0.5...(Double(volume.buckets.count) - 0.5))
            .chartXAxis {
                AxisMarks(values: ticks.map(Double.init)) { value in
                    AxisValueLabel(anchor: .top) {
                        if let index = value.as(Double.self).map({ Int($0) }), volume.buckets.indices.contains(index) { Text(volume.buckets[index].label).font(.caption2) }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(IWTheme.separator); AxisValueLabel().font(.caption2) } }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let frame = proxy.plotFrame.map({ geometry[$0] }) {
                        ChartTouchSurface(release: { selected = nil }) { x in
                            let index = min(volume.buckets.count - 1, max(0, Int((x - frame.minX) / max(1, frame.width) * CGFloat(volume.buckets.count))))
                            guard index != selected else { return }
                            selected = index
                            ChartSelectionFeedback.shared.changed()
                        }
                    }
                }
            }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(tr(stored: volume.sport)) : \(text(volume.previous)) \(span.previousName), \(text(volume.current)) \(span.currentName)")
            if comparesToDate, volume.previous > 0 {
                Text(tr(grouped: "À la même date, \(span.previousName.first?.isNumber == true ? tr("en \(span.previousName)") : tr("le mois précédent")) : \(text(volume.previousToDate))"))
                    .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
        }
        .onChange(of: volume) { selected = nil }
        .accessibilityIdentifier("volume-\(volume.sport)")
    }

    private func bar(_ item: SportVolume.Bucket, _ value: Double, _ series: String) -> some ChartContent {
        let gap = 0.4, side = series == span.previousName ? -gap : 0
        return RectangleMark(xStart: .value(tr("Début"), Double(item.id) + side), xEnd: .value(tr("Fin"), Double(item.id) + side + gap - 0.03),
                             yStart: .value(tr("Base"), 0), yEnd: .value(unit, amount(value)))
            .foregroundStyle(by: .value(tr("Période"), series))
            .cornerRadius(volume.buckets.count > 12 ? 1 : 3)
            .opacity(selected == nil || selected == item.id ? 1 : 0.35)
    }

    private var ticks: [Int] { volume.buckets.count > 12 ? [0, 4, 9, 14, 19, 24, 29] : Array(volume.buckets.indices) }

    private static func period(_ item: SportVolume.Bucket, _ span: SportVolume.Span) -> String {
        guard span.current.indices.contains(item.id) else { return item.label }
        let date = span.current[item.id].start
        return span.labels.count == 12 ? date.formatted(.dateTime.locale(.app).month(.wide)).capitalized : span.labels.count == 7 ? date.formatted(.dateTime.locale(.app).weekday(.wide)).capitalized : tr("Le \(item.label)")
    }

    private func total(_ value: Double, _ name: String, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(text(value)).font(.title2.bold()).monospacedDigit().foregroundStyle(color)
            Text(name).font(.caption).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Kilomètres à pied de toute la journée, tels que Santé les compte.
private struct DailyWalkingCard: View {
    @Environment(PhoneAppModel.self) private var model
    let months: [HealthKitActivityReader.MonthlyDistance]

    var body: some View {
        let year = Calendar.current.component(.year, from: Date())
        let sums = Dictionary(grouping: months) { Calendar.current.component(.year, from: $0.month) }.mapValues { $0.reduce(0) { $0 + $1.meters } }
        SectionCard(title: tr("À pied, toute la journée"), systemImage: "shoeprints.fill", tint: IWTheme.accent) {
            HStack {
                ForEach([year - 1, year], id: \.self) { value in
                    VStack(alignment: value == year ? .trailing : .leading, spacing: 2) {
                        Text(model.units.distance(sums[value] ?? 0)).font(.title3.bold()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                        Text(String(value)).font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }
                    if value != year { Spacer() }
                }
            }
            PeriodBarChart(bars: months.map { PeriodBar(date: $0.month, value: model.units.length($0.meters)) }, unit: .month, tint: IWTheme.accent,
                           format: { "\(model.units.number($0)) \(model.units.lengthUnit)" }, height: 140, identifier: "daily-walking", currentIsPartial: true)
            Text(tr("Tous tes pas comptés par Santé, marche et course, même sans séance lancée. Les cartes en dessous ne comptent que les séances enregistrées."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }
}
