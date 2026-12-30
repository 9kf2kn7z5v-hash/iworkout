import SwiftUI
import Charts
import iWorkoutShared

/// Comparaison de deux à quatre séances, toutes sources confondues.
struct SessionComparisonView: View {
    @Environment(PhoneAppModel.self) private var model
    var initial: [UUID] = []
    @State private var chosen: [UUID] = []
    @State private var picking = false
    /// La personne a modifié la sélection : le choix automatique ne revient plus.
    @State private var touched = false
    @State private var splits: [UUID: [SessionSplit]] = [:]
    @State private var unreadable: Set<UUID> = []

    static let limit = 4
    private static var colors: [Color] { [IWTheme.metricDistance, IWTheme.metricPace, IWTheme.metricCadence, IWTheme.metricPower] }
    private var units: iWorkoutShared.UnitSystem { model.settings.unitSystem }
    private var items: [SessionDigest] { chosen.compactMap { id in model.digests.digests.first { $0.id == id } } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                selection
                if items.count >= 2 {
                    metrics
                    pace
                } else if model.digests.phase.isLoading || model.digests.isWorking {
                    RowsSkeleton(rows: 5, label: tr("Lecture des séances"))
                } else {
                    UnavailableNote(message: tr("Choisis au moins deux séances à comparer."), systemImage: "arrow.left.arrow.right")
                }
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(tr("Comparaison"))
        .folds_tab_bar()
        .sheet(isPresented: $picking) { ComparisonPicker(chosen: $chosen) }
        .onAppear(perform: choose)
        .onChange(of: model.digests.revision) { choose() }
        .task(id: chosen) { await load() }
    }

    /// Choix de départ : les séances demandées, complétées par la course la plus proche en distance.
    private func choose() {
        guard !touched, chosen.count < 2 else { return }
        var start = Array(initial.prefix(Self.limit))
        if start.isEmpty { start = model.digests.runs.prefix(2).map(\.id) }
        if start.count == 1, let own = model.digests.digests.first(where: { $0.id == start[0] }),
           let near = model.digests.digests.filter({ $0.id != own.id && $0.activity == own.activity && $0.start < own.start })
            .prefix(60).min(by: { abs($0.meters - own.meters) < abs($1.meters - own.meters) }) { start.append(near.id) }
        chosen = start
    }

    private func load() async {
        for id in chosen where splits[id] == nil {
            guard let summary = model.statistics_sessions.first(where: { $0.id == id }) ?? model.other_activities.first(where: { $0.id == id }) else { continue }
            guard let session = await model.full_session(summary) else { unreadable.insert(id); continue }
            let analysis = await model.analysis(for: session, temporary: true)
            if Task.isCancelled { return }
            unreadable.remove(id)
            splits[id] = analysis.kilometerSplits
        }
    }

