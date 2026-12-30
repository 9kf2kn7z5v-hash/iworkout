import AVFoundation
import AVKit
import MapKit
import SwiftUI
import iWorkoutShared

/// Style de la vidéo : trois décors en 3D, ou un fond Apple Plans.
enum VideoStyle: String, CaseIterable, Identifiable {
    case city = "Ville pop-up", planet = "Mini-planète", night = "Lumières de nuit", plans = "Plans", satellite = "Satellite"
    var id: String { rawValue }

    /// Nil pour un fond Apple Plans.
    var replay: ReplayStyle? {
        switch self {
        case .city: .city
        case .planet: .planet
        case .night: .night
        case .plans, .satellite: nil
        }
    }

    var symbol: String { self == .satellite ? "globe.europe.africa.fill" : "map.fill" }

    /// Nom court et sans accent, pour le fichier et l'image du choix.
    var slug: String {
        switch self {
        case .city: "ville"
        case .planet: "planete"
        case .night: "nuit"
        case .plans: "plans"
        case .satellite: "satellite"
        }
    }

    @MainActor var configuration: MKMapConfiguration {
        if self == .satellite { return MKHybridMapConfiguration(elevationStyle: .flat) }
        let value = MKStandardMapConfiguration(elevationStyle: .flat)
        value.pointOfInterestFilter = .excludingAll
        return value
    }
}

/// Fabrique la vidéo d'une séance : la caméra part du départ, suit la trace, puis découvre tout
/// le parcours. Tout est calculé sur l'iPhone ; seule la carte vient d'Apple Plans ou, pour les styles
/// en 3D, d'OpenFreeMap.
enum SessionVideoRenderer {
    static let size = CGSize(width: 1080, height: 1920)
    static let fps = 30
    /// Rapprochement maximal de la caméra. Le fond est capturé en 1620 × 2880, il reste net.
    private static let zoom: CGFloat = 1.7
    /// Marges occupées par le titre et les mesures, en proportion de la hauteur.
    private static let top = 0.15, bottom = 0.23

    enum Failure: LocalizedError {
        case noTrack, noMap, drawing, writing
        var errorDescription: String? {
            switch self {
            case .noTrack: tr("Cette séance n’a pas de tracé GPS horodaté.")
            case .noMap: tr("Le fond de carte n’a pas pu être chargé. Vérifie la connexion internet, puis réessaie.")
            case .drawing: tr("La vidéo n’a pas pu être dessinée. Garde iWorkout ouvert pendant la création, puis réessaie.")
            case .writing: tr("La vidéo n’a pas pu être enregistrée. Vérifie l’espace disponible.")
            }
        }
    }

    struct Labels: Sendable {
        let title: String
        let subtitle: String
        let units: UnitSystem
    }

    private struct Background: @unchecked Sendable {
        let image: CGImage
        /// Portions du tracé, en pixels de la vidéo à l'échelle 1.
        let lines: [[CGPoint]]
        let positions: [CGPoint]
    }

