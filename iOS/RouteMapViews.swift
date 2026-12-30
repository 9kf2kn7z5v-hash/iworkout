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
            return tr("Parcours")
        }
        if self == .pace {
            return tr("Allure")
        }
        return tr("FC")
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

    private final class SnapshotValue: @unchecked Sendable {
        let snapshot: MKMapSnapshotter.Snapshot
        init(_ snapshot: MKMapSnapshotter.Snapshot) { self.snapshot = snapshot }
    }

    private let cache = NSCache<NSString, MKMapSnapshotter.Snapshot>()
    private var inFlight: [String: Task<SnapshotValue?, Never>] = [:]

    private init() { cache.countLimit = 100 }

    /// Fond cartographique pour la région (nil si indisponible, ex. hors connexion).
    func capture(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat, dark: Bool) async -> MKMapSnapshotter.Snapshot? {
        let key = cache_key(region: region, pixelSize: pixelSize, scale: scale, dark: dark)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let identifier = key as String
        if let task = inFlight[identifier] { return await task.value?.snapshot }
        let task = Task { @MainActor in
            await self.snapshot(region: region, pixelSize: pixelSize, scale: scale, dark: dark).map(SnapshotValue.init)
        }
        inFlight[identifier] = task
        let result = await task.value
        inFlight[identifier] = nil
        if let result { cache.setObject(result.snapshot, forKey: key) }
        return result?.snapshot
    }

    private func snapshot(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat, dark: Bool) async -> MKMapSnapshotter.Snapshot? {
        let value: SnapshotValue? = await withCheckedContinuation { continuation in
            let options = MKMapSnapshotter.Options()
            options.region = region
            options.size = pixelSize
            options.traitCollection = UITraitCollection { traits in
                traits.userInterfaceStyle = dark ? .dark : .light
                traits.displayScale = scale
            }
            options.pointOfInterestFilter = .excludingAll
            let snapshotter = MKMapSnapshotter(options: options)
            snapshotter.start { response, error in
                continuation.resume(returning: error == nil ? response.map(SnapshotValue.init) : nil)
            }
        }
        return value?.snapshot
    }

    private func cache_key(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat, dark: Bool) -> NSString {
        String(format: "%.6f|%.6f|%.6f|%.6f|%dx%d|%d|%d",
                      region.center.latitude, region.center.longitude,
                      region.span.latitudeDelta, region.span.longitudeDelta,
                      Int(pixelSize.width), Int(pixelSize.height), Int(scale),
                      dark ? 1 : 0) as NSString
    }
}

// MARK: - Style et segments du tracé (mini + plein écran)

/// Logique commune de coloration du tracé (pure, partagée entre la miniature
/// statique et la carte plein écran) : le tracé de base est TOUJOURS dessiné ;
/// la coloration n'est qu'une superposition sur les segments réellement mesurés.
enum RouteTrackStyle {