    private var selection: some View {
        SectionCard(title: tr("Séances"), systemImage: "arrow.left.arrow.right", tint: IWTheme.accent) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 10) {
                    Circle().fill(Self.colors[index]).frame(width: 10, height: 10).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(letter(index)) · \(item.start.formatted(.dateTime.locale(.app).day().month(.wide).year()))").font(IWTheme.labelMedium())
                        Text("\(tr(stored: item.activity)) · \(Formatters.distance_string(meters: item.meters, unitSystem: units))").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    }
                    Spacer()
                    Button { touched = true; chosen.removeAll { $0 == item.id } } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(IWTheme.textSecondary).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(tr(grouped: "Retirer la séance \(letter(index))"))
                }
            }
            if items.count < Self.limit {
                Button { touched = true; picking = true } label: {
                    Label(tr("Ajouter une séance"), systemImage: "plus.circle").font(IWTheme.labelMedium()).frame(minHeight: IWTheme.touchTarget)
                }
                .accessibilityIdentifier("comparison-add")
            }
        }
    }

    private func letter(_ index: Int) -> String { ["A", "B", "C", "D"][index] }

    private var metrics: some View {
        let load = model.digests.athlete?.load.loads ?? [:]
        let rows: [(String, (SessionDigest) -> String?)] = [
            (tr("Distance"), { Formatters.distance_string(meters: $0.meters, unitSystem: units) }),
            (tr("Temps actif"), { Formatters.duration_string(seconds: $0.activeSeconds) }),
            (tr("Allure"), { $0.pace.map { Formatters.pace_string(sec_per_km: $0, unitSystem: units) } }),
            (tr("Allure à plat"), { $0.adjustedPace.map { Formatters.pace_string(sec_per_km: $0, unitSystem: units) } }),
            (tr("FC moyenne"), { $0.meanHeart.map { "\(Int($0.rounded())) bpm" } }),
            (tr("FC max"), { $0.maxHeart.map { "\(Int($0.rounded())) bpm" } }),
            (tr("Efficacité"), { $0.efficiency.map { Formatters.number_string($0, decimals: 2) + tr(" m/batt.") } }),
            (tr("Découplage"), { $0.decoupling.map { SignedPercentFormat.string($0) } }),
            (tr("Dénivelé +"), { $0.ascent.map { "\(Int($0.rounded())) m" } }),
            (tr("Puissance"), { $0.power.map { "\(Int($0.rounded())) W" } }),
            (tr("Cadence"), { $0.cadence.map { tr("\(Int($0.rounded())) pas/min") } }),
            (tr("Foulée"), { $0.stride.map { Formatters.number_string($0, decimals: 2) + " m" } }),
            (tr("Régularité"), { $0.paceVariability.map { "± " + Formatters.number_string($0, decimals: 1) + tr(" %") } }),
            (tr("Charge"), { item in load[item.id].map { Formatters.number_string($0.value, decimals: 0) + ($0.isEstimated ? tr(" est.") : "") } }),
            (tr("Température"), { $0.temperature.map { "\(Int($0.rounded())) °C" } }),
        ]
        let shown = rows.filter { row in items.contains { row.1($0) != nil } }
        return SectionCard(title: tr("Mesures"), systemImage: "tablecells", tint: IWTheme.accent) {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        ForEach(items.indices, id: \.self) { index in
                            HStack(spacing: 4) {
                                Circle().fill(Self.colors[index]).frame(width: 8, height: 8)
                                Text(letter(index)).font(IWTheme.labelMedium())
                            }
                        }
                    }
                    ForEach(shown, id: \.0) { row in
                        GridRow {
                            Text(row.0).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                            ForEach(items) { item in
                                Text(row.1(item) ?? "—").font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                            }
                        }
                    }
                }
            }
            if shown.contains(where: { row in items.contains { row.1($0) == nil } }) {
                Text(tr("— : mesure absente de cette séance.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private struct PacePoint: Identifiable {
        let session: UUID, index: Int, kilometer: Double, pace: Double
        var id: String { "\(session)-\(kilometer)" }
    }

    @State private var kilometer: Double?

    private var pace: some View {
        let points = items.enumerated().flatMap { index, item in
            (splits[item.id] ?? []).filter { $0.kind != .finalPartial }.compactMap { split in
                split.paceSecPerKm.map { PacePoint(session: item.id, index: index, kilometer: Double(split.index), pace: units == .imperial ? UnitConversion.sec_per_mile(from_sec_per_km: $0) : $0) }
            }
        }
        let waiting = items.contains { splits[$0.id] == nil && !unreadable.contains($0.id) }
        return SectionCard(title: tr("Allure par kilomètre"), systemImage: "speedometer", tint: IWTheme.metricPace) {
            if points.isEmpty {
                if waiting { ChartSkeleton(height: 190, label: tr("Lecture des temps de passage")) }
                else { UnavailableNote(message: tr("Aucun kilomètre complet à comparer."), systemImage: "speedometer") }
            } else {
                let chosenKilometer = kilometer.map { $0.rounded() }
                if let chosenKilometer {
                    Text("Km \(Int(chosenKilometer)) · " + points.filter { $0.kilometer == chosenKilometer }
                        .map { "\(letter($0.index)) \(Formatters.pace_tick_string(secondsPerUnit: $0.pace, unitSystem: units))" }.joined(separator: "   "))
                        .font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                } else {
                    Text(tr("Touche le graphique pour lire un kilomètre")).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textSecondary)
                }
                Chart {
                    ForEach(points) { point in
                        LineMark(x: .value("Km", point.kilometer), y: .value(tr("Allure"), point.pace), series: .value(tr("Séance"), letter(point.index)))
                            .foregroundStyle(Self.colors[point.index]).lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value("Km", point.kilometer), y: .value(tr("Allure"), point.pace))
                            .foregroundStyle(Self.colors[point.index]).symbolSize(24)
                    }
                    if let chosenKilometer {
                        RuleMark(x: .value("Km", chosenKilometer)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel { if let raw = value.as(Double.self) { Text(Formatters.pace_tick_string(secondsPerUnit: raw, unitSystem: units)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                    }
                }
                .inspectChart($kilometer)
                .frame(height: 190)
                .accessibilityIdentifier("comparison-pace")
                if waiting { Text(tr("Une séance est encore en cours de lecture.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary) }
            }
            if items.contains(where: { unreadable.contains($0.id) }) {
                LoadFailureNote(message: tr("Une séance n’a pas pu être relue.")) { Task { await load() } }
            }
        }
    }
}

private struct ComparisonPicker: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var chosen: [UUID]

    var body: some View {
        NavigationStack {
            List(model.digests.digests.filter { !chosen.contains($0.id) }) { item in
                Button {
                    chosen.append(item.id)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.start.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide).year())).font(IWTheme.labelMedium())
                        Text("\(tr(stored: item.activity)) · \(Formatters.distance_string(meters: item.meters, unitSystem: model.settings.unitSystem)) · \(Formatters.duration_string(seconds: item.activeSeconds))")
                            .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            .navigationTitle(tr("Ajouter une séance")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { dismiss() } } }
        }
    }
}
