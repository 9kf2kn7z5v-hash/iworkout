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
    @State private var shown = false
    @Environment(\.isPrinted) private var isPrinted

    var body: some View { if !isPrinted { button } }

    private var button: some View {
        Button { shown = true } label: {
            Image(systemName: "info.circle").font(.footnote).foregroundStyle(IWTheme.textSecondary)
                .frame(minWidth: 32, minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Explication : \(guide.title)")
        .accessibilityIdentifier("guide-\(guide.id)")
        .sheet(isPresented: $shown) {
            NavigationStack {
                GuideView(guide: guide, value: value, history: history, format: format)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { shown = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct GuideView: View {
    let guide: MetricGuide
    var value: String? = nil
    var history: [PeriodBar] = []
    var format: (Double) -> String = { Formatters.number_string($0, decimals: 0) }
    @State private var showsMethod = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let value {
                    Text(value).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("En clair", systemImage: "lightbulb").font(.headline).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    Text(guide.plain).font(.body).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .iw_card(IWTheme.panelCornerRadius)
                .accessibilityIdentifier("guide-plain")
                if history.count >= 3 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ton évolution").font(.headline)
                        TrendPlot(values: [], average: history, tint: IWTheme.accent, format: format, tick: format, identifier: "guide-history")
                    }
                }
                section("À quoi ça sert", guide.purpose)
                section("Ce qu’il faut", guide.requires)
                DisclosureGroup(isExpanded: $showsMethod) {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Valeur \(guide.nature.rawValue.lowercased())").font(.headline).foregroundStyle(IWTheme.textPrimary)
                            Text(guide.nature.meaning).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                        }
                        section("Définition précise", guide.definition)
                        section("Calcul", guide.method)
                        section("Limites", guide.limits)
                        if let source = guide.source { section("Sources", source) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                } label: {
                    Text("Comment c’est calculé").font(.headline).foregroundStyle(IWTheme.textPrimary).frame(minHeight: IWTheme.touchTarget)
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
                        Text(guide.nature.rawValue).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Chercher une métrique")
        .navigationTitle("Comprendre mes métriques")
        .navigationBarTitleDisplayMode(.inline)
    }
}
