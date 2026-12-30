import SwiftUI
import MapKit
import Charts
import iWorkoutShared

/// Forme d'un parcours, sans fond de carte : légère, utilisable dans une liste.
struct ShapeSketch: View {
    let shape: RouteShape
    var tint: Color = IWTheme.accent

    var body: some View {
        Canvas { context, size in
            let lines = shape.segments
            let all = lines.flatMap { $0 }
            guard let first = all.first else { return }
            let scale = cos(first.latitude * .pi / 180)
            let xs = all.map { $0.longitude * scale }, ys = all.map(\.latitude)
            guard let left = xs.min(), let right = xs.max(), let bottom = ys.min(), let top = ys.max() else { return }
            let factor = min((size.width - 8) / max(right - left, 1e-6), (size.height - 8) / max(top - bottom, 1e-6))
            let dx = (size.width - (right - left) * factor) / 2, dy = (size.height - (top - bottom) * factor) / 2
            for line in lines {
                var path = Path()
                path.addLines(line.map { CGPoint(x: dx + ($0.longitude * scale - left) * factor, y: size.height - dy - ($0.latitude - bottom) * factor) })
                context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Parcours reconnus automatiquement dans l'historique.
struct UsualRoutesPage: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        AthletePage(title: tr("Parcours habituels")) { athlete in
            if athlete.routes.isEmpty {
                if model.digests.isPreparing { IndexingNote(done: model.digests.done, total: model.digests.total) }
                else {
                    UnavailableNote(message: tr("Aucun parcours couru au moins deux fois dans le même sens."), systemImage: "map", unlock: tr("refaire une boucle connue."))
                }
            }
            ForEach(athlete.routes) { route in
                NavigationLink { UsualRoutePage(route: route) } label: {
                    HStack(spacing: 12) {
                        ShapeSketch(shape: route.shape).frame(width: 64, height: 64)
                            .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.units.distance(route.meters)).font(.headline)
                            Text(tr(grouped: "\(route.passages.count) passages")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                            if let best = route.best {
                                Text(tr(grouped: "Meilleur : \(Formatters.duration_string(seconds: best.seconds)) · \(model.units.paceText(model.units.pace(best.pace)))"))
                                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                        DisclosureChevron()
                    }
                    .foregroundStyle(IWTheme.textPrimary)
                    .padding(IWTheme.cardPadding)
                    .iw_card()
                }
                .buttonStyle(IWCardPressStyle())
                .accessibilityIdentifier("usual-route")
            }
            Text(tr("Deux sorties sont rapprochées si leur longueur diffère de moins de 10 %, et si départ, arrivée et tracé se superposent. Le sens compte."))
                .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

struct UsualRoutePage: View {
    @Environment(PhoneAppModel.self) private var model
    let route: UsualRoute

    var body: some View {
        let units = model.units
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                Map(interactionModes: []) {
                    ForEach(route.shape.segments.indices, id: \.self) { index in
                        MapPolyline(coordinates: route.shape.segments[index].map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                            .stroke(IWTheme.accent, lineWidth: 4)
                    }
                }
                .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
                .accessibilityLabel(tr(grouped: "Carte du parcours, \(units.distance(route.meters))"))
                if let best = route.best, let origin = session(best.id) {
                    NavigationLink { RouteWorkshop(session: origin) } label: {
                        Label(tr("Courir contre mon meilleur passage"), systemImage: "figure.run.circle").frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                    }
                    .iw_prominent()
                }
                SectionCard(title: tr("Évolution"), systemImage: "chart.xyaxis.line", tint: IWTheme.metricPace) {
                    let values = route.passages.reversed().map { DatedValue(id: $0.id, date: $0.date, value: units.pace($0.pace)) }
                    TrendPlot(values: values, average: [], tint: IWTheme.metricPace, format: units.paceText, tick: units.paceText, reversed: true, identifier: "route-history")
                    comparison(units)
                }
                SectionCard(title: tr("Classement"), systemImage: "list.number", tint: IWTheme.accent) {
                    ForEach(Array(route.passages.sorted { $0.pace < $1.pace }.enumerated()), id: \.element.id) { index, item in
                        NavigationLink { DigestDestination(id: item.id) } label: {
                            RunningResultRow(title: "\(index + 1). \(item.date.formatted(.dateTime.locale(.app).day().month(.abbreviated).year()))",
                                             value: Formatters.duration_string(seconds: item.seconds), caption: conditions(item, units))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(tr("Classé par allure : la distance mesurée varie un peu d’un passage à l’autre.")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(units.distance(route.meters)).navigationBarTitleDisplayMode(.inline)
    }

    private func session(_ id: UUID) -> RunningSession? { model.statistics_sessions.first { $0.id == id } }

    private func conditions(_ item: UsualRoute.Passage, _ units: UnitText) -> String {
        var parts = [units.paceText(units.pace(item.pace))]
        if let heart = item.meanHeart { parts.append("\(units.number(heart)) bpm") }
        if let temperature = item.temperature { parts.append("\(units.number(temperature)) °C") }
        if let ascent = item.ascent { parts.append(tr("D+ \(units.height(ascent))")) }
        return parts.joined(separator: " · ")
    }

    /// Dernier passage face à l'habitude, avec ce qui a pu changer.
    @ViewBuilder private func comparison(_ units: UnitText) -> some View {
        if let last = route.passages.first, route.passages.count >= 3 {
            let before = Array(route.passages.dropFirst())
            let usual = RunningMath.median(before.map(\.pace)) ?? last.pace
            MetricRow(tr("Dernier passage"), value: "\(units.paceText(units.pace(last.pace)))").font(.subheadline)
            MetricRow(tr("Habitude"), value: "\(units.paceText(units.pace(usual)))").font(.subheadline)
            if let heart = last.meanHeart, let normal = RunningMath.median(before.compactMap(\.meanHeart)) {
                MetricRow(tr("Fréquence cardiaque"), value: tr("\(Int(heart.rounded())) bpm, habitude \(Int(normal.rounded()))")).font(.subheadline)
            }
            if let efficiency = last.efficiency, let normal = RunningMath.median(before.compactMap(\.efficiency)), normal > 0 {
                MetricRow(tr("Efficacité, relief retiré"), value: SignedPercentFormat.string(100 * (efficiency / normal - 1))).font(.subheadline)
            }
        }
    }
}

// MARK: - Carte personnelle

/// Tous les tracés de l'historique superposés. Rien ne quitte l'iPhone.
struct HeatmapPage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var yearOnly = false
    @State private var coverage: Coverage?

    struct Coverage: Sendable {
        let distinct: Double
        let month: Double
        let monthTotal: Double
        let discoveries: [Discovery]
        struct Discovery: Identifiable, Sendable { let id: UUID, date: Date, meters: Double }
    }

    var body: some View {
        let tracks = model.digests.digests.filter { !yearOnly || Date().timeIntervalSince($0.start) <= 365 * 86_400 }.compactMap(\.track)
        VStack(spacing: 0) {
            if tracks.isEmpty {
                if model.digests.isWorking || model.digests.phase.isLoading { ProgressView(tr("Lecture des tracés…")).frame(maxHeight: .infinity) }
                else { ContentUnavailableView(tr("Aucun tracé GPS"), systemImage: "map", description: Text(tr("Une sortie enregistrée dehors apparaîtra ici."))) }
            } else {
                TrackMap(tracks: tracks)
                    .accessibilityLabel(tr(grouped: "Carte de \(tracks.count) sorties"))
                VStack(alignment: .leading, spacing: 8) {
                    Picker(tr("Période"), selection: $yearOnly) {
                        Text(tr("Tout l’historique")).tag(false)
                        Text(tr("12 mois")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    if let coverage {
                        MetricRow(tr("Routes différentes parcourues"), value: model.units.distance(coverage.distinct))
                        MetricRow(tr("Nouvelles ces 30 jours"), value: tr("\(model.units.distance(coverage.month)) sur \(model.units.distance(coverage.monthTotal))"))
                        if let last = coverage.discoveries.first {
                            NavigationLink { DigestDestination(id: last.id) } label: {
                                Label(tr(grouped: "Dernière découverte : \(model.units.distance(last.meters)) le \(last.date.formatted(.dateTime.locale(.app).day().month(.wide)))"), systemImage: "sparkles")
                            }
                        }
                    } else { RowsSkeleton(rows: 2, label: tr("Calcul des routes parcourues")) }
                }
                .font(.subheadline).padding()
            }
        }
        .navigationTitle(tr("Ma carte")).navigationBarTitleDisplayMode(.inline)
        .screen_background()
        .task(id: model.digests.revision) {
            let source = model.digests.digests
            let result = await Task.detached(priority: .utility) { () -> Coverage in
                var known = RoadCoverage(), distinct = 0.0, month = 0.0, total = 0.0, found: [Coverage.Discovery] = []
                for item in source.sorted(by: { $0.start < $1.start }) {
                    guard let track = item.track else { continue }
                    let part = known.add(track)
                    distinct += part.new
                    if Date().timeIntervalSince(item.start) <= 30 * 86_400 { month += part.new; total += part.total }
                    if part.new >= 300 { found.append(.init(id: item.id, date: item.start, meters: part.new)) }
                }
                return Coverage(distinct: distinct, month: month, monthTotal: total, discoveries: found.reversed())
            }.value
            if !Task.isCancelled { coverage = result }
        }
    }
}

/// Une seule surcouche pour tous les tracés : fluide avec des centaines de sorties.
private struct TrackMap: UIViewRepresentable {
    let tracks: [RouteShape]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        guard context.coordinator.shown != tracks else { return }
        context.coordinator.shown = tracks
        map.removeOverlays(map.overlays)
        let lines = tracks.flatMap(\.segments).filter { $0.count >= 2 }.map { line in
            MKPolyline(coordinates: line.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }, count: line.count)
        }
        guard !lines.isEmpty else { return }
        map.addOverlay(MKMultiPolyline(lines))
        map.setVisibleMapRect(Self.home(lines), edgePadding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30), animated: false)
    }

    /// Cadre sur la zone la plus courue : un voyage lointain ne dézoome pas toute la carte.
    private static func home(_ lines: [MKPolyline]) -> MKMapRect {
        let centers = lines.map { MKMapPoint(x: $0.boundingMapRect.midX, y: $0.boundingMapRect.midY) }
        let middle = MKMapPoint(x: centers.map(\.x).sorted()[centers.count / 2], y: centers.map(\.y).sorted()[centers.count / 2])
        let near = zip(lines, centers).filter { $0.1.distance(to: middle) <= 25_000 }.map(\.0.boundingMapRect)
        return near.reduce(MKMapRect.null) { $0.union($1) }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var shown: [RouteShape] = []
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let lines = overlay as? MKMultiPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
            renderer.strokeColor = UIColor(IWTheme.metricPace).withAlphaComponent(0.45)
            renderer.lineWidth = 3
            renderer.lineCap = .round
            return renderer
        }
    }
}
