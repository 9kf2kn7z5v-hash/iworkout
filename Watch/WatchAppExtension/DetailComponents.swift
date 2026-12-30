import SwiftUI
import iWorkoutShared

/// Carte de section réutilisable du détail de séance (IW-01-C03) :
/// icône SF Symbols + titre + contenu, fond compact uniforme.
struct DetailSectionCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.bold())
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Nom d'une mesure, suivi d'un « i » quand elle a une fiche.
private struct DetailLabel: View {
    let text: String
    let size: CGFloat

    var body: some View {
        HStack(spacing: 2) {
            Text(text).lineLimit(1).minimumScaleFactor(0.75)
            if MetricGuide.named(text) != nil { Image(systemName: "info.circle").imageScale(.small).accessibilityHidden(true) }
        }
        .font(.system(size: size))
        .foregroundStyle(.secondary)
    }
}

/// Toute la case ouvre l'explication : un « i » seul serait trop petit pour le doigt.
private struct GuidedMetric<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder let content: Content
    @State private var shown = false

    var body: some View {
        if let guide = MetricGuide.named(title) {
            Button { shown = true } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Explique cette mesure"))
                .sheet(isPresented: $shown) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(guide.title).font(.headline)
                            Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                            Text(guide.plain).font(.footnote)
                            Text(tr("Calcul")).font(.footnote.weight(.semibold)).padding(.top, 4)
                            Text(guide.method).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
        } else { content }
    }
}

/// Tuile statistique (libellé + valeur monospacée) pour les grilles 2 colonnes.
struct DetailStatTile: View {
    let label: String
    let value: String

    var body: some View { GuidedMetric(title: label, value: value) { tile } }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 2) {
            DetailLabel(text: label, size: 9)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Ligne libellé / valeur compacte (listes de sections).
struct DetailValueRow: View {
    let label: String
    let value: String

    var body: some View { GuidedMetric(title: label, value: value) { row } }

    private var row: some View {
        HStack {
            DetailLabel(text: label, size: 11)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }
}

/// Légende de provenance (mesure Santé / calcul documenté / archive…) sous une
/// section : distingue mesures, calculs et données historiques (IW-01-C03).
struct DetailProvenanceCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 8))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Placeholder de chargement progressif d'une section avancée.
struct DetailLoadingLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            ProgressView()
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

/// Mention d'indisponibilité explicite d'une donnée (jamais masquée).
struct DetailUnavailableLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
