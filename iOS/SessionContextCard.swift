import Charts
import SwiftUI
import iWorkoutShared

/// Dernier niveau de la fiche : la séance replacée dans l'historique. La place est réservée
/// pendant le calcul, la page ne saute pas quand il se termine.
struct SessionContextCard: View {
    @Environment(PhoneAppModel.self) private var model
    let detail: SessionDetailModel
    @Environment(\.isPrinted) private var isPrinted

    var body: some View {
        if let context = detail.context {
            if !context.isEmpty { card(context) }
        } else if detail.phase(.context).isLoading, detail.phase(.measures).failure == nil {
            OverviewPanel {
                heading
                RowsSkeleton(rows: 4, label: tr("Comparaison avec ton historique"))
                if model.digests.isPreparing { IndexingNote(done: model.digests.done, total: model.digests.total) }
            }
        }
    }

    private var heading: some View {
        Label(tr("Dans ton historique"), systemImage: "clock.arrow.circlepath")
            .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent).accessibilityAddTraits(.isHeader)
    }

    private func card(_ context: SessionContext) -> some View {
        OverviewPanel {
            heading
            if let impact = context.impact { ImpactRow(impact: impact, note: impact_note(impact)) }
            if let passage = context.passage {
                link(route(passage), "map", passage.rank == 1 ? tr("Meilleur passage sur ce parcours") : tr("\(place(passage.rank)) sur \(passage.count) passages"), passage_note(passage)) {
                    if let route = usual_route { UsualRoutePage(route: route) } else { DigestDestination(id: passage.best) }
                }
            }
            if let pulse = context.heartPace {
                row("heart.text.square", abs(pulse.gap) < 2 ? tr("Même allure que d’habitude à \(Int(pulse.bpm)) bpm") : tr("À \(Int(pulse.bpm)) bpm, \(gap(pulse.gap))"),
                    tr("Relief retiré, contre \(pulse.runs) sorties des six semaines précédentes.\(condition(context))"))
            }
            if let similar = context.similar {
                link(true, "square.stack.3d.up", similar_title(similar), similar_note(similar)) {
                    SessionComparisonView(initial: [detail.session.id] + similar.sessions.prefix(2))
                }
            }
            ForEach(context.achievements.prefix(3)) { item in
                link(true, "trophy", record_title(item), record_note(item)) { RunningEffortDetails(effort: item.effort) }
            }
            if context.achievements.count > 3 {
                Text(tr(grouped: "Et \(context.achievements.count - 3) autres places dans ton top 3 à cette date.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            if let fresh = context.newRoad, fresh >= 500 {
                link(true, "signpost.right", tr("\(model.units.distance(fresh)) de routes nouvelles"), tr("Jamais parcourues dans l’historique connu.")) { HeatmapPage() }
            }
            if !context.advice.isEmpty {
                Divider()
                ForEach(context.advice.prefix(3)) { ObservationRow(item: $0) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-context")
    }

    // MARK: - Lignes

    private func line(_ symbol: String, _ title: String, _ note: String, chevron: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(IWTheme.textSecondary).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                Text(note).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if chevron { DisclosureChevron() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func row(_ symbol: String, _ title: String, _ note: String) -> some View { line(symbol, title, note, chevron: false) }

    @ViewBuilder private func link<Page: View>(_ isActive: Bool, _ symbol: String, _ title: String, _ note: String, @ViewBuilder page: @escaping () -> Page) -> some View {
        if isActive, !isPrinted {
            NavigationLink { page() } label: { line(symbol, title, note, chevron: true) }.buttonStyle(.plain)
        } else { row(symbol, title, note) }
    }

    // MARK: - Textes

    private var usual_route: UsualRoute? {
        model.digests.athlete?.routes.first { $0.passages.contains { $0.id == detail.session.id } }
    }
    private func route(_ passage: SessionContext.Passage) -> Bool { usual_route != nil || passage.rank != 1 }

    private func place(_ rank: Int) -> String { rank == 1 ? tr("1er temps") : tr("\(rank)e temps") }

    /// « 8 s/km plus vite que d'habitude ».
    private func gap(_ value: Double) -> String {
        tr("\(model.units.paceGap(value)) \(value < 0 ? tr("plus vite") : tr("plus lentement")) que d’habitude")
    }

    private func impact_note(_ impact: SessionContext.Impact) -> String {
        var parts = [tr("Charge \(model.units.number(impact.load))\(impact.isEstimated ? tr(", estimée") : "")")]
        if let ratio = impact.ratio { parts.append(tr("\(model.units.number(ratio, 1)) fois ta moyenne quotidienne")) }
        else { parts.append(tr("42 jours d’historique nécessaires pour la situer")) }
        return parts.joined(separator: " · ")
    }

    private func passage_note(_ passage: SessionContext.Passage) -> String {
        let best = passage.rank == 1 ? tr("\(model.units.paceGap(passage.toBest)) de mieux que l’ancien meilleur") : tr("À \(model.units.paceGap(passage.toBest)) du meilleur")
        let date = passage.previousDate.formatted(.dateTime.locale(.app).day().month(.wide))
        let trend = abs(passage.toPrevious) < 1 ? tr("même allure que le \(date)") : tr("\(model.units.paceGap(passage.toPrevious)) \(passage.toPrevious < 0 ? tr("plus vite") : tr("plus lentement")) que le \(date)")
        return best + ", " + trend + "."
    }

    private func condition(_ context: SessionContext) -> String {
        guard let value = context.condition, abs(value) >= 1 else { return "" }
        return tr(" Forme du jour : \(value > 0 ? "+" : "−")\(model.units.number(abs(value), 0)) %.")
    }

    private func similar_title(_ similar: SessionContext.Similar) -> String {
        guard let pace = similar.pace else { return tr("\(similar.sessions.count) séances semblables en six mois") }
        return abs(pace) < 2 ? tr("Allure habituelle pour ce type de sortie") : gap(pace).prefix(1).uppercased() + gap(pace).dropFirst()
    }

    private func similar_note(_ similar: SessionContext.Similar) -> String {
        var note = tr("Contre \(similar.sessions.count) séances semblables en six mois")
        if let heart = similar.heart {
            note += abs(heart) < 1 ? tr(", à fréquence cardiaque égale") : tr(", avec \(Int(abs(heart).rounded())) bpm de \(heart > 0 ? tr("plus") : tr("moins"))")
        }
        return note + "."
    }

    private func record_title(_ item: SessionContext.Achievement) -> String {
        let label = item.effort.target.label
        guard item.previous != nil else { return tr("Première fois sur \(label)") }
        return item.rank == 1 ? tr("Record · \(label)") : tr("\(item.rank)e performance · \(label)")
    }

    private func record_note(_ item: SessionContext.Achievement) -> String {
        let effort = item.effort
        let value = effort.target.isDistance ? Formatters.duration_string(seconds: effort.seconds) : model.units.distance(effort.meters)
        guard let previous = item.previous, item.rank == 1 else { return tr("\(value) à cette date.") }
        let gain = effort.target.isDistance ? tr("\(Formatters.duration_string(seconds: previous.seconds - effort.seconds)) de mieux") : tr("\(model.units.distance(effort.meters - previous.meters)) de plus")
        return tr("\(value), \(gain) qu’avant.")
    }
}

/// Impact de la séance : libellé, charge et répartition autour des deux seuils.
private struct ImpactRow: View {
    let impact: SessionContext.Impact
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "scalemass").font(.subheadline).foregroundStyle(IWTheme.textSecondary).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(impact.level?.label ?? tr("Charge de la séance")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                    Text(note).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                GuideButton(guide: .impact).padding(.vertical, -8)
            }
            if impact.intensity.totalSeconds >= 300 {
                IntensityBar(values: impact.intensity.seconds, labels: [tr("Facile"), tr("Modérée"), tr("Élevée")]) { Formatters.duration_string(seconds: $0) }
                    .padding(.leading, 32)
            }
        }
    }
}

/// Réserve au-dessus de la vitesse critique au fil de la séance.
struct EffortReservePanel: View {
    @Environment(PhoneAppModel.self) private var model
    let reserve: EffortReserve
    @State private var minute: Double?

    private var chosen: EffortReserve.Point? {
        minute.flatMap { minute in reserve.points.min { abs($0.active / 60 - minute) < abs($1.active / 60 - minute) } }
    }

    var body: some View {
        OverviewPanel {
            HStack {
                Text(tr("Réserve au-dessus du seuil")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                GuideButton(guide: .stamina).padding(.vertical, -8)
            }
            if let point = chosen ?? reserve.lowest {
                Text("\(chosen == nil ? tr("Minimum") : tr("À \(Formatters.duration_string(seconds: point.active))")) · \(Int((point.remaining * 100).rounded())) %\(chosen == nil ? tr(" à \(Formatters.duration_string(seconds: point.active))") : "")")
                    .font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            Chart {
                ForEach(reserve.points) { point in
                    AreaMark(x: .value(tr("Minutes"), point.active / 60), y: .value(tr("Réserve"), point.remaining * 100))
                        .foregroundStyle(IWTheme.metricPower.opacity(0.14))
                    LineMark(x: .value(tr("Minutes"), point.active / 60), y: .value(tr("Réserve"), point.remaining * 100))
                        .foregroundStyle(IWTheme.metricPower).lineStyle(StrokeStyle(lineWidth: 2))
                }
                if let chosen {
                    RuleMark(x: .value(tr("Minutes"), chosen.active / 60)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                    AxisGridLine().foregroundStyle(IWTheme.separator)
                    AxisValueLabel { if let raw = value.as(Double.self) { Text(tr("\(Int(raw)) %")).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisValueLabel { if let raw = value.as(Double.self) { Text("\(Int(raw)) min").font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .inspectChart($minute)
            .iw_draw()
            .frame(height: 150)
            .accessibilityIdentifier("effort-reserve")
            .accessibilityLabel(tr(grouped: "Réserve au-dessus du seuil, minimum \(Int(((reserve.lowest?.remaining ?? 1) * 100).rounded())) pour cent"))
            OverviewRow(title: tr("Temps au-dessus de \(model.units.pace(ofSpeed: reserve.critical.value))"), value: Formatters.duration_string(seconds: reserve.secondsAbove))
            if reserve.isExceeded {
                Text(tr("La réserve est tombée à zéro sans que tu ralentisses : ta vitesse critique est sans doute sous-estimée. Un effort maximal récent de 3 à 20 minutes la préciserait."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Réponse cardiaque de la séance : coût d'un battement, réserve utilisée, délais par zone.
struct HeartResponsePanel: View {
    let response: SessionResponse.Detail

    var body: some View {
        if response.metersPerBeat != nil || response.reservePercent != nil || !response.zones.isEmpty {
            OverviewPanel {
                Text(tr("Réponse cardiaque")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                if let value = response.metersPerBeat { OverviewRow(title: tr("Distance par battement"), value: number(value, 2) + " m") }
                if let value = response.reservePercent { OverviewRow(title: tr("Réserve cardiaque utilisée"), value: number(value, 0) + tr(" %")) }
                ForEach(response.zones) { zone in
                    OverviewRow(title: tr("Zone \(zone.index) atteinte à"), value: Formatters.duration_string(seconds: zone.reached), guide: .zones)
                }
                if response.rejectedHR > 0 {
                    Text(response.rejectedHR == 1 ? tr("1 mesure hors de 40 à 230 bpm, écartée.") : tr("\(response.rejectedHR) mesures hors de 40 à 230 bpm, écartées."))
                        .font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }
    }

    private func number(_ value: Double, _ decimals: Int) -> String { Formatters.number_string(value, decimals: decimals) }
}

/// Premier et dernier tiers de la séance : ce que la fatigue change.
struct FatigueChangesPanel: View {
    let changes: [SessionResponse.Change]

    var body: some View {
        if !changes.isEmpty {
            OverviewPanel {
                HStack(spacing: 0) {
                    Text(tr("Du début à la fin")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    GuideDot(title: tr("Du début à la fin"))
                }
                ForEach(changes) { change in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(change.name).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                            Text("\(number(change.first, change.decimals)) → \(number(change.last, change.decimals)) \(change.unit)")
                                .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                        }
                        Spacer()
                        Text(SignedPercentFormat.string(change.delta)).font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("Premier et dernier tiers du temps actif. L’allure et le relief expliquent aussi ces écarts.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private func number(_ value: Double, _ decimals: Int) -> String { Formatters.number_string(value, decimals: decimals) }
}

/// Allure par pente et montées de la séance.
struct TerrainEffortPanel: View {
    @Environment(PhoneAppModel.self) private var model
    let terrain: [SessionResponse.Terrain]
    let climbs: [Climb]

    var body: some View {
        if !terrain.isEmpty {
            OverviewPanel {
                HStack(spacing: 0) {
                    Text(tr("Effort selon la pente")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    GuideDot(title: tr("Effort selon la pente"))
                }
                ForEach(terrain) { group in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.title).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                            Text("\(Formatters.duration_string(seconds: group.seconds)) · \(model.units.distance(group.meters))").font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                        }
                        Spacer()
                        Text(group.pace.map(model.units.paceString) ?? "—").font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("Tronçons GPS d’environ 100 m. Au-delà de 2 %, le tronçon compte comme montée ou descente.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        if !climbs.isEmpty {
            OverviewPanel {
                HStack {
                    Text(tr("Montées")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    GuideButton(guide: .ascentRate).padding(.vertical, -8)
                }
                ForEach(Array(climbs.enumerated()), id: \.offset) { index, climb in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr(grouped: "\(index + 1). \(model.units.height(climb.gain)) à \(model.units.number(climb.grade * 100, 1)) %")).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                            Text(tr(grouped: "Au km \(model.units.number(climb.startMeters / 1000, 1)) · \(model.units.distance(climb.length)) · \(Formatters.duration_string(seconds: climb.seconds ?? 0))"))
                                .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                        }
                        Spacer()
                        if let rate = climb.ascentRate { Text("\(model.units.number(rate)) m/h").font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textPrimary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