    /// Portion colorée : coordonnées réelles entre deux instants, et couleur.
    struct ColoredSegment: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        let color: UIColor
    }

    /// Couleur du tracé de base : pleine en mode uni, neutre (gris) sous la
    /// coloration pour que les portions sans mesure restent visibles.
    static func base_color(mode: TrackColorMode) -> UIColor {
        var color = UIColor.gray.withAlphaComponent(0.45)
        if mode == .none {
            let tone = IWTheme.colors.routeTone
            color = dynamic_ui(light: tone.light, dark: tone.dark)
        }
        return color
    }

    /// Segments colorés : association par horodatage aux splits kilométriques.
    /// Vide en mode uni ou sans échelle exploitable : le tracé de base reste affiché.
    static func colored_segments(_ geometry: RouteGeometry, splits: [SessionSplit], mode: TrackColorMode) -> [ColoredSegment] {
        guard mode != .none, let bounds = scale_bounds(splits: splits, mode: mode) else { return [] }
        var result: [ColoredSegment] = []
        for split in splits where split_value(split, mode: mode) != nil {
            let color = color_for_split(split, bounds: bounds, mode: mode)
            for portion in geometry.portions(from: split.startWall, to: split.endWall) {
                result.append(ColoredSegment(id: result.count, coordinates: portion.map(\.location), color: color))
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
        var neutralLabel = tr("Sans mesure")
        if mode == .none {
            neutralLabel = tr("Tracé complet")
        }
        entries.append((base_color(mode: mode), neutralLabel))
        if let bounds = scale_bounds(splits: splits, mode: mode) {
            entries.append((color_for_fraction(0), best_label(bounds, mode: mode)))
            entries.append((color_for_fraction(1), worst_label(bounds, mode: mode)))
        }
        return entries
    }

    static func best_label(_ bounds: (min: Double, max: Double), mode: TrackColorMode) -> String {
        var result = tr("meilleur")
        if mode == .pace {
            result = Formatters.pace_string(sec_per_km: bounds.min)
        } else {
            result = "\(Int(bounds.min.rounded())) bpm"
        }
        return result
    }

    static func worst_label(_ bounds: (min: Double, max: Double), mode: TrackColorMode) -> String {
        var result = tr("pire")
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
        tracks: [[CGPoint]],
        segments: [RouteCompositeSegment],
        baseColor: UIColor,
        size: CGSize,
        scale: CGFloat
    ) -> UIImage? {
        var result: UIImage?
        if let first = tracks.first?.first, let last = tracks.last?.last {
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
                for track in tracks {
                    stroke_track(context.cgContext, points: track, color: baseColor, lineWidth: 3)
                }
                for segment in segments {
                    stroke_track(context.cgContext, points: segment.points, color: segment.color, lineWidth: 4)
                }
                draw_dot(context.cgContext, center: first, color: UIColor.systemGreen)
                draw_dot(context.cgContext, center: last, color: UIColor.systemRed)
            }
        }
        return result
    }

    /// Segment projeté dans l'espace image (pour le composite).
    struct RouteCompositeSegment: Sendable {
        let points: [CGPoint]
        let color: UIColor
    }

    /// Projection sans fond de carte : plan local corrigé par cos(latitude), aspect
    /// conservé. La taille cible est celle du canvas de rendu (points, pas pixels).
    static func project(_ lines: [[TrackCoordinate]], into size: CGSize) -> [[CGPoint]] {
        let all = lines.flatMap { $0 }
        guard all.count >= 2 else { return [] }
        let factor = cos(all.reduce(0) { $0 + $1.latitude } / Double(all.count) * .pi / 180)
        let xs = all.map { $0.longitude * factor }, ys = all.map(\.latitude)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [] }
        let spanX = max(maxX - minX, 0.00001), spanY = max(maxY - minY, 0.00001)
        let margin = 0.08
        let scale = min(size.width * (1 - margin * 2) / spanX, size.height * (1 - margin * 2) / spanY)
        let offsetX = (size.width - spanX * scale) / 2, offsetY = (size.height - spanY * scale) / 2
        return lines.map { line in
            line.map { CGPoint(x: ($0.longitude * factor - minX) * scale + offsetX, y: size.height - (($0.latitude - minY) * scale + offsetY)) }
        }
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

/// Orientation de la carte. Objet à part : elle change à chaque image d'une rotation, et seule la pastille du vent
/// la lit. Dans l'état de la page, elle ferait reconstruire tout le tracé.
@MainActor @Observable private final class MapHeading { var degrees = 0.0 }

/// La pointe indique d'où vient le vent, dans le repère de la carte.
private struct MapWindIndicator: View {
    let fromDegrees: Double
    var heading: MapHeading?
    /// Sur la carte plein écran : grande pastille pleine, lisible sur n'importe quel fond.
    var prominent = false

    private var angle: Angle { .degrees(WindMath.normalized_degrees(WindMath.travel_direction(from_degrees: fromDegrees) - (heading?.degrees ?? 0))) }

    var body: some View {
        Group { if prominent { large } else { small } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr(grouped: "Vent venant de \(WindMath.cardinal_name(fromDegrees)), soufflant vers \(WindMath.cardinal_name(WindMath.travel_direction(from_degrees: fromDegrees)))"))
    }

    private var large: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up")
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(IWTheme.accent)
                .rotationEffect(angle)
                .frame(width: 42, height: 42)
                .background(IWTheme.onAccent, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Vent de")).font(.caption.weight(.medium))
                Text(WindMath.cardinal_name(fromDegrees)).font(.title3.weight(.bold))
            }
            .foregroundStyle(IWTheme.onAccent)
        }
        .padding(5).padding(.trailing, 13)
        .background(IWTheme.accent, in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.5) }
        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
    }

    private var small: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .rotationEffect(angle)
            Text(tr(grouped: "Vent de \(WindMath.cardinal_name(fromDegrees))"))
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
    }
}

