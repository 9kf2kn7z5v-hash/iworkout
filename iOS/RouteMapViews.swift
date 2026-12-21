import SwiftUI
import MapKit
import iWorkoutShared

// IW-UI-01-C04 §2 — Parcours : miniature STATIQUE (fond cartographique rendu par
// MKMapSnapshotter + tracé dessiné par-dessus) et carte interactive plein écran.
// La miniature n'intercepte aucun geste de défilement/zoom/déplacement : c'est
// une image simple avec un appui (ouverture du plein écran). Hors connexion, le
// fond cartographique est remplacé par un fond neutre (le tracé reste complet).

/// Mode de coloration du tracé sur la carte (par kilomètre, selon la métrique choisie).
enum TrackColorMode: String, CaseIterable, Identifiable {
    case none
    case pace
    case heartRate

    var id: String { rawValue }

    var label: String {
        if self == .none {
            return "Parcours"
        }
        if self == .pace {
            return "Allure"
        }
        return "FC"
    }

    /// Icône SF Symbols de la barre flottante plein écran (au-dessus du libellé).
    var symbol: String {
        if self == .none {
            return "point.topleft.down.to.point.bottomright.curvepath"
        }
        if self == .pace {
            return "speedometer"
        }
        return "heart.fill"
    }
}

// MARK: - Capture du fond cartographique

/// Capture asynchrone du fond de carte via MKMapSnapshotter, mise en cache
/// (région + taille + apparence) : le fond ne change pas avec le mode de
/// coloration, seule la superposition du tracé est re-rendue. Isolé au main
/// actor comme RouteThumbnailRenderer (NSCache non Sendable, Swift 6 strict).
@MainActor
final class RouteSnapshot: @unchecked Sendable {
    static let shared = RouteSnapshot()

    private let cache = NSCache<NSString, UIImage>()

    /// Fond cartographique pour la région (nil si indisponible, ex. hors connexion).
    func capture_image(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat) async -> UIImage? {
        var result: UIImage?
        let key = cache_key(region: region, pixelSize: pixelSize, scale: scale)
        if let cached = cache.object(forKey: key) {
            result = cached
        } else {
            let image = await snapshot(region: region, pixelSize: pixelSize, scale: scale)
            if let image {
                result = image
                cache.setObject(image, forKey: key)
            }
        }
        return result
    }

    private func snapshot(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = MKMapSnapshotter.Options()
            options.region = region
            options.size = pixelSize
            options.scale = scale
            options.pointOfInterestFilter = .excludingAll
            let snapshotter = MKMapSnapshotter(options: options)
            snapshotter.start { response, error in
                var image: UIImage?
                if let response, error == nil {
                    image = response.image
                }
                continuation.resume(returning: image)
            }
        }
    }

    private func cache_key(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat) -> NSString {
        let style = UIScreen.main.traitCollection.userInterfaceStyle
        return String(format: "%.6f|%.6f|%.6f|%.6f|%dx%d|%d|%ld",
                      region.center.latitude, region.center.longitude,
                      region.span.latitudeDelta, region.span.longitudeDelta,
                      Int(pixelSize.width), Int(pixelSize.height), Int(scale),
                      style.rawValue) as NSString
    }
}

// MARK: - Style et segments du tracé (mini + plein écran)

/// Logique commune de coloration du tracé (pure, partagée entre la miniature
/// statique et la carte plein écran) : le tracé de base est TOUJOURS dessiné ;
/// la coloration n'est qu'une superposition sur les segments réellement mesurés.
enum RouteTrackStyle {

    /// Segment coloré : indices des points GPS source + coordonnées réelles
    /// (pour la carte interactive) + couleur.
    struct ColoredSegment: Identifiable {
        let index: Int
        let pointIndices: [Int]
        let coordinates: [CLLocationCoordinate2D]
        let color: UIColor
        var id: Int { index }
    }

    /// Couleur du tracé de base : pleine en mode uni, neutre (gris) sous la
    /// coloration pour que les portions sans mesure restent visibles.
    static func base_color(mode: TrackColorMode) -> UIColor {
        var color = UIColor.gray.withAlphaComponent(0.45)
        if mode == .none {
            color = dynamic_ui(light: 0x245EE8, dark: 0x7199FF)
        }
        return color
    }