    /// Cadre qui place tout le tracé entre le titre et les mesures.
    private static func region(_ geometry: RouteGeometry) -> MKMapRect {
        var rect = MKMapRect.null
        for point in geometry.lines.flatMap(\.coordinates) {
            rect = rect.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)), size: MKMapSize(width: 0, height: 0)))
        }
        // Une boucle minuscule garde un cadre d'environ 300 m.
        let minimum = 300 * MKMapPointsPerMeterAtLatitude(geometry.region.center.latitude)
        let usable = 1 - top - bottom, aspect = Double(size.width / size.height)
        let height = max(max(rect.height, minimum) * 1.12 / usable, max(rect.width, minimum) * 1.2 / aspect), width = height * aspect
        return MKMapRect(x: rect.midX - width / 2, y: rect.midY - height * (top + usable / 2), width: width, height: height)
    }

    @MainActor private static func background(_ replay: RouteReplay, style: VideoStyle) async throws -> Background {
        let options = MKMapSnapshotter.Options()
        let base: CGFloat = 2
        options.mapRect = region(replay.geometry)
        options.size = CGSize(width: size.width / base, height: size.height / base)
        options.preferredConfiguration = style.configuration
        options.traitCollection = UITraitCollection { traits in
            traits.displayScale = 3
            traits.userInterfaceStyle = .light
        }
        let snapshotter = MKMapSnapshotter(options: options)
        let snapshot: MKMapSnapshotter.Snapshot
        do { snapshot = try await snapshotter.start() } catch {
            #if DEBUG
            print("Fond de carte refusé : \(error)")
            #endif
            throw Failure.noMap
        }
        guard let image = snapshot.image.cgImage else { throw Failure.noMap }
        func place(_ point: TrackCoordinate) -> CGPoint {
            let value = snapshot.point(for: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
            return CGPoint(x: value.x * base, y: value.y * base)
        }
        return Background(image: image, lines: replay.geometry.lines.map { $0.coordinates.map(place) }, positions: replay.frames.map { place($0.position) })
    }

    @concurrent static func render(_ session: RunningSession, style: VideoStyle, seconds: Int, labels: Labels,
                                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let replay = RouteReplay(session, frames: seconds * fps) else { throw Failure.noTrack }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iworkout-\(session.id.uuidString.prefix(8))-\(style.slug)-\(seconds)s.mp4")
        guard let scene = style.replay else {
            let background = try await background(replay, style: style)
            // Deux secondes et demie d'arrêt sur l'arrivée : le parcours entier et le bilan.
            try await write(replay.frames.count + fps * 5 / 2, to: url, bitRate: 10_000_000, progress: progress) { index, _, buffer in
                try canvas(buffer) { draw(index, replay: replay, background: background, labels: labels, into: $0) }
            }
            return url
        }
        let track = ReplayTrack(replay), scenery: ReplayScenery
        do { scenery = try await ReplayScenery.load(track) { progress($0 * 0.3) } } catch {
            try Task.checkCancellation()
            throw Failure.noMap
        }
        guard let renderer = try? ReplayRenderer(track: track, scenery: scenery, style: scene) else { throw Failure.drawing }
        let overlay = ReplayOverlay(style: scene, title: labels.title, subtitle: labels.subtitle, units: labels.units, session: session, replay: replay, track: track)
        // Trois secondes et demie de plus : la caméra finit de reculer, puis le bilan s'affiche.
        try await write(replay.frames.count + fps * 7 / 2, to: url, bitRate: 18_000_000, progress: { progress(0.3 + 0.7 * $0) }) { index, total, buffer in
            try canvas(buffer) { context in
                guard let pixels = context.data, let shot = try? renderer.draw(index, total: total, into: pixels, bytesPerRow: context.bytesPerRow) else { throw Failure.drawing }
                overlay.draw(index, shot: shot, into: context)
            }
        }
        return url
    }

    /// Ouvre l'image en écriture, le temps d'y dessiner.
    private static func canvas(_ buffer: CVPixelBuffer, _ draw: (CGContext) throws -> Void) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { throw Failure.writing }
        try draw(context)
    }

    /// Enregistre `total` images, dessinées une à une par `draw`.
    private static func write(_ total: Int, to url: URL, bitRate: Int, progress: @Sendable (Double) -> Void,
                              draw: (Int, Int, CVPixelBuffer) throws -> Void) async throws {
        try Task.checkCancellation()
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { throw Failure.writing }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitRate]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: String]()
        ])
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writing }
        writer.startSession(atSourceTime: .zero)
        var completed = false
        defer {
            if !completed {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: url)
            }
        }
        for index in 0..<total {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw Failure.writing }
                try await Task.sleep(for: .milliseconds(4))
            }
            guard let pool = adaptor.pixelBufferPool else { throw Failure.writing }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw Failure.writing }
            try autoreleasepool { try draw(index, total, buffer) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: Int32(fps))) else { throw Failure.writing }
            if index % 6 == 0 { progress(Double(index) / Double(total)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure.writing }
        completed = true
    }

    private static func ease(_ value: Double) -> CGFloat {
        let x = min(1, max(0, value))
        return CGFloat(x * x * (3 - 2 * x))
    }

    private static func draw(_ index: Int, replay: RouteReplay, background: Background, labels: Labels, into context: CGContext) {
        // Repère d'UIKit : origine en haut à gauche.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .medium
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        let count = replay.frames.count, step = min(index, count - 1), frame = replay.frames[step]
        let share = Double(step) / Double(count - 1)
        // La caméra s'éloigne dans le dernier quart et montre tout avant l'arrivée.
        let scale = 1 + (zoom - 1) * (1 - ease((share - 0.72) / 0.28))
        let target = smoothed(background.positions, at: step), focus = CGPoint(x: size.width / 2, y: size.height * (top + (1 - top - bottom) / 2))
        func camera(_ center: CGFloat, _ anchor: CGFloat, _ length: CGFloat) -> CGFloat { min(0, max(length - length * scale, anchor - center * scale)) }
        let shift = CGPoint(x: camera(target.x, focus.x, size.width), y: camera(target.y, focus.y, size.height))
        func project(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale + shift.x, y: point.y * scale + shift.y) }

        UIImage(cgImage: background.image).draw(in: CGRect(origin: shift, size: CGSize(width: size.width * scale, height: size.height * scale)))

        func stroke(_ lines: [[CGPoint]], _ color: UIColor, _ width: CGFloat) {
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            for line in lines where line.count >= 2 {
                context.addLines(between: line.map(project))
                context.strokePath()
            }
        }
        let head = background.positions[step]
        let done = Array(background.lines.prefix(frame.line)) + [Array(background.lines[frame.line].prefix(frame.count)) + [head]]
        stroke(background.lines, UIColor.white.withAlphaComponent(0.55), 9)
        stroke(done, .white, 21)
        stroke(done, UIColor(red: 1, green: 0.32, blue: 0.13, alpha: 1), 13)

        func dot(_ point: CGPoint, _ radius: CGFloat, _ color: UIColor) {
            let center = project(point)
            for (size, tint) in [(radius + 6, UIColor.white), (radius, color)] {
                context.setFillColor(tint.cgColor)
                context.fillEllipse(in: CGRect(x: center.x - size, y: center.y - size, width: 2 * size, height: 2 * size))
            }
        }
        if let start = background.lines.first?.first { dot(start, 13, UIColor(red: 0.12, green: 0.65, blue: 0.33, alpha: 1)) }
        dot(head, 19, UIColor(red: 1, green: 0.32, blue: 0.13, alpha: 1))
        overlay(context, frame: frame, share: share, labels: labels)
    }

    /// Position lissée sur une seconde : la caméra ne tremble pas avec le GPS.
    private static func smoothed(_ points: [CGPoint], at index: Int) -> CGPoint {
        let range = max(0, index - 15)...min(points.count - 1, index + 15), count = CGFloat(range.count)
        return CGPoint(x: points[range].reduce(0) { $0 + $1.x } / count, y: points[range].reduce(0) { $0 + $1.y } / count)
    }

    private static func overlay(_ context: CGContext, frame: RouteReplay.Frame, share: Double, labels: Labels) {
        // Panneaux presque opaques : les noms de rues ne traversent pas les chiffres.
        func panel(_ rect: CGRect) {
            context.setFillColor(UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 0.86).cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 36, cornerHeight: 36, transform: nil))
            context.fillPath()
        }
        panel(CGRect(x: 36, y: 80, width: size.width - 72, height: 170))
        panel(CGRect(x: 36, y: size.height - 330, width: size.width - 72, height: 252))
        func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
        }
        func text(_ value: String, _ font: UIFont, _ rect: CGRect, alpha: CGFloat = 1) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            (value as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                     attributes: [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(alpha), .paragraphStyle: style], context: nil)
        }
        let margin: CGFloat = 72, width = size.width - 2 * margin
        text(labels.title, font(58, .bold), CGRect(x: margin, y: 104, width: width, height: 74))
        text(labels.subtitle, font(34, .medium), CGRect(x: margin, y: 182, width: width, height: 46), alpha: 0.85)

        var cells: [(String, String)] = []
        if let meters = frame.meters { cells.append((tr("Distance"), Formatters.distance_string(meters: meters, unitSystem: labels.units))) }
        cells.append((tr("Temps"), Formatters.duration_string(seconds: frame.activeSeconds)))
        // Avant 200 m l'allure n'a pas de sens : la case reste vide plutôt que fausse.
        if let meters = frame.meters {
            cells.append((tr("Allure moyenne"), meters >= 200 ? Formatters.pace_string(sec_per_km: frame.activeSeconds / meters * 1000, unitSystem: labels.units) : "—"))
        } else if let heart = frame.heart { cells.append((tr("FC"), "\(Int(heart.rounded())) bpm")) }
        let column = width / CGFloat(cells.count), y = size.height - 300
        for (index, cell) in cells.enumerated() {
            let rect = CGRect(x: margin + CGFloat(index) * column, y: y, width: column - 16, height: 40)
            text(cell.0, font(30, .medium), rect, alpha: 0.8)
            var points: CGFloat = 54
            while points > 30, (cell.1 as NSString).size(withAttributes: [.font: font(points, .bold)]).width > rect.width { points -= 2 }
            text(cell.1, font(points, .bold), CGRect(x: rect.minX, y: y + 42, width: rect.width, height: 72))
        }
        let track = CGRect(x: margin, y: size.height - 158, width: width, height: 10)
        context.setFillColor(UIColor.white.withAlphaComponent(0.3).cgColor)
        context.addPath(CGPath(roundedRect: track, cornerWidth: 5, cornerHeight: 5, transform: nil))
        context.fillPath()
        context.setFillColor(UIColor.white.cgColor)
        context.addPath(CGPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: max(10, track.width * share), height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil))
        context.fillPath()
        text(tr("iWorkout · Fond Apple Plans"), font(26, .regular), CGRect(x: margin, y: size.height - 124, width: width, height: 36), alpha: 0.7)
    }
}

