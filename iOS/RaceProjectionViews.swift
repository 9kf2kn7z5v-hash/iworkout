import SwiftUI
import Charts
import iWorkoutShared

/// Projections de course : une ligne par distance, l'explication dans la fiche.
struct RaceProjectionsCard: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        let center = model.digests
        SectionCard(title: tr("Projections de course"), systemImage: "flag.checkered", tint: IWTheme.metricPace) {
            if let projections = center.athlete?.projections, !projections.isEmpty {
                ForEach(projections) { item in
                    NavigationLink { RaceProjectionView(projection: item) } label: {
                        RunningResultRow(title: SessionRecords.distanceLabel(item.target),
                                         value: Formatters.duration_string(seconds: item.realistic),
                                         caption: caption(item))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("prediction.\(Int(item.target))")
                }
                Text(tr("Estimations d’après tes efforts et tes sorties récentes, sur parcours plat et par temps frais."))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                if center.isWorking {
                    Text(tr("Elles s’affinent pendant l’analyse des séances.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            } else if center.athlete == nil || center.isWorking {
                RowsSkeleton(rows: 5, label: tr("Calcul des projections"))
            } else {
                UnavailableNote(message: tr("Aucune course extérieure exploitable sur les 90 derniers jours."), systemImage: "flag.checkered",
                                unlock: tr("courir au moins 3 km dehors, avec la fréquence cardiaque de la montre."))
            }
        }
    }

    private func caption(_ item: RaceProjection) -> String {
        let confidence = tr("Confiance \(item.confidenceLabel.lowercased())")
        guard let gap = item.gap else { return tr("\(confidence) · pas encore de record") }
        let value = Formatters.duration_string(seconds: abs(gap))
        return abs(gap) < 1 ? tr("\(confidence) · égale au record") : tr("\(confidence) · \(gap > 0 ? "+" : "−")\(value) / record")
    }
}

struct RaceProjectionView: View {
    @Environment(PhoneAppModel.self) private var model
    let projection: RaceProjection
    @State private var gain = 1.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                headline
                scale
                if let gap = projection.gap, gap > 1 { slower(gap) }
                factors
                confidence
                references
                goal
                method
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(SessionRecords.distanceLabel(projection.target))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headline: some View {
        SectionCard(title: tr("Projection réaliste"), systemImage: "flag.checkered", tint: IWTheme.metricPace) {
            Text(time(projection.realistic)).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                .accessibilityIdentifier("projection-value")
            DetailRow(title: tr("Allure"), value: pace(projection.realistic))
            DetailRow(title: tr("Fourchette"), value: "\(time(projection.range.lowerBound)) – \(time(projection.range.upperBound))")
            DetailRow(title: tr("Indice de confiance"), value: "\(projection.confidence) / 100 · \(projection.confidenceLabel.lowercased())")
        }
    }

    /// Les cinq notions sur une même échelle de temps.
    private var scale: some View {
        SectionCard(title: tr("Cinq repères à ne pas confondre"), systemImage: "ruler", tint: IWTheme.accent) {
            let items = notions
            NotionScale(items: items.map { .init(title: $0.title, seconds: $0.seconds, isMain: $0.main) }, range: projection.range, time: time)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.title).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary)
                        Spacer()
                        Text(time(item.seconds)).font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                    }
                    Text(item.meaning).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private struct Notion: Identifiable {
        let title: String, seconds: TimeInterval, meaning: String
        var main = false
        var id: String { title }
    }

    private var notions: [Notion] {
        var result: [Notion] = []
        if let record = projection.record {
            result.append(Notion(title: tr("Record personnel"), seconds: record.seconds,
                                 meaning: tr("Ton meilleur temps, le \(record.sessionDate.formatted(.dateTime.locale(.app).day().month(.wide).year())).")))
        }
        result.append(Notion(title: tr("Niveau actuel"), seconds: projection.current, meaning: tr("Ce que vaut ta forme aujourd’hui sur cette distance, à plat.")))
        result.append(Notion(title: tr("Projection réaliste"), seconds: projection.realistic, meaning: tr("Le niveau actuel, corrigé du volume, des sorties longues et de la fatigue."), main: true))
        result.append(Notion(title: tr("Objectif ambitieux"), seconds: projection.ambitious, meaning: tr("À mi-chemin entre la projection et le potentiel.")))
        result.append(Notion(title: tr("Potentiel théorique"), seconds: projection.potential, meaning: tr("Ta meilleure preuve récente, avec une préparation sans défaut.")))
        return result
    }

    private func slower(_ gap: TimeInterval) -> some View {
        let reasons = projection.factors.filter { $0.direction == .slower }.map { $0.title.lowercased() }
        return SectionCard(title: tr("Pourquoi moins bien que ton record ?"), systemImage: "questionmark.circle", tint: IWTheme.accent) {
            Text(tr(grouped: "Ton record reste acquis. La projection dit ce que tu ferais aujourd’hui : \(time(gap)) de plus\(reasons.isEmpty ? "." : tr(", surtout à cause de : \(reasons.formatted(.list(type: .and).locale(.app)))."))"))
                .font(.subheadline).foregroundStyle(IWTheme.textPrimary)
        }
    }

    private var factors: some View {
        SectionCard(title: tr("Ce qui compte dans le calcul"), systemImage: "slider.horizontal.3", tint: IWTheme.accent) {
            ForEach(projection.factors) { factor in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol(factor.direction)).foregroundStyle(IWTheme.textSecondary).frame(width: 18)
                        .accessibilityLabel(label(factor.direction))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(factor.title).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary)
                        Text(factor.detail).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var confidence: some View {
        SectionCard(title: tr("Indice de confiance · \(projection.confidence) / 100"), systemImage: "checkmark.seal", tint: IWTheme.accent, guide: .confidence) {
            ForEach(projection.confidenceParts) { part in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(part.title).font(IWTheme.labelMedium())
                        Spacer()
                        Text("\(part.points) / \(part.maximum)").font(IWTheme.labelMedium()).monospacedDigit()
                    }
                    .foregroundStyle(IWTheme.textPrimary)
                    ProgressView(value: Double(part.points), total: Double(part.maximum)).tint(IWTheme.accent)
                    Text(part.detail).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var references: some View {
        SectionCard(title: tr("Séances utilisées"), systemImage: "clock.arrow.circlepath", tint: IWTheme.accent) {
            ForEach(projection.references) { reference in
                NavigationLink { RunningEffortDetails(effort: reference.performance.effort) } label: {
                    RunningResultRow(title: tr("\(reference.performance.effort.target.label) en \(time(reference.performance.effort.seconds))"),
                                     value: time(reference.equivalent), caption: caption(reference.performance))
                }
                .buttonStyle(.plain)
            }
            Text(tr(grouped: "À droite : temps équivalent sur \(SessionRecords.distanceLabel(projection.target)), relief retiré."))
                .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func caption(_ item: PhysiologyProfile.Performance) -> String {
        let effort = item.isRace ? tr("compétition") : item.isMaximal ? tr("proche du maximum") : item.level.map { tr("effort à \(Int((100 * $0).rounded())) % du maximal, compte peu") } ?? tr("effort inconnu")
        return "\(item.effort.summary) · \(effort)"
    }

    private var goal: some View {
        SectionCard(title: tr("Ton propre objectif"), systemImage: "target", tint: IWTheme.accent) {
            DetailRow(title: tr("Chrono visé"), value: time(projection.realistic * (1 - gain / 100)))
            Stepper(tr(grouped: "Gain visé · \(Formatters.number_string(gain, decimals: 1)) %"), value: $gain, in: 0.5...10, step: 0.5).font(IWTheme.labelMedium())
        }
    }

    private var method: some View {
        DisclosureGroup(tr("Méthode et limites")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Chaque effort est converti en « VO₂max efficace » avec les équations de Daniels et Gilbert (1979), après retrait du relief. Seuls comptent les compétitions et les efforts dont la fréquence cardiaque est celle d’un effort maximal de cette durée : une sortie facile ne fait pas baisser la projection."))
                Text(tr("L’allure de tes sorties à fréquence cardiaque connue suit ta forme sur 42 jours. Elle est calée sur tes propres efforts maximaux, puis combinée à eux selon leur précision et leur ancienneté."))
                Text(tr("Sur marathon, le volume hebdomadaire est pris en compte avec le modèle de Vickers et Vertosick (2016). Les corrections liées à la sortie longue (4 % au plus) et à la fatigue (2 % au plus) sont des hypothèses de l’app."))
                Text(tr("La fourchette est indicative, pas une probabilité. Chaleur, vent, relief du parcours et ravitaillement ne sont pas inclus. L’âge n’entre pas dans le calcul : tes performances récentes en tiennent déjà compte."))
            }
            .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).padding(.top, 6)
        }
        .font(IWTheme.labelMedium())
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    private func symbol(_ direction: RaceProjection.Direction) -> String {
        switch direction {
        case .faster: "arrow.up.right"
        case .slower: "arrow.down.right"
        case .neutral: "equal"
        case .uncertain: "questionmark"
        }
    }
    private func label(_ direction: RaceProjection.Direction) -> String {
        switch direction {
        case .faster: tr("Favorable")
        case .slower: tr("Défavorable")
        case .neutral: tr("Sans effet")
        case .uncertain: tr("Incertain")
        }
    }
    private func time(_ seconds: TimeInterval) -> String { Formatters.duration_string(seconds: seconds) }
    private func pace(_ seconds: TimeInterval) -> String {
        Formatters.pace_string(sec_per_km: seconds * 1000 / projection.target, unitSystem: model.settings.unitSystem)
    }
}

/// Les repères sur une même échelle de temps, une ligne chacun. La fourchette de la projection
/// est tracée sur sa seule ligne : elle ne s'applique pas aux autres.
private struct NotionScale: View {
    struct Item: Identifiable {
        let title: String, seconds: TimeInterval, isMain: Bool
        var id: String { title }
    }

    let items: [Item]
    let range: ClosedRange<TimeInterval>
    let time: (TimeInterval) -> String

    private var bounds: ClosedRange<Double> {
        let values = items.map(\.seconds) + [range.lowerBound, range.upperBound]
        let low = values.min() ?? 0, high = max(low + 10, values.max() ?? 1), margin = (high - low) * 0.06
        return (low - margin)...(high + margin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.caption).foregroundStyle(IWTheme.textSecondary)
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(IWTheme.separator).frame(height: 2)
                            if item.isMain {
                                Capsule().fill(IWTheme.metricPace.opacity(0.28))
                                    .frame(width: max(8, position(range.upperBound, width) - position(range.lowerBound, width)), height: 10)
                                    .offset(x: position(range.lowerBound, width))
                            }
                            Circle().fill(item.isMain ? IWTheme.metricPace : IWTheme.accent)
                                .overlay(Circle().stroke(IWTheme.surface, lineWidth: 2))
                                .frame(width: item.isMain ? 16 : 12, height: item.isMain ? 16 : 12)
                                .offset(x: position(item.seconds, width) - (item.isMain ? 8 : 6))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 16)
                }
            }
            HStack {
                Text(tr("Plus rapide")).font(.caption2)
                Spacer()
                Text(tr(grouped: "Bande : fourchette \(time(range.lowerBound)) – \(time(range.upperBound))")).font(.caption2)
                Spacer()
                Text(tr("Plus lent")).font(.caption2)
            }
            .foregroundStyle(IWTheme.textSecondary)
        }
        .accessibilityHidden(true)
    }

    private func position(_ seconds: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((seconds - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)) * width
    }
}