    /// Segments colorés : association par horodatage aux splits kilométriques.
    /// Vide en mode uni ou sans échelle exploitable : le tracé de base reste affiché.
    static func colored_segments(points: [GPSSample], splits: [SessionSplit], mode: TrackColorMode) -> [ColoredSegment] {
        var result: [ColoredSegment] = []
        if mode != .none {
            let bounds = scale_bounds(splits: splits, mode: mode)
            for split in splits {
                var indices: [Int] = []
                for (index, point) in points.enumerated() {
                    if point.timestamp >= split.startWall && point.timestamp <= split.endWall {
                        indices.append(index)
                    }
                }
                if indices.count >= 2 {
                    let color = color_for_split(split, bounds: bounds, mode: mode)
                    let coordinates = indices.map { points[$0].coordinate }
                    result.append(ColoredSegment(index: split.index, pointIndices: indices, coordinates: coordinates, color: color))
                }
            }
        }
        return result
    }

    /// Couleur du segment selon l'échelle réelle ; sans échelle exploitable
    /// (valeurs absentes ou constantes) : couleur neutre, jamais inventée.
    static func color_for_split(_ split: SessionSplit, bounds: (min: Double, max: Double)?, mode: TrackColorMode) -> UIColor {
        var result = UIColor.gray.withAlphaComponent(0.45)
        if let bounds, let value = split_value(split, mode: mode) {
            let fraction = (value - bounds.min) / (bounds.max - bounds.min)
            result = color_for_fraction(fraction)
        }
        return result
    }

    /// Bornes (min, max) de l'échelle ; nil si moins de 2 valeurs mesurées
    /// (valeurs constantes ou absentes : pas d'échelle inventée).
    static func scale_bounds(splits: [SessionSplit], mode: TrackColorMode) -> (min: Double, max: Double)? {
        var values: [Double] = []
        for candidate in splits {
            if let value = split_value(candidate, mode: mode) {
                values.append(value)
            }
        }
        var result: (min: Double, max: Double)?
        if values.count >= 2 {
            let minValue = values.min() ?? 0
            let maxValue = values.max() ?? 0
            if maxValue > minValue {
                result = (minValue, maxValue)
            }
        }
        return result
    }

    /// Teinte : 0,33 (vert) → 0 (rouge) quand la valeur s'aggrave.
    static func color_for_fraction(_ fraction: Double) -> UIColor {
        let clamped = min(1, max(0, fraction))
        let hue = 0.33 * (1.0 - clamped)
        return UIColor(hue: hue, saturation: 0.8, brightness: 0.9, alpha: 1.0)
    }

    /// Entrées de légende : bornes réelles de l'échelle (min/km ou bpm) ;
    /// en mode uni, seul le tracé complet est expliqué.
    static func legend_entries(splits: [SessionSplit], mode: TrackColorMode) -> [(color: UIColor, label: String)] {
        var entries: [(color: UIColor, label: String)] = []
        var neutralLabel = "Sans mesure"
        if mode == .none {
            neutralLabel = "Tracé complet"
        }
        entries.append((base_color(mode: mode), neutralLabel))
        if let bounds = scale_bounds(splits: splits, mode: mode) {
            entries.append((color_for_fraction(0), best_label(bounds, mode: mode)))
            entries.append((color_for_fraction(1), worst_label(bounds, mode: mode)))
        }
        return entries
    }

    static func best_label(_ bounds: (min: Double, max: Double), mode: TrackColorMode) -> String {
        var result = "meilleur"
        if mode == .pace {
            result = Formatters.pace_string(sec_per_km: bounds.min)
        } else {
            result = "\(Int(bounds.min.rounded())) bpm"
        }
        return result
    }

    static func worst_label(_ bounds: (min: Double, max: Double), mode: TrackColorMode) -> String {
        var result = "pire"
        if mode == .pace {
            result = Formatters.pace_string(sec_per_km: bounds.max)
        } else {
            result = "\(Int(bounds.max.rounded())) bpm"
        }
        return result
    }

    static func split_value(_ split: SessionSplit, mode: TrackColorMode) -> Double? {
        var result: Double?
        if mode == .pace {
            if let pace = split.paceSecPerKm, pace > 0 {
                result = pace
            }
        } else if mode == .heartRate {
            if let heartRate = split.avgHeartRate {
                result = heartRate
            }
        }
        return result
    }