/// Aperçu et partage de la vidéo. Elle se prépare dès l'ouverture, dans le dernier style choisi.
struct SessionVideoView: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let session: RunningSession
    let place: String?
    @AppStorage("video-style") private var style = VideoStyle.plans
    @State private var seconds = 15
    @State private var progress = 0.0
    @State private var url: URL?
    @State private var player: AVPlayer?
    @State private var problem: String?
    @State private var attempt = 0
    @State private var shares = false

    private struct Request: Hashable { let style: VideoStyle, seconds: Int, attempt: Int }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(alignment: .top, spacing: 8) { ForEach(VideoStyle.allCases, content: choice) }
                // La place reste réservée : l'aperçu ne change pas de taille d'un style à l'autre.
                Text(tr("La zone du parcours est demandée à OpenFreeMap pour dessiner les rues et les bâtiments.")).font(.caption)
                    .foregroundStyle(IWTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(style.replay == nil ? 0 : 1).accessibilityHidden(style.replay == nil)
                Picker(tr("Durée"), selection: $seconds) {
                    ForEach([10, 15, 30], id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.segmented).accessibilityIdentifier("video-duration")
                Button { shares = true } label: {
                    Label(tr("Partager ou enregistrer"), systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }
                .iw_prominent().disabled(url == nil).accessibilityIdentifier("video-share")
            }
            .padding(16)
            .screen_background()
            .navigationTitle(tr("Vidéo du parcours")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { dismiss() } } }
            .sheet(isPresented: $shares) { if let url { ShareSheet(url: url) } }
        }
        .task(id: Request(style: style, seconds: seconds, attempt: attempt)) { await prepare() }
        .onDisappear { player?.pause() }
    }

    private func choice(_ value: VideoStyle) -> some View {
        Button { style = value } label: {
            VStack(spacing: 5) {
                Group {
                    if value.replay != nil { Image("video-" + value.slug).resizable().scaledToFill() }
                    else { Image(systemName: value.symbol).font(.title2).foregroundStyle(IWTheme.textPrimary).frame(maxWidth: .infinity, maxHeight: .infinity).background(IWTheme.surface) }
                }
                .frame(minWidth: 0, maxWidth: .infinity).frame(height: 84).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(style == value ? IWTheme.accent : .clear, lineWidth: 3) }
                Text(tr(stored: value.rawValue)).font(.caption2.weight(style == value ? .bold : .medium)).foregroundStyle(IWTheme.textPrimary)
                    .multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(style == value ? .isSelected : []).accessibilityIdentifier("video-style-" + value.slug)
    }

    @ViewBuilder private var preview: some View {
        if let player {
            VideoPlayer(player: player).aspectRatio(9 / 16, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel(tr("Aperçu de la vidéo")).accessibilityIdentifier("video-preview")
        } else {
            RoundedRectangle(cornerRadius: 18).fill(IWTheme.surface).aspectRatio(9 / 16, contentMode: .fit).overlay {
                VStack(spacing: 14) {
                    if let problem {
                        Image(systemName: "exclamationmark.triangle").font(.title2).foregroundStyle(IWTheme.textSecondary)
                        Text(problem).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(IWTheme.textPrimary)
                        Button(tr("Réessayer")) { attempt += 1 }.buttonStyle(.bordered)
                    } else {
                        ProgressView(value: progress).frame(width: 150)
                        Text(progress > 0 ? tr("Création de la vidéo · \(Int(progress * 100)) %") : tr("Chargement de la carte…"))
                            .font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                    }
                }
                .padding(20)
            }
        }
    }

    private func prepare() async {
        player?.pause()
        (player, url, problem, progress) = (nil, nil, nil, 0)
        let title = session.name.flatMap { $0.isEmpty || $0.hasPrefix("Importée depuis") ? nil : $0 } ?? place ?? tr(stored: session.activityTypeName)
        let labels = SessionVideoRenderer.Labels(title: title, subtitle: session.startDate.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide).year()),
                                                 units: model.settings.unitSystem)
        do {
            let result = try await SessionVideoRenderer.render(session, style: style, seconds: seconds, labels: labels) { value in
                Task { @MainActor in if url == nil { progress = max(progress, value) } }
            }
            guard !Task.isCancelled else { return }
            url = result
            let player = AVPlayer(url: result)
            self.player = player
            player.play()
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}
