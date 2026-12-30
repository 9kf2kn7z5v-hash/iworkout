import SwiftUI
import iWorkoutShared

/// Bouton « i » placé à côté d'une métrique : ouvre sa fiche.
struct GuideButton: View {
    let guide: MetricGuide
    /// Valeur actuelle de la personne, rappelée en tête de fiche.
    var value: String? = nil
    /// Évolution personnelle, si elle est connue.
    var history: [PeriodBar] = []
    var format: (Double) -> String = { Formatters.number_string($0, decimals: 0) }
    var height: CGFloat = 32
    @State private var shown = false
    @Environment(\.isPrinted) private var isPrinted

    var body: some View { if !isPrinted { button } }

    private var button: some View {
        Button { shown = true } label: {
            Image(systemName: "info.circle").font(.footnote).foregroundStyle(IWTheme.textSecondary)
                .frame(minWidth: 32, minHeight: height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr(grouped: "Explication : \(guide.title)"))
        .accessibilityIdentifier("guide-\(guide.id)")
        .guide_sheet(guide, value: value, history: history, format: format, isPresented: $shown)
    }
}

extension View {
    /// Fiche d'une mesure, ouverte à mi-hauteur.
    func guide_sheet(_ guide: MetricGuide, value: String? = nil, history: [PeriodBar] = [],
                     format: @escaping (Double) -> String = { Formatters.number_string($0, decimals: 0) }, isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) {
            NavigationStack {
                GuideView(guide: guide, value: value, history: history, format: format)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { isPresented.wrappedValue = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// Point info collé au nom d'une mesure. Rien ne s'affiche quand le libellé n'a pas de fiche.
struct GuideDot: View {
    let title: String
    var value: String? = nil
    var guide: MetricGuide? = nil
    /// Écart entre deux lignes voisines : leurs zones tactiles se touchent sans se recouvrir.
    var pitch: CGFloat = 28

    var body: some View {
        if let guide = guide ?? .named(title) { GuideButton(guide: guide, value: value, height: pitch).padding(.vertical, (16 - pitch) / 2).padding(.leading, -4) }
    }
}

/// Mesure trop serrée pour un « i » séparé : la toucher ouvre sa fiche.
struct GuidedArea<Content: View>: View {
    let title: String
    var value: String? = nil
    var guide: MetricGuide? = nil
    @ViewBuilder let content: Content
    @State private var shown = false

    var body: some View {
        if let guide = guide ?? .named(title) {
            Button { shown = true } label: { content.contentShape(Rectangle()) }
                .buttonStyle(IWCardPressStyle())
                .accessibilityHint(tr("Explique cette mesure"))
                .guide_sheet(guide, value: value, isPresented: $shown)
        } else { content }
    }
}

/// Libellé, point info et valeur, dans une carte ou une liste.
struct MetricRow: View {
    let title: String
    let value: String
    let guide: MetricGuide?

    init(_ title: String, value: String, guide: MetricGuide? = nil) {
        self.title = title
        self.value = value
        self.guide = guide
    }

    var body: some View {
        LabeledContent { Text(value) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title)
                GuideDot(title: title, value: value, guide: guide)
            }
        }
    }
}

struct GuideView: View {
    let guide: MetricGuide
    var value: String? = nil
    var history: [PeriodBar] = []
    var format: (Double) -> String = { Formatters.number_string($0, decimals: 0) }
    @State private var showsMethod = false
    @Environment(\.variabilityReading) private var variability

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let value {
                    Text(value).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                }
                if guide.id == MetricGuide.variability.id {
                    VariabilityRange(reading: variability, showsNights: true).padding(14).iw_card(IWTheme.panelCornerRadius)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(tr("En clair"), systemImage: "lightbulb").font(.headline).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    Text(guide.plain).font(.body).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .iw_card(IWTheme.panelCornerRadius)
                .accessibilityIdentifier("guide-plain")
                if history.count >= 3 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("Ton évolution")).font(.headline)
                        TrendPlot(values: [], average: history, tint: IWTheme.accent, format: format, tick: format, identifier: "guide-history")
                    }
                }
                section(tr("À quoi ça sert"), guide.purpose)
                section(tr("Ce qu’il faut"), guide.requires)
                DisclosureGroup(isExpanded: $showsMethod) {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(grouped: "Valeur \(guide.nature.label.lowercased())")).font(.headline).foregroundStyle(IWTheme.textPrimary)
                            Text(guide.nature.meaning).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                        }
                        section(tr("Définition précise"), guide.definition)
                        section(tr("Calcul"), guide.method)
                        section(tr("Limites"), guide.limits)
                        if let source = guide.source { section(tr("Sources"), source) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                } label: {
                    Text(tr("Comment c’est calculé")).font(.headline).foregroundStyle(IWTheme.textPrimary).frame(minHeight: IWTheme.touchTarget)
                }
                .accessibilityIdentifier("guide-method")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .screen_background()
        .navigationTitle(guide.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Toutes les fiches, depuis les réglages.
struct GuideLibrary: View {
    @State private var search = ""

    var body: some View {
        ThemedList {
            ForEach(MetricGuide.all.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.definition.localizedCaseInsensitiveContains(search) }) { guide in
                NavigationLink { GuideView(guide: guide) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guide.title)
                        Text(guide.nature.label).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
        }
        .searchable(text: $search, prompt: tr("Chercher une métrique"))
        .navigationTitle(tr("Comprendre mes métriques"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