    /// Couleur dynamique clair/sombre (mêmes valeurs que la charte IWTheme).
    static func dynamic_ui(light: UInt, dark: UInt) -> UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return hex(dark)
            }
            return hex(light)
        }
    }

    private static func hex(_ value: UInt) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

// MARK: - Rendu de la miniature statique

/// Composite final de la miniature : fond (carte ou neutre) + tracé de base +
/// segments colorés + départ/arrivée. Le tracé est projeté dans l'espace image
/// (même cadrage régional que le snapshot, ou normalisation hors ligne).
enum RouteComposite {

    /// Image finale (taille en points × scale) ; nil si moins de 2 points.
    static func render(
        background: UIImage?,
        backgroundColor: UIColor,
        trackPoints: [CGPoint],
        segments: [RouteCompositeSegment],
        baseColor: UIColor,
        size: CGSize,
        scale: CGFloat
    ) -> UIImage? {
        var result: UIImage?
        if trackPoints.count >= 2 {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            result = renderer.image { context in
                if let background {
                    background.draw(in: CGRect(origin: .zero, size: size))
                } else {
                    // Hors connexion : fond neutre, tracé complet (jamais masqué).
                    backgroundColor.setFill()
                    context.fill(CGRect(origin: .zero, size: size))
                }
                stroke_track(context.cgContext, points: trackPoints, color: baseColor, lineWidth: 3)
                for segment in segments {
                    stroke_track(context.cgContext, points: segment.points, color: segment.color, lineWidth: 4)
                }
                draw_dot(context.cgContext, center: trackPoints.first!, color: UIColor.systemGreen)
                draw_dot(context.cgContext, center: trackPoints.last!, color: UIColor.systemRed)
            }
        }
        return result
    }

    /// Segment projeté dans l'espace image (pour le composite).
    struct RouteCompositeSegment: Identifiable {
        let id: Int
        let points: [CGPoint]
        let color: UIColor
    }

    /// Projection des coordonnées dans la région rendue par le snapshot :
    /// conversion Mercator normalisée sur la région, identique au cadrage MapKit.
    /// La taille cible est celle du CANVAS DE RENDU (points, pas pixels).
    static func project_in_region(coordinates: [CLLocationCoordinate2D], region: MKCoordinateRegion, canvasSize: CGSize) -> [CGPoint] {
        var result: [CGPoint] = []
        let center = region.center
        let halfLat = region.span.latitudeDelta / 2.0
        let halfLon = region.span.longitudeDelta / 2.0
        let minLat = center.latitude - halfLat
        let maxLat = center.latitude + halfLat
        let minLon = center.longitude - halfLon
        let maxLon = center.longitude + halfLon
        let midLatRad = (center.latitude * .pi) / 180.0
        let lonFactor = cos(midLatRad)
        for coordinate in coordinates {
            let xNorm = (coordinate.longitude * lonFactor - (minLon * lonFactor)) / ((maxLon - minLon) * lonFactor)
            let yNorm = (coordinate.latitude - minLat) / (maxLat - minLat)
            let x = CGFloat(xNorm) * canvasSize.width
            let y = (1.0 - CGFloat(yNorm)) * canvasSize.height
            result.append(CGPoint(x: x, y: y))
        }
        return result
    }

