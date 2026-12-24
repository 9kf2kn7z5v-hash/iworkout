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

    private final class SnapshotValue: @unchecked Sendable {
        let snapshot: MKMapSnapshotter.Snapshot
        init(_ snapshot: MKMapSnapshotter.Snapshot) { self.snapshot = snapshot }
    }

    private let cache = NSCache<NSString, MKMapSnapshotter.Snapshot>()
    private var inFlight: [String: Task<SnapshotValue?, Never>] = [:]

    private init() { cache.countLimit = 100 }

    /// Fond cartographique pour la région (nil si indisponible, ex. hors connexion).
    func capture(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat) async -> MKMapSnapshotter.Snapshot? {
        let key = cache_key(region: region, pixelSize: pixelSize, scale: scale)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let identifier = key as String
        if let task = inFlight[identifier] { return await task.value?.snapshot }
        let task = Task { @MainActor in
            await self.snapshot(region: region, pixelSize: pixelSize, scale: scale).map(SnapshotValue.init)
        }
        inFlight[identifier] = task
        let result = await task.value
        inFlight[identifier] = nil
        if let result { cache.setObject(result.snapshot, forKey: key) }
        return result?.snapshot
    }

    private func snapshot(region: MKCoordinateRegion, pixelSize: CGSize, scale: CGFloat) async -> MKMapSnapshotter.Snapshot? {
        let value: SnapshotValue? = await withCheckedContinuation { continuation in
            let options = MKMapSnapshotter.Options()
            options.region = region
            options.size = pixelSize
            options.scale = scale
            options.pointOfInterestFilter = .excludingAll
            let snapshotter = MKMapSnapshotter(options: options)
            snapshotter.start { response, error in
                continuation.resume(returning: error == nil ? response.map(SnapshotValue.init) : nil)
            }
        }
        return value?.snapshot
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
    struct RouteCompositeSegment: Identifiable {
        let id: Int
        let points: [CGPoint]
        let color: UIColor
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
/// La pointe indique d'où vient le vent, dans le repère de la carte.
private struct MapWindIndicator: View {
    let fromDegrees: Double
    var cameraHeading: Double = 0

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .rotationEffect(.degrees(WindMath.normalized_degrees(WindMath.travel_direction(from_degrees: fromDegrees) - cameraHeading)))
            Text("Vent de \(WindMath.cardinal_name(fromDegrees))")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .accessibilityLabel("Vent venant de \(WindMath.cardinal_name(fromDegrees)), soufflant vers \(WindMath.cardinal_name(WindMath.travel_direction(from_degrees: fromDegrees)))")
    }
}

struct RoutePreview: View {
    let points: [GPSSample]
    let splits: [SessionSplit]
    @Binding var colorMode: TrackColorMode
    var activityTypeName = ""
    var windFromDegrees: Double? = nil
    var compact = false

    @State private var showFullMap = false

    /// Hauteur imposée par le mandat (200–220 pt) et la charte (210 pt).
    private let mapHeight: CGFloat = 247

    private let routeSegments: [[GPSSample]]

    init(points: [GPSSample], splits: [SessionSplit], colorMode: Binding<TrackColorMode>,
         activityTypeName: String = "", windFromDegrees: Double? = nil, compact: Bool = false) {
        self.points = points
        self.splits = splits
        self._colorMode = colorMode
        self.activityTypeName = activityTypeName
        self.windFromDegrees = windFromDegrees
        self.compact = compact
        self.routeSegments = GPSMath.display_segments(points, maxSpeed: GPSMath.display_speed_limit(activityTypeName: activityTypeName))
    }

    private var coloredRouteSegments: [RouteTrackStyle.ColoredSegment] {
        routeSegments.flatMap { RouteTrackStyle.colored_segments(points: $0, splits: splits, mode: colorMode) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            track_area
            if !compact {
                Picker("Coloration du parcours", selection: $colorMode) {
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
                CompactRouteImage(points: points, splits: splits, mode: colorMode, activityTypeName: activityTypeName)
            } else if let region = GPSMath.bounding_region(points: routeSegments.flatMap { $0 }) {
                Map(initialPosition: .region(region), interactionModes: []) {
                    ForEach(Array(routeSegments.enumerated()), id: \.offset) { _, track in
                        MapPolyline(coordinates: track.map(\.coordinate)).stroke(.white, lineWidth: 6)
                        MapPolyline(coordinates: track.map(\.coordinate))
                            .stroke(Color(uiColor: RouteTrackStyle.base_color(mode: colorMode)), lineWidth: 4)
                    }
                    ForEach(Array(coloredRouteSegments.enumerated()), id: \.offset) { _, segment in
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(Color(uiColor: segment.color), lineWidth: 4)
                    }
                    if let first = routeSegments.first?.first {
                        Annotation("Départ", coordinate: first.coordinate, anchor: .center) {
                            Circle().fill(.green).frame(width: 11, height: 11)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                    if let last = routeSegments.last?.last {
                        Annotation("Arrivée", coordinate: last.coordinate, anchor: .center) {
                            Circle().fill(.red).frame(width: 11, height: 11)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
            } else {
                UnavailableNote(message: "Tracé GPS indisponible.", systemImage: "map")
            }
        }
        .frame(height: mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
        .allowsHitTesting(false)
        .overlay {
            Color.clear.contentShape(Rectangle()).onTapGesture { showFullMap = true }
        }
        .overlay(alignment: .topTrailing) {
            if let windFromDegrees, windFromDegrees.isFinite, GPSMath.bounding_region(points: points) != nil {
                MapWindIndicator(fromDegrees: windFromDegrees)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: $showFullMap) {
            FullscreenRouteMap(points: points, splits: splits, colorMode: $colorMode,
                               activityTypeName: activityTypeName, windFromDegrees: windFromDegrees)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("route-mini")
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Parcours : ouvrir la carte en plein écran")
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

/// Une image en cache évite de maintenir une carte interactive dans la liste
/// pendant le défilement. La carte complète reste accessible au toucher.
struct CompactRouteImage: View {
    let points: [GPSSample]
    let splits: [SessionSplit]
    let mode: TrackColorMode
    var activityTypeName = ""
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color(uiColor: .secondarySystemGroupedBackground)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .task(id: "\(Int(size.width))-\(Int(size.height))-\(points.count)-\(points.first?.timestamp.timeIntervalSince1970 ?? 0)-\(points.last?.timestamp.timeIntervalSince1970 ?? 0)-\(activityTypeName)-\(mode.rawValue)") {
                guard size.width > 0, size.height > 0 else { return }
                let tracks = GPSMath.display_segments(points, maxSpeed: GPSMath.display_speed_limit(activityTypeName: activityTypeName))
                let validPoints = tracks.flatMap { $0 }
                guard let region = GPSMath.bounding_region(points: validPoints) else {
                    image = nil
                    return
                }
                let scale = UIScreen.main.scale
                let base = mode == .none ? UIColor(red: 0.94, green: 0.35, blue: 0.22, alpha: 1) : RouteTrackStyle.base_color(mode: mode)
                let colored = tracks.flatMap { RouteTrackStyle.colored_segments(points: $0, splits: splits, mode: mode) }
                // Afficher immédiatement le tracé pendant le chargement du fond de carte.
                let flat = RouteComposite.project_offline(points: validPoints, into: size)
                var offset = 0
                let offlineTracks = tracks.map { track in
                    defer { offset += track.count }
                    return Array(flat[offset..<(offset + track.count)])
                }
                image = RouteComposite.render(background: nil, backgroundColor: .secondarySystemGroupedBackground,
                    tracks: offlineTracks, segments: [], baseColor: base, size: size, scale: scale)
                let snapshot = await RouteSnapshot.shared.capture(region: region, pixelSize: size, scale: scale)
                guard !Task.isCancelled else { return }
                let projected: [[CGPoint]]
                let segments: [RouteComposite.RouteCompositeSegment]
                if let snapshot {
                    projected = tracks.map { $0.map { snapshot.point(for: $0.coordinate) } }
                    segments = colored.enumerated().map { index, segment in
                        RouteComposite.RouteCompositeSegment(id: index, points: segment.coordinates.map { snapshot.point(for: $0) }, color: segment.color)
                    }
                } else {
                    let flat = RouteComposite.project_offline(points: validPoints, into: size)
                    var offset = 0
                    projected = tracks.map { track in
                        defer { offset += track.count }
                        return Array(flat[offset..<(offset + track.count)])
                    }
                    // Les miniatures de liste n'ont pas de coloration par métrique hors ligne.
                    segments = []
                }
                image = RouteComposite.render(background: snapshot?.image, backgroundColor: .secondarySystemGroupedBackground,
                    tracks: projected, segments: segments, baseColor: base, size: size, scale: scale)
            }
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
    private let routeSegments: [[GPSSample]]

    @Environment(\.dismiss) private var dismiss
    @Namespace private var mode_namespace
    // Cadrage initial explicite (région englobante) : jamais .automatic, qui
    // ré-adapterait la caméra quand les polylignes changent avec le mode.
    @State private var position: MapCameraPosition
    @State private var cameraHeading = 0.0
    var windFromDegrees: Double? = nil

    init(points: [GPSSample], splits: [SessionSplit], colorMode: Binding<TrackColorMode>, activityTypeName: String = "", windFromDegrees: Double? = nil) {
        let tracks = GPSMath.display_segments(points, maxSpeed: GPSMath.display_speed_limit(activityTypeName: activityTypeName))
        self.routeSegments = tracks
        self.windFromDegrees = windFromDegrees
        self.points = points
        self.splits = splits
        self._colorMode = colorMode
        var initial: MapCameraPosition = .automatic
        if let region = GPSMath.bounding_region(points: tracks.flatMap { $0 }) {
            initial = .region(region)
        }
        _position = State(initialValue: initial)
    }

    var body: some View {
        Map(position: $position) {
            ForEach(Array(routeSegments.enumerated()), id: \.offset) { _, track in
                MapPolyline(coordinates: track.map(\.coordinate))
                    .stroke(Color(uiColor: RouteTrackStyle.base_color(mode: colorMode)), lineWidth: 3)
            }
            ForEach(Array(colored_segments.enumerated()), id: \.offset) { _, segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(Color(uiColor: segment.color), lineWidth: 4)
            }
            if let first = routeSegments.first?.first {
                Marker("Départ", systemImage: "circle.fill", coordinate: first.coordinate)
                    .tint(.green)
            }
            if let last = routeSegments.last?.last {
                Marker("Arrivée", systemImage: "flag.checkered", coordinate: last.coordinate)
                    .tint(.red)
            }
        }
        // Identifiant posé sur la carte AVANT les safeAreaInset : posé après,
        // il se propagerait au contenu des bandeaux et masquerait les
        // identifiants des boutons (comportement SwiftUI vérifié en test UI).
        .accessibilityIdentifier("route-fullscreen")
        .onMapCameraChange(frequency: .continuous) { cameraHeading = $0.camera.heading }
        .safeAreaInset(edge: .top, alignment: .trailing) {
            HStack(spacing: 10) {
                if let windFromDegrees, windFromDegrees.isFinite {
                    MapWindIndicator(fromDegrees: windFromDegrees, cameraHeading: cameraHeading)
                }
                Spacer(minLength: 0)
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

    private var colored_segments: [RouteTrackStyle.ColoredSegment] {
        routeSegments.flatMap { RouteTrackStyle.colored_segments(points: $0, splits: splits, mode: colorMode) }
    }

    private func recenter() {
        if let region = GPSMath.bounding_region(points: routeSegments.flatMap { $0 }) {
            position = .region(region)
        }
    }
}
