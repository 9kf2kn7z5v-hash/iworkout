import SwiftUI
import Charts
import iWorkoutShared

// Composants réutilisables de l'identité iWorkout (IW-UI-01) :
// cartes de section, cartes métriques, miniatures de parcours,
// lignes de splits et états indisponibles.

/// Applique un identifiant d'accessibilité uniquement s'il est fourni.
extension View {
    @ViewBuilder
    func iw_accessibility_id(_ id: String?) -> some View {
        if let id {
            self.accessibilityIdentifier(id)
        } else {
            self
        }
    }
}

/// Carte de section : surface arrondie, titre 20 pt semibold avec icône teintée.
struct SectionCard<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var tint: Color = IWTheme.accent
    /// Identifiant porté par l'EN-TÊTE seul (icône + titre) : posé sur toute la
    /// carte, il se propagerait aux enfants du contenu et masquerait leurs
    /// propres identifiants (comportement SwiftUI vérifié en test UI).
    var headerAccessibilityID: String? = nil
    /// Fiche explicative ouverte depuis l'en-tête.
    var guide: MetricGuide? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardPadding) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(IWTheme.sectionTitle())
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(IWTheme.sectionTitle())
                    .foregroundStyle(IWTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .iw_accessibility_id(headerAccessibilityID)
                if let guide = guide ?? .named(title) {
                    Spacer(minLength: 0)
                    GuideButton(guide: guide).padding(.vertical, -8)
                }
            }
            content.labeledContentStyle(CardValueStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IWTheme.cardPadding)
        .iw_card()
    }
}

/// Libellé et valeur dans une carte : la valeur se lit en premier. Le style du système fait l'inverse.
struct CardValueStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.label.foregroundStyle(IWTheme.textSecondary)
            Spacer(minLength: 0)
            configuration.content.fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary).multilineTextAlignment(.trailing)
        }
    }
}

/// Carte métrique compacte : libellé 13 pt, valeur monospacée, icône optionnelle.
struct MetricCard: View {
    let title: String
    let value: String
    var systemImage: String? = nil
    var tint: Color = IWTheme.textPrimary
    /// Taille de la valeur : .primary (24 pt) ou .secondary (22 pt).
    var size: MetricCardValueSize = .primary

    enum MetricCardValueSize {
        case primary
        case secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                GuideDot(title: title, value: value).padding(.trailing, -10)
            }
            Text(value)
                .font(value_font)
                .foregroundStyle(IWTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius, style: .continuous))
    }

    private var value_font: Font {
        if size == .primary {
            return IWTheme.cardValue()
        }
        return IWTheme.secondaryValue()
    }
}

/// Donnée absente : ce qui manque, puis ce qui permettrait de l'obtenir.
struct UnavailableNote: View {
    let message: String
    var systemImage: String = "circle.dashed"
    /// Mesure ou condition qui débloque la donnée (« Porter la montre la nuit »).
    var unlock: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .font(.footnote)
                .foregroundStyle(IWTheme.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(message)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                if let unlock {
                    Text(tr(grouped: "Pour l’obtenir : \(unlock)"))
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textPrimary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
    }
}

/// Rangée libellé/valeur dans une carte (remplace les anciennes InfoRow brutes).
struct DetailRow: View {
    let title: String
    let value: String
    var guide: MetricGuide? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(title)
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textSecondary)
            GuideDot(title: title, value: value, guide: guide, pitch: 22)
            Spacer(minLength: 12)
            Text(value)
                .font(IWTheme.labelMedium())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Miniature du parcours réel, dessinée depuis la silhouette indexée. Les proportions
/// géographiques sont conservées.
struct RouteThumbnail: View {
    let shape: RouteShape
    var size: CGFloat = 64
    var tint: Color = IWTheme.metricDistance

    var body: some View {
        Canvas { context, canvas in
            let lines = shape.segments
            let all = lines.flatMap { $0 }
            guard let first = all.first, let last = all.last,
                  let south = all.map(\.latitude).min(), let north = all.map(\.latitude).max(),
                  let west = all.map(\.longitude).min(), let east = all.map(\.longitude).max() else { return }
            let ratio = max(0.01, cos((south + north) / 2 * .pi / 180))
            let width = max((east - west) * ratio, 0.00001), height = max(north - south, 0.00001)
            let margin = canvas.width * 0.14
            let scale = min((canvas.width - 2 * margin) / width, (canvas.height - 2 * margin) / height)
            func place(_ point: TrackCoordinate) -> CGPoint {
                CGPoint(x: canvas.width / 2 + ((point.longitude - west) * ratio - width / 2) * scale,
                        y: canvas.height / 2 - (point.latitude - south - height / 2) * scale)
            }
            for line in lines {
                var path = Path()
                path.addLines(line.map(place))
                context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: max(2, size * 0.045), lineCap: .round, lineJoin: .round))
            }
            for (point, color) in [(first, Color.green), (last, Color.red)] {
                let center = place(point)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color(color))
            }
        }
        .frame(width: size, height: size)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
        .accessibilityHidden(true)
    }
}