/// RoutePreview : miniature STATIQUE du parcours réel (pleine largeur, 210 pt,
/// coins 12 pt, cadrage automatique du parcours complet). Un appui ouvre la
/// carte interactive en plein écran ; aucun autre geste n'est intercepté.
struct RoutePreview: View {
    let geometry: RouteGeometry
    let splits: [SessionSplit]
    @Binding var colorMode: TrackColorMode
    var windFromDegrees: Double? = nil
    var compact = false

    @State private var showFullMap = false

    /// Hauteur commune à la miniature et à son squelette : la page ne se décale pas.
    static let mapHeight: CGFloat = 247

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            track_area
            if !compact {
                Picker(tr("Coloration du parcours"), selection: $colorMode) {
                    ForEach(TrackColorMode.allCases) { mode in
                        Label(mode.label, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("route-mini-picker")
                if colorMode != .none { legend }
            }
        }
    }

    // MapKit projette fond et polylignes dans le même système de coordonnées.
    // La miniature utilise ainsi exactement la géométrie de la carte ouverte.
    private var track_area: some View {
        Group {
            if compact {
                RouteImage(geometry: geometry, splits: splits, mode: colorMode)
            } else {
                Map(initialPosition: .region(geometry.region), interactionModes: []) {
                    ForEach(Array(geometry.lines.enumerated()), id: \.offset) { _, line in
                        let coordinates = line.coordinates.map(\.location)
                        MapPolyline(coordinates: coordinates).stroke(.white, lineWidth: 6)
                        MapPolyline(coordinates: coordinates)
                            .stroke(Color(uiColor: RouteTrackStyle.base_color(mode: colorMode)), lineWidth: 4)
                    }
                    ForEach(RouteTrackStyle.colored_segments(geometry, splits: splits, mode: colorMode)) { segment in
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(Color(uiColor: segment.color), lineWidth: 4)
                    }
                    if let start = geometry.start { endpoint(tr("Départ"), start, .green) }
                    if let finish = geometry.finish { endpoint(tr("Arrivée"), finish, .red) }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
            }
        }
        .frame(height: Self.mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        .allowsHitTesting(false)
        .overlay {
            Color.clear.contentShape(Rectangle()).onTapGesture { showFullMap = true }
        }
        .overlay(alignment: .topTrailing) {
            if let windFromDegrees, windFromDegrees.isFinite {
                MapWindIndicator(fromDegrees: windFromDegrees)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: $showFullMap) {
            FullscreenRouteMap(geometry: geometry, splits: splits, colorMode: $colorMode, windFromDegrees: windFromDegrees)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("route-mini")
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(tr("Parcours : ouvrir la carte en plein écran"))
        .accessibilityAction { showFullMap = true }
    }

    private func endpoint(_ title: String, _ position: TrackCoordinate, _ color: Color) -> some MapContent {
        Annotation(title, coordinate: position.location, anchor: .center) {
            Circle().fill(color).frame(width: 11, height: 11)
                .overlay(Circle().stroke(.white, lineWidth: 2))
        }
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

/// Images de parcours déjà composées (fond, tracé, coloration), partagées par la liste
/// et le détail : revenir sur une carte ne redessine rien.
@MainActor
enum RouteImageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        return cache
    }()

    static func image(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    static func set(_ image: UIImage, _ key: String) { cache.setObject(image, forKey: key as NSString) }
}

/// Parcours en image statique : le tracé apparaît aussitôt, puis son fond de carte.
/// Une image évite de maintenir une carte interactive par ligne pendant le défilement.
struct RouteImage: View {
    let geometry: RouteGeometry
    var splits: [SessionSplit] = []
    var mode: TrackColorMode = .none
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let key = "\(geometry.signature)|\(Int(size.width))x\(Int(size.height))|\(mode.rawValue)|\(mode == .none ? 0 : splits.count)|\(colorScheme == .dark)|\(AppLook.shared.palette.rawValue)"
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color(uiColor: .secondarySystemGroupedBackground)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .task(id: key) { await draw(size: size, key: key) }
        }
    }

    private func draw(size: CGSize, key: String) async {
        guard size.width > 0, size.height > 0 else { return }
        if let cached = RouteImageCache.image(key) {
            image = cached
            return
        }
        let lines = geometry.lines.map(\.coordinates)
        let base = RouteTrackStyle.base_color(mode: mode).resolvedColor(with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light))
        let scale = displayScale
        // Le tracé s'affiche immédiatement, sans attendre le fond de carte.
        let flat = await Task.detached(priority: .userInitiated) {
            RouteComposite.render(background: nil, backgroundColor: .secondarySystemGroupedBackground,
                                  tracks: RouteComposite.project(lines, into: size), segments: [], baseColor: base, size: size, scale: scale)
        }.value
        guard !Task.isCancelled else { return }
        if image == nil { image = flat }
        guard let snapshot = await RouteSnapshot.shared.capture(region: geometry.region, pixelSize: size, scale: scale, dark: colorScheme == .dark),
              !Task.isCancelled else { return }
        let background = snapshot.image
        let tracks = lines.map { $0.map { snapshot.point(for: $0.location) } }
        let segments = RouteTrackStyle.colored_segments(geometry, splits: splits, mode: mode).map { segment in
            RouteComposite.RouteCompositeSegment(points: segment.coordinates.map { snapshot.point(for: $0) }, color: segment.color)
        }
        let complete = await Task.detached(priority: .userInitiated) {
            RouteComposite.render(background: background, backgroundColor: .secondarySystemGroupedBackground,
                                  tracks: tracks, segments: segments, baseColor: base, size: size, scale: scale)
        }.value
        guard let complete, !Task.isCancelled else { return }
        RouteImageCache.set(complete, key)
        image = complete
    }
}

// MARK: - Carte interactive plein écran

/// Carte interactive plein écran (fullScreenCover) : la carte occupe tout
/// l'écran ; sélecteur Parcours/Allure/FC en barre flottante bas d'écran
/// (mode conservé depuis la miniature), boutons ronds de recentrage et de
/// fermeture en haut à droite. Aucun panneau opaque ne masque le tracé.
struct FullscreenRouteMap: View {
    let geometry: RouteGeometry
    let splits: [SessionSplit]
    @Binding var colorMode: TrackColorMode
    var windFromDegrees: Double? = nil

    @Environment(\.dismiss) private var dismiss
    @Namespace private var mode_namespace
    // Cadrage initial explicite (région englobante) : jamais .automatic, qui
    // ré-adapterait la caméra quand les polylignes changent avec le mode.
    @State private var position: MapCameraPosition
    @State private var heading = MapHeading()

    init(geometry: RouteGeometry, splits: [SessionSplit], colorMode: Binding<TrackColorMode>, windFromDegrees: Double? = nil) {
        self.geometry = geometry
        self.splits = splits
        self._colorMode = colorMode
        self.windFromDegrees = windFromDegrees
        _position = State(initialValue: .region(geometry.region))
    }

    var body: some View {
        Map(position: $position) {
            ForEach(Array(geometry.lines.enumerated()), id: \.offset) { _, line in
                MapPolyline(coordinates: line.coordinates.map(\.location))
                    .stroke(Color(uiColor: RouteTrackStyle.base_color(mode: colorMode)), lineWidth: 3)
            }
            ForEach(RouteTrackStyle.colored_segments(geometry, splits: splits, mode: colorMode)) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(Color(uiColor: segment.color), lineWidth: 4)
            }
            if let start = geometry.start {
                Marker(tr("Départ"), systemImage: "circle.fill", coordinate: start.location)
                    .tint(.green)
            }
            if let finish = geometry.finish {
                Marker(tr("Arrivée"), systemImage: "flag.checkered", coordinate: finish.location)
                    .tint(.red)
            }
        }
        // Identifiant posé sur la carte AVANT les safeAreaInset : posé après,
        // il se propagerait au contenu des bandeaux et masquerait les
        // identifiants des boutons (comportement SwiftUI vérifié en test UI).
        .accessibilityIdentifier("route-fullscreen")
        .onMapCameraChange(frequency: .continuous) { heading.degrees = $0.camera.heading }
        .safeAreaInset(edge: .top, alignment: .trailing) {
            HStack(spacing: 10) {
                if let windFromDegrees, windFromDegrees.isFinite {
                    MapWindIndicator(fromDegrees: windFromDegrees, heading: heading, prominent: true)
                }
                Spacer(minLength: 0)
                Button {
                    recenter()
                } label: {
                    floating_icon(systemName: "location.fill")
                }
                .accessibilityIdentifier("route-recenter")
                .accessibilityLabel(tr("Recentrer sur le parcours"))
                Button {
                    dismiss()
                } label: {
                    floating_icon(systemName: "xmark")
                }
                .accessibilityIdentifier("route-close")
                .accessibilityLabel(tr("Fermer la carte"))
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

    private func recenter() {
        position = .region(geometry.region)
    }
}
