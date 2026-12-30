import SwiftUI
import iWorkoutShared

// États communs des graphiques et des sections asynchrones. Trois situations ne
// doivent jamais se confondre : la lecture est en cours, la donnée n'existe pas,
// ou la lecture a échoué.

/// Avancement d'une section dont les données arrivent de façon asynchrone.
enum LoadPhase: Equatable {
    case loading
    case ready
    case failed(String)

    var isLoading: Bool { self == .loading }
    var failure: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// Silhouette de courbe affichée pendant une lecture. Elle occupe la hauteur du
/// graphique attendu pour que la page ne se décale pas à l'arrivée des données.
struct ChartSkeleton: View {
    var height: CGFloat = 150
    var label = tr("Lecture des mesures en cours")

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(IWTheme.separator.opacity(0.35))
            .overlay {
                SkeletonCurve()
                    .stroke(IWTheme.separator, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .padding(.vertical, height * 0.22)
                    .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .modifier(Breathing(low: 0.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }
}

/// Attente qui respire. L'animation ne porte que sur l'opacité : posée sur toute la vue, elle rejouait
/// aussi sans fin son changement de place, et la silhouette sortait de sa carte.
private struct Breathing: ViewModifier {
    let low: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    func body(content: Content) -> some View {
        content
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.95).repeatForever(autoreverses: true)) { $0.opacity(dimmed ? low : 1) }
            .onAppear { dimmed = !reduceMotion }
    }
}

private struct SkeletonCurve: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 40
        for index in 0...steps {
            let x = Double(index) / Double(steps)
            let y = 0.5 + 0.28 * sin(x * 7.2) + 0.16 * sin(x * 17 + 1)
            let point = CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// Lignes de texte en attente, aux dimensions des lignes définitives.
struct RowsSkeleton: View {
    var rows = 3
    var label = tr("Calcul en cours")

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<max(1, rows), id: \.self) { index in
                HStack {
                    Capsule().frame(width: index % 2 == 0 ? 130 : 96, height: 11)
                    Spacer()
                    Capsule().frame(width: 62, height: 11)
                }
            }
        }
        .foregroundStyle(IWTheme.separator)
        .padding(.vertical, 6)
        .modifier(Breathing(low: 0.45))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Erreur technique : la donnée peut exister, sa lecture a échoué.
struct LoadFailureNote: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textPrimary)
            if let retry {
                Button(tr("Réessayer"), systemImage: "arrow.clockwise", action: retry)
                    .font(IWTheme.labelMedium())
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("retry-loading")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }
}

/// Enchaîne les trois états autour d'un graphique, à hauteur constante.
struct ChartStateView<Content: View>: View {
    let phase: LoadPhase
    var isEmpty = false
    var height: CGFloat = 150
    /// Explication de l'absence, puis mesure qui la lèverait.
    var emptyMessage = tr("Aucune mesure sur cette période.")
    var unlock: String? = nil
    var systemImage = "chart.xyaxis.line"
    var retry: (() -> Void)? = nil
    @ViewBuilder let content: Content

    var body: some View {
        switch phase {
        case .loading where isEmpty:
            ChartSkeleton(height: height)
        case .failed(let message) where isEmpty:
            LoadFailureNote(message: message, retry: retry)
        default:
            if isEmpty {
                UnavailableNote(message: emptyMessage, systemImage: systemImage, unlock: unlock)
            } else {
                content
                if let message = phase.failure {
                    LoadFailureNote(message: message, retry: retry)
                }
            }
        }
    }
}

/// Première préparation de l'historique, ou reprise après une mise à jour du format.
struct IndexingNote: View {
    let done: Int
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr(grouped: "Préparation de l’historique · \(done) sur \(total)"))
                .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            ProgressView(value: Double(min(done, total)), total: Double(max(1, total)))
        }
        .padding(IWTheme.cardPadding)
        .iw_card()
        .accessibilityElement(children: .combine)
    }
}