    /// Projection hors ligne (hors connexion) : normalisation équirectangulaire
    /// corrigée par cos(moyenne latitude), aspect conservé. La taille cible est
    /// celle du canvas de rendu (points, pas pixels).
    static func project_offline(points: [GPSSample], into canvasSize: CGSize) -> [CGPoint] {
        var result: [CGPoint] = []
        if points.count >= 2 {
            let midLatitude = points.map(\.latitude).reduce(0, +) / Double(points.count)
            let longitudeFactor = cos(midLatitude * .pi / 180.0)
            var minX = Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            for point in points {
                let x = point.longitude * longitudeFactor
                let y = point.latitude
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
            let spanX = max(maxX - minX, 0.00001)
            let spanY = max(maxY - minY, 0.00001)
            let margin = 0.08
            let usableW = canvasSize.width * (1.0 - margin * 2.0)
            let usableH = canvasSize.height * (1.0 - margin * 2.0)
            let factor = min(usableW / CGFloat(spanX), usableH / CGFloat(spanY))
            let offsetX = (canvasSize.width - CGFloat(spanX) * factor) / 2.0
            let offsetY = (canvasSize.height - CGFloat(spanY) * factor) / 2.0
            for point in points {
                let x = CGFloat(point.longitude * longitudeFactor - minX) * factor + offsetX
                let y = canvasSize.height - (CGFloat(point.latitude - minY) * factor + offsetY)
                result.append(CGPoint(x: x, y: y))
            }
        }
        return result
    }

    private static func stroke_track(_ cgContext: CGContext, points: [CGPoint], color: UIColor, lineWidth: CGFloat) {
        if points.count >= 2 {
            let path = CGMutablePath()
            path.addLines(between: points)
            cgContext.saveGState()
            cgContext.addPath(path)
            cgContext.setStrokeColor(color.cgColor)
            cgContext.setLineWidth(lineWidth)
            cgContext.setLineJoin(.round)
            cgContext.setLineCap(.round)
            cgContext.strokePath()
            cgContext.restoreGState()
        }
    }

    private static func draw_dot(_ cgContext: CGContext, center: CGPoint, color: UIColor) {
        let radius: CGFloat = 5
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        cgContext.saveGState()
        color.setFill()
        cgContext.fillEllipse(in: rect)
        UIColor.white.setStroke()
        cgContext.setLineWidth(1.5)
        cgContext.strokeEllipse(in: rect)
        cgContext.restoreGState()
    }
}

// MARK: - Miniature statique

/// RoutePreview : miniature STATIQUE du parcours réel (pleine largeur, 210 pt,
/// coins 12 pt, cadrage automatique du parcours complet). Un appui ouvre la
/// carte interactive en plein écran ; aucun autre geste n'est intercepté.
struct RoutePreview: View {
    let points: [GPSSample]
    let splits: [SessionSplit]
    @Binding var colorMode: TrackColorMode

    @State private var previewImage: UIImage?
    @State private var showFullMap = false
    @Environment(\.self) private var environment

    /// Hauteur imposée par le mandat (200–220 pt) et la charte (210 pt).
    private let mapHeight: CGFloat = 210

    var body: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            Picker("Coloration", selection: $colorMode) {
                ForEach(TrackColorMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            // Identifiant dédié : sans lui, les tests UI confondraient ce
            // sélecteur avec celui de la carte allure/vitesse (« Allure »).
            .accessibilityIdentifier("route-mini-picker")
            track_area
            legend
        }
    }

