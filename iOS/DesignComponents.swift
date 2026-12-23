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
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardPadding) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(IWTheme.sectionTitle())
                    .foregroundStyle(IWTheme.textPrimary)
            }
            .iw_accessibility_id(headerAccessibilityID)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IWTheme.cardPadding)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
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
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            Text(value)
                .font(value_font)
                .foregroundStyle(IWTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private var value_font: Font {
        if size == .primary {
            return IWTheme.cardValue()
        }
        return IWTheme.secondaryValue()
    }
}

/// État indisponible compact et explicite (jamais de valeur inventée).
struct UnavailableNote: View {
    let message: String
    var systemImage: String = "circle.dashed"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(IWTheme.textSecondary)
            Text(message)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Rangée libellé/valeur dans une carte (remplace les anciennes InfoRow brutes).
struct DetailRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(IWTheme.labelMedium())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Miniature carrée du parcours réel : tracé dessiné sur Canvas (déterministe,
/// hors ligne) et rendu mis en cache ; jamais une Map interactive par cellule.
struct RouteThumbnail: View {
    let points: [GPSSample]
    var size: CGFloat = 64
    var tint: Color = IWTheme.metricDistance
    /// Fond de la miniature : suit l'apparence (clair/sombre) courante.
    var background: Color = IWTheme.background

    @Environment(\.self) private var environment

    var body: some View {
        // Couleurs résolues dans l'environnement courant pour un rendu UIKit
        // fidèle à l'apparence (le cache distingue les deux variantes).
        let resolvedTint = tint.resolve(in: environment)
        let resolvedBackground = background.resolve(in: environment)
        Group {
            if let image = RouteThumbnailRenderer.shared.image(for: points, size: size, tint: Self.ui_color(resolvedTint), background: Self.ui_color(resolvedBackground)) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(IWTheme.background)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    /// Conversion d'une couleur résolue en UIColor statique (pour le rendu UIKit).
    private static func ui_color(_ resolved: Color.Resolved) -> UIColor {
        UIColor(red: CGFloat(resolved.red), green: CGFloat(resolved.green), blue: CGFloat(resolved.blue), alpha: CGFloat(resolved.opacity))
    }
}

/// Rendu et cache des miniatures de parcours (UIGraphicsImageRenderer).
/// Isolé au main actor : le rendu est déclenché depuis les vues (thread principal).
@MainActor
final class RouteThumbnailRenderer: @unchecked Sendable {
    static let shared = RouteThumbnailRenderer()

    private let cache = NSCache<NSString, UIImage>()

    /// Image rendue pour un tracé (nil si moins de 2 points). Les couleurs
    /// sont statiques (résolues par l'appelant) : la clé de cache les distingue.
    func image(for points: [GPSSample], size: CGFloat, tint: UIColor, background: UIColor) -> UIImage? {
        var result: UIImage?
        if points.count >= 2 {
            var hasher = Hasher()
            hasher.combine(points)
            let key = "\(hasher.finalize())-\(Int(size))-\(color_key(tint))-\(color_key(background))" as NSString
            if let cached = cache.object(forKey: key) {
                result = cached
            } else {
                let rendered = render(points: points, size: size, tint: tint, background: background)
                if let rendered {
                    cache.setObject(rendered, forKey: key)
                }
                result = rendered
            }
        }
        return result
    }

    /// Empreinte stable d'une couleur statique pour la clé de cache.
    private func color_key(_ color: UIColor) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return String(format: "%.3f,%.3f,%.3f,%.3f", red, green, blue, alpha)
    }

    private func render(points: [GPSSample], size: CGFloat, tint: UIColor, background: UIColor) -> UIImage? {
        let scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: make_format(scale: scale))
        let image = renderer.image { context in
            // Fond de surface arrondi (apparence courante).
            let path = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: size, height: size), cornerRadius: 10)
            background.setFill()
            path.fill()
            // Normalisation du tracé dans le carré (marge 10 %).
            var minLat = points[0].latitude
            var maxLat = points[0].latitude
            var minLon = points[0].longitude
            var maxLon = points[0].longitude
            for point in points {
                minLat = min(minLat, point.latitude)
                maxLat = max(maxLat, point.latitude)
                minLon = min(minLon, point.longitude)
                maxLon = max(maxLon, point.longitude)
            }
            let latSpan = max(maxLat - minLat, 0.00001)
            let lonSpan = max(maxLon - minLon, 0.00001)
            let margin = size * 0.12
            let usable = size - margin * 2
            let uiPath = UIBezierPath()
            var first = true
            for point in points {
                let x = margin + (point.longitude - minLon) / lonSpan * usable
                let y = size - margin - (point.latitude - minLat) / latSpan * usable
                if first {
                    uiPath.move(to: CGPoint(x: x, y: y))
                    first = false
                } else {
                    uiPath.addLine(to: CGPoint(x: x, y: y))
                }
            }
            tint.setStroke()
            uiPath.lineWidth = max(2, size * 0.045)
            uiPath.lineJoinStyle = .round
            uiPath.lineCapStyle = .round
            uiPath.stroke()
            // Départ (vert) et arrivée (rouge).
            draw_dot(context.cgContext, at: position(of: points[0], minLat: minLat, maxLat: maxLat, minLon: minLon, maxLon: maxLon, latSpan: latSpan, lonSpan: lonSpan, margin: margin, usable: usable, size: size), color: UIColor.systemGreen)
            draw_dot(context.cgContext, at: position(of: points[points.count - 1], minLat: minLat, maxLat: maxLat, minLon: minLon, maxLon: maxLon, latSpan: latSpan, lonSpan: lonSpan, margin: margin, usable: usable, size: size), color: UIColor.systemRed)
        }
        return image
    }

    private func make_format(scale: CGFloat) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return format
    }

    private func position(of point: GPSSample, minLat: Double, maxLat: Double, minLon: Double, maxLon: Double, latSpan: Double, lonSpan: Double, margin: CGFloat, usable: CGFloat, size: CGFloat) -> CGPoint {
        let x = margin + CGFloat((point.longitude - minLon) / lonSpan) * usable
        let y = size - margin - CGFloat((point.latitude - minLat) / latSpan) * usable
        return CGPoint(x: x, y: y)
    }

    private func draw_dot(_ cgContext: CGContext, at center: CGPoint, color: UIColor) {
        let radius = 3.5
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        cgContext.saveGState()
        color.setFill()
        cgContext.fillEllipse(in: rect)
        cgContext.restoreGState()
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
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IWTheme.textSecondary)
                    Text(stat.value)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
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
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                        }
                    } else {
                        AxisValueLabel(anchor: anchor)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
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
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                        }
                    } else {
                        AxisValueLabel()
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            .frame(height: height)
    }
}