/// Vignette d'une activité : silhouette du parcours, ou icône du sport sans parcours.
struct ActivityThumbnail: View {
    @Environment(PhoneAppModel.self) private var model
    let entry: HistoryEntry
    var size: CGFloat = 64
    @State private var fetched: RouteShape?

    var body: some View {
        Group {
            if let shape = entry.routeShape ?? fetched, !shape.isEmpty {
                RouteThumbnail(shape: shape, size: size)
            } else {
                Image(systemName: ActivityTypePresentation.icon(for: entry.activityTypeName))
                    .font(.title3)
                    .foregroundStyle(IWTheme.textSecondary)
                    .frame(width: size, height: size)
                    .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
            }
        }
        .task(id: entry.id) {
            guard entry.routeShape == nil, let id = entry.healthID else { return }
            fetched = await model.route_shape(uuid: id)
        }
    }
}

/// Indicateurs min/moyenne/max affichés au-dessus d'un graphique de performance.
struct ChartStatChips: View {
    let stats: [(label: String, value: String)]
    var tint: Color = IWTheme.textSecondary

    var body: some View {
        HStack(spacing: 8) {
            ForEach(stats, id: \.label) { stat in
                VStack(spacing: 1) {
                    Text(stat.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(IWTheme.textSecondary)
                    Text(stat.value)
                        .font(.system(.caption, design: IWTheme.numbers, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

// MARK: - Style graphique commun (IW-UI-01-C02)

extension View {
    /// Style commun des courbes de séance : grille discrète, libellés 10 pt,
    /// hauteur standard. `yTick` reformate les graduations d'axe selon l'unité
    /// de la métrique (ex. allure en min:s/km) ; `xTick` reformate les graduations
    /// d'abscisse numérique (km ou secondes écoulées, IW-UI-01-C04) ; sans
    /// formatteur, valeurs numériques par défaut.
    func iw_chart_style(yTick: ((Double) -> String)? = nil, xTick: ((Double) -> String)? = nil, xValues: [Double], height: CGFloat = 150) -> some View {
        self
            .chartXAxis {
                AxisMarks(values: xValues) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                        .foregroundStyle(IWTheme.separator.opacity(0.8))
                    let raw = value.as(Double.self)
                    let anchor: UnitPoint = raw == xValues.first ? .topLeading : (raw == xValues.last ? .topTrailing : .top)
                    if let xTick, let raw {
                        AxisValueLabel(anchor: anchor) {
                            Text(xTick(raw))
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                        }
                    } else {
                        AxisValueLabel(anchor: anchor)
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.7))
                        .foregroundStyle(IWTheme.separator)
                    if let yTick, let raw = value.as(Double.self) {
                        AxisValueLabel {
                            Text(yTick(raw))
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                        }
                    } else {
                        AxisValueLabel()
                            .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            .frame(height: height)
    }
}

/// Range les éléments côte à côte et passe à la ligne quand la largeur manque.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// Étire les éléments pour remplir chaque ligne.
    var fills = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], origin = CGPoint.zero, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite && !fills ? width : nil, height: nil))
            // Demi-point toléré : la largeur reçue est arrondie, le dernier élément passerait dessous sans raison.
            if origin.x > 0, origin.x + size.width > width + 0.5 {
                origin = CGPoint(x: 0, y: origin.y + line + spacing)
                line = 0
            }
            frames.append(CGRect(origin: origin, size: size))
            origin.x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, origin.x - spacing)
        }
        if fills, width.isFinite {
            for line in Dictionary(grouping: frames.indices, by: { frames[$0].minY }).values {
                let extra = (width - (line.map { frames[$0].maxX }.max() ?? width)) / CGFloat(line.count)
                for (rank, index) in line.sorted().enumerated() {
                    frames[index].origin.x += extra * CGFloat(rank)
                    frames[index].size.width += extra
                }
            }
            widest = width
        }
        return (frames, CGSize(width: widest, height: origin.y + line))
    }
}