    private var track_area: some View {
        GeometryReader { geo in
            Group {
                if let previewImage {
                    Image(uiImage: previewImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Rectangle()
                        .fill(IWTheme.background)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { showFullMap = true }
            .task(id: render_key(size: geo.size)) {
                await render_preview(size: geo.size)
            }
        }
        .frame(height: mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        .fullScreenCover(isPresented: $showFullMap) {
            FullscreenRouteMap(points: points, splits: splits, colorMode: $colorMode)
        }
        // Élément d'accessibilité unique : sans ce regroupement, l'identifiant
        // de la carte parente (« card-parcours ») se propage à la zone et masque
        // « route-mini » dans les tests UI.
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("route-mini")
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Parcours : ouvrir la carte en plein écran")
    }

    /// Clé de rendu : le fond est mis en cache ; le composite est re-fait
    /// uniquement si le mode, la taille ou le tracé changent.
    private struct RenderKey: Hashable {
        let mode: String
        let width: Int
        let height: Int
        let pointCount: Int
    }

    private func render_key(size: CGSize) -> RenderKey {
        RenderKey(mode: colorMode.rawValue, width: Int(size.width), height: Int(size.height), pointCount: points.count)
    }

    /// Rendu de la miniature : snapshot de la région englobante (ou fond neutre
    /// hors connexion) + tracé de base toujours visible + segments colorés.
    private func render_preview(size: CGSize) async {
        var result: UIImage?
        if size.width > 50, size.height > 50, points.count >= 2 {
            let scale = UIScreen.main.scale
            let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
            var trackPoints: [CGPoint] = []
            var mapImage: UIImage?
            // Le fond est capturé en pixels (netteté), mais le tracé est projeté
            // dans l'espace POINTS du canvas de rendu (le renderer applique
            // lui-même l'échelle de l'écran).
            if let region = GPSMath.bounding_region(points: points) {
                mapImage = await RouteSnapshot.shared.capture_image(region: region, pixelSize: pixelSize, scale: scale)
                let coordinates = points.map { $0.coordinate }
                trackPoints = RouteComposite.project_in_region(coordinates: coordinates, region: region, canvasSize: size)
            }
            if trackPoints.isEmpty {
                trackPoints = RouteComposite.project_offline(points: points, into: size)
            }
            let styled = RouteTrackStyle.colored_segments(points: points, splits: splits, mode: colorMode)
            var compositeSegments: [RouteComposite.RouteCompositeSegment] = []
            for segment in styled {
                let projected = segment.pointIndices.compactMap { index in
                    if index < trackPoints.count {
                        return trackPoints[index]
                    }
                    return nil
                }
                if projected.count >= 2 {
                    compositeSegments.append(RouteComposite.RouteCompositeSegment(id: segment.id, points: projected, color: segment.color))
                }
            }
            let resolvedBackground = IWTheme.background.resolve(in: environment)
            let backgroundColor = UIColor(
                red: CGFloat(resolvedBackground.red),
                green: CGFloat(resolvedBackground.green),
                blue: CGFloat(resolvedBackground.blue),
                alpha: CGFloat(resolvedBackground.opacity)
            )
            result = RouteComposite.render(
                background: mapImage,
                backgroundColor: backgroundColor,
                trackPoints: trackPoints,
                segments: compositeSegments,
                baseColor: RouteTrackStyle.base_color(mode: colorMode),
                size: size,
                scale: scale
            )
        }
        previewImage = result
    }

    /// Légende : couleurs et bornes réelles de l'échelle (ou tracé complet).
    private var legend: some View {
        HStack(spacing: 10) {
            ForEach(Array(RouteTrackStyle.legend_entries(splits: splits, mode: colorMode).enumerated()), id: \.offset) { entry in
                legend_swatch(color: Color(uiColor: entry.element.color), label: entry.element.label)
            }
        }
    }

    private func legend_swatch(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 14, height: 6)
            Text(label)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }
}

// MARK: - Carte interactive plein écran

/// Carte interactive plein écran (fullScreenCover) : la carte occupe tout
/// l'écran ; sélecteur Parcours/Allure/FC en barre flottante bas d'écran
/// (mode conservé depuis la miniature), boutons ronds de recentrage et de
/// fermeture en haut à droite. Aucun panneau opaque ne masque le tracé.
struct FullscreenRouteMap: View {
    let points: [GPSSample]
    let splits: [SessionSplit]
    @Binding var colorMode: TrackColorMode

    @Environment(\.dismiss) private var dismiss
    @Namespace private var mode_namespace
    // Cadrage initial explicite (région englobante) : jamais .automatic, qui
    // ré-adapterait la caméra quand les polylignes changent avec le mode.
    @State private var position: MapCameraPosition

    init(points: [GPSSample], splits: [SessionSplit], colorMode: Binding<TrackColorMode>) {
        self.points = points
        self.splits = splits
        self._colorMode = colorMode
        var initial: MapCameraPosition = .automatic
        if let region = GPSMath.bounding_region(points: points) {
            initial = .region(region)
        }
        _position = State(initialValue: initial)
    }

    var body: some View {
        Map(position: $position) {
            MapPolyline(coordinates: base_coordinates)
                .stroke(Color(uiColor: RouteTrackStyle.base_color(mode: colorMode)), lineWidth: 3)
            ForEach(colored_segments, id: \.index) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(Color(uiColor: segment.color), lineWidth: 4)
            }
            if let first = points.first {
                Marker("Départ", systemImage: "circle.fill", coordinate: first.coordinate)
                    .tint(.green)
            }
            if let last = points.last {
                Marker("Arrivée", systemImage: "flag.checkered", coordinate: last.coordinate)
                    .tint(.red)
            }
        }
        // Identifiant posé sur la carte AVANT les safeAreaInset : posé après,
        // il se propagerait au contenu des bandeaux et masquerait les
        // identifiants des boutons (comportement SwiftUI vérifié en test UI).
        .accessibilityIdentifier("route-fullscreen")
        .safeAreaInset(edge: .top, alignment: .trailing) {
            HStack(spacing: 10) {
                Button {
                    recenter()
                } label: {
                    floating_icon(systemName: "scope")
                }
                .accessibilityIdentifier("route-recenter")
                .accessibilityLabel("Recentrer sur le parcours")
                Button {
                    dismiss()
                } label: {
                    floating_icon(systemName: "xmark")
                }
                .accessibilityIdentifier("route-close")
                .accessibilityLabel("Fermer la carte")
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, 10)
        }
        .safeAreaInset(edge: .bottom) {
            mode_bar
        }
    }

    /// Barre flottante de sélection du mode (ergonomie barre Photos iOS 26) :
    /// capsule translucide centrée horizontalement, largeur ajustée au contenu,
    /// marges latérales symétriques, 8 pt au-dessus de la safe area inférieure.
    /// Fixe et centrée quel que soit le déplacement de la carte.
    private var mode_bar: some View {
        mode_bar_glass
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
    }

    /// Fond de la capsule : Liquid Glass natif (iOS 26) avec repli matériau
    /// translucide (iOS 17), dans les deux modes clair et sombre.
    @ViewBuilder
    private var mode_bar_glass: some View {
        let bar = HStack(spacing: 4) {
            ForEach(TrackColorMode.allCases) { mode in
                mode_button(mode)
            }
        }
        .padding(4)
        if #available(iOS 26.0, *) {
            bar.glassEffect(.regular, in: Capsule())
        } else {
            bar.background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// Bouton d'un mode : icône SF Symbols au-dessus du libellé (11 pt,
    /// Dynamic Type), largeur identique pour les trois modes, halo animé sur
    /// le mode actif (matchedGeometryEffect).
    private func mode_button(_ mode: TrackColorMode) -> some View {
        var weight: Font.Weight = .regular
        if colorMode == mode {
            weight = .semibold
        }
        return Button {
            select_mode(mode)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 17, weight: .medium))
                Text(mode.label)
                    .font(.caption2)
                    .fontWeight(weight)
            }
            .foregroundStyle(mode_foreground(mode))
            .frame(width: 84, height: 44)
            .background {
                if colorMode == mode {
                    Capsule()
                        .fill(IWTheme.accent)
                        .matchedGeometryEffect(id: "active-mode", in: mode_namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("route-mode-" + mode.rawValue)
        .accessibilityLabel(mode.label)
        .accessibilityAddTraits(mode_traits(mode))
    }

    /// Couleur du contenu d'un bouton : blanc sur le mode actif (halo accent),
    /// secondaire sinon — lisible en mode clair comme en mode sombre.
    private func mode_foreground(_ mode: TrackColorMode) -> Color {
        var result = IWTheme.textSecondary
        if colorMode == mode {
            result = .white
        }
        return result
    }

    /// Trait « sélectionné » porté par le mode actif (utilisé par les tests UI).
    private func mode_traits(_ mode: TrackColorMode) -> AccessibilityTraits {
        var traits = AccessibilityTraits()
        if colorMode == mode {
            traits.formUnion(.isSelected)
        }
        return traits
    }

    /// Bascule du mode avec animation fluide du halo actif ; la caméra n'est
    /// jamais touchée : cadrage, zoom et tracé sont conservés.
    private func select_mode(_ mode: TrackColorMode) {
        if colorMode != mode {
            withAnimation(.snappy(duration: 0.28)) {
                colorMode = mode
            }
        }
    }

    /// Bouton circulaire flottant des actions en haut à droite : verre natif
    /// (iOS 26) avec repli matériau translucide (iOS 17).
    @ViewBuilder
    private func floating_icon(systemName: String) -> some View {
        let icon = Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(IWTheme.textPrimary)
            .frame(width: 38, height: 38)
        if #available(iOS 26.0, *) {
            icon.glassEffect(.regular, in: Circle())
        } else {
            icon.background(.ultraThinMaterial, in: Circle())
        }
    }

    /// Géométrie de base : tous les points GPS, jamais modifiée.
    private var base_coordinates: [CLLocationCoordinate2D] {
        points.map { $0.coordinate }
    }

    private var colored_segments: [RouteTrackStyle.ColoredSegment] {
        RouteTrackStyle.colored_segments(points: points, splits: splits, mode: colorMode)
    }

    /// Recentrage sur le parcours complet (région englobante).
    private func recenter() {
        if let region = GPSMath.bounding_region(points: points) {
            position = .region(region)
        }
    }
}
