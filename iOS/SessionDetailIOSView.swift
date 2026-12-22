import SwiftUI
import Charts
import MapKit
import iWorkoutShared

// IW-UI-01-C04 §3/§13 : état partagé des graphiques de course (axe global
// [Distance | Temps] + curseur synchronisé entre tous les graphiques) et
// barre de filtres horizontale remplaçant les anciennes ancres de navigation.
// Les cartes restent regroupées en sous-vues dédiées (IW-STABILITY-01) : un
// TupleView variadique géant dans le body fait déborder la pile sur appareil.

/// Filtre du détail de séance (IW-UI-01-C04 §13) : masque les cartes non
/// concernées sans modifier leur contenu ni leur ordre interne.
enum DetailFilter: String, CaseIterable, Identifiable {
    case all
    case summary
    case performance
    case cardio
    case route
    case biomechanics
    case elevation
    case weather
    case sleep
    case quality

    var id: String { rawValue }

    var label: String {
        var result = ""
        switch self {
        case .all:
            result = "Tous"
        case .summary:
            result = "Résumé"
        case .performance:
            result = "Performance"
        case .cardio:
            result = "Cardio"
        case .route:
            result = "Parcours"
        case .biomechanics:
            result = "Biomécanique"
        case .elevation:
            result = "Altimétrie"
        case .weather:
            result = "Météo"
        case .sleep:
            result = "Sommeil"
        case .quality:
            result = "Qualité"
        }
        return result
    }
}

/// Détail d'une séance : en-tête, résumé permanent puis cartes filtrables dans
/// l'ordre imposé — Parcours, Allure/vitesse, FC, Zones, Performance/splits,
/// Cadence, Puissance, Biomécanique, Altimétrie, VO2max, Météo, Sommeil ×2,
/// Qualité. Les états indisponibles sont signalés compactement, jamais inventés.
struct SessionDetailIOSView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PhoneAppModel.self) private var model
    /// La séance est portée en état : la météo archivée (récupérée une fois puis
    /// persistée avec sa provenance) peut l'enrichir sans renaviguer.
    @State private var session: RunningSession

    private let readOnly: Bool

    init(session: RunningSession, readOnly: Bool = false) {
        self.readOnly = readOnly
        _session = State(initialValue: session)
    }

    @State private var analysis: SessionAnalysis?
    @State private var chartData: SessionChartData?
    @State private var previewSeries: [WorkoutPreviewMetric: [MetricChartSegment]] = [:]
    @State private var requestedWeather = false
    @State private var cachedSpeedStats: ChartSeriesStats?
    @State private var exportURL: URL?
    @State private var showShareSheet = false
    @State private var trackColorMode: TrackColorMode = .none
    /// Filtre actif (§13) : « Tous » par défaut, un seul à la fois.
    @State private var activeFilter: DetailFilter = .all
    @State private var detailRoute: SessionMetricRoute?
    // État partagé des graphiques de course (§3) : axe global + curseur commun.
    @State private var chartAxis: MetricChartAxis = .distance
    @State private var cursorX: Double?
    /// Métrique de la carte allure/vitesse (§4) : allure par défaut.
    @State private var paceSpeedMetric: PaceSpeedMetric = .pace

    var body: some View {
        // Tab bar masquée sur le détail (IW-UI-01-C01) pour exploiter la hauteur
        // de l'écran ; la navigation retour native est conservée (push dans la
        // NavigationStack de l'onglet parent).
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let analysis {
                    HealthStyleSessionOverview(
                        session: session, analysis: analysis, data: chart_data, previewSeries: previewSeries, speedStats: cachedSpeedStats,
                        unitSystem: model.settings.unitSystem, trackColorMode: $trackColorMode
                    ) { filter, anchor in
                        detailRoute = SessionMetricRoute(filter: filter, anchor: anchor)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
            .navigationDestination(item: $detailRoute) { route in
                if let analysis {
                    SessionMetricDetailScreen(
                        route: route, session: session, analysis: analysis, data: chart_data,
                        unitSystem: model.settings.unitSystem, trackColorMode: $trackColorMode,
                        onRefreshRecovery: refresh_recovery_task
                    )
                }
            }
            .screen_background()
            .navigationTitle(session.activityTypeName + (session.locationTypeName.lowercased().contains("extérieur") ? " (plein air)" : ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar_content }
            .toolbar(.hidden, for: .tabBar)
            .task {
                if analysis == nil {
                    load_analysis()
                    if readOnly && !LaunchArguments.is_demo_mode { refresh_recovery_task() }
                }
            }
            .task {
                if !requestedWeather {
                    requestedWeather = true
                    await load_archived_weather_task()
                }
            }
            .sheet(isPresented: $showShareSheet) {
                share_sheet
            }
            .onChange(of: chartAxis) {
                // Le curseur porte une abscisse dans l'unité de l'ancien axe :
                // il est réinitialisé au changement Distance ↔ Temps.
                cursorX = nil
            }
    }

    // MARK: - Barre de filtres (IW-UI-01-C04 §13)

    /// Sélecteur horizontal de filtres : capsules compactes (12–13 pt Dynamic
    /// Type), actif = fond bleu texte blanc, inactif = fond secondaire texte
    /// principal ; accessible en permanence pendant le défilement.
    private func filter_bar(proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DetailFilter.allCases) { filter in
                    filter_chip(filter, proxy: proxy)
                }
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, 8)
        }
        .background(.regularMaterial)
        .accessibilityIdentifier("filter-bar")
    }

    private func filter_chip(_ filter: DetailFilter, proxy: ScrollViewProxy) -> some View {
        let isActive = activeFilter == filter
        return Button {
            apply_filter(filter, proxy: proxy)
        } label: {
            Text(filter.label)
                .font(IWTheme.labelMedium())
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(chip_background(isActive), in: Capsule())
                .foregroundStyle(chip_text_color(isActive))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("filter-\(filter.rawValue)")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private func chip_background(_ isActive: Bool) -> Color {
        var result = IWTheme.separator
        if isActive {
            result = IWTheme.accent
        }
        return result
    }

    private func chip_text_color(_ isActive: Bool) -> Color {
        var result = IWTheme.textPrimary
        if isActive {
            result = .white
        }
        return result
    }

    /// Appui sur un filtre : activation (ou retour à « Tous » si c'est déjà
    /// celui actif), puis repositionnement du défilement au début du contenu.
    private func apply_filter(_ filter: DetailFilter, proxy: ScrollViewProxy) {
        var next = activeFilter
        if filter == activeFilter {
            next = .all
        } else {
            next = filter
        }
        if next != activeFilter {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                activeFilter = next
            }
            proxy.scrollTo("detail-top", anchor: .top)
        }
    }

    /// Données de graphiques préparées une seule fois par analyse chargée.
    private var chart_data: SessionChartData {
        if let chartData {
            return chartData
        }
        return SessionChartData.build(session: session, analysis: analysis)
    }

    // MARK: - Chargement

    private func load_analysis() {
        let computed = readOnly ? model.preview_analysis(for: session) : model.analysis(for: session)
        analysis = computed
        let data = SessionChartData.build(session: session, analysis: computed)
        chartData = data
        previewSeries = WorkoutPreviewMetric.prepare(session: session, data: data)
        cachedSpeedStats = PaceSpeedSeries.resolve(session: session, metric: .speed,
            kmLookup: KMLookup(series: data.distanceSeries), sessionStart: session.startDate).stats
        if !data.hasDistanceSamples {
            chartAxis = .time
        }
    }

    /// Recalcul manuel de l'analyse (formules versionnées, données brutes intactes).
    private func recalculate_analysis_task() {
        let recomputed = model.recalculate_analysis(for: session)
        analysis = recomputed
        let data = SessionChartData.build(session: session, analysis: recomputed)
        chartData = data
        previewSeries = WorkoutPreviewMetric.prepare(session: session, data: data)
        cachedSpeedStats = PaceSpeedSeries.resolve(session: session, metric: .speed,
            kmLookup: KMLookup(series: data.distanceSeries), sessionStart: session.startDate).stats
    }

    private func refresh_recovery_task() {
        Task {
            if readOnly {
                let report = await model.preview_recovery(for: session)
                if var current = analysis {
                    current.recovery = report
                    analysis = current
                }
            } else {
                await model.refresh_recovery(for: session)
                analysis = model.analysis(for: session)
            }
        }
    }

    /// Météo archivée Open-Meteo (complétion champ par champ, IW-UI-01-C04 §12) :
    /// une seule requête si des champs manquent, puis persistance datée du
    /// résultat (aucune nouvelle requête à chaque ouverture).
    /// Ignorée en mode vérification (captures déterministes, pas de réseau).
    private func load_archived_weather_task() async {
        var updated: RunningSession?
        if LaunchArguments.is_demo_mode {
            // Mode vérification : pas de requête réseau (captures déterministes).
            updated = nil
        } else {
            updated = await model.load_archived_weather(for: session, persist: !readOnly)
        }
        if let updated {
            session = updated
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(session.sourceDevice == HealthWorkoutImporter.sourceDevice ? "Source Santé" : "Enregistrée sur \(session.sourceDevice)", systemImage: "applewatch")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                if session.isInterrupted {
                    Label("Séance récupérée", systemImage: "exclamationmark.triangle")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.metricPace)
                }
                if let intent = session.intent {
                    Text(intent.label)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(IWTheme.accent.opacity(0.12), in: Capsule())
                        .foregroundStyle(IWTheme.accent)
                }
            }
            if let name = session.name {
                Text(name)
                    .font(IWTheme.sectionTitle())
                    .foregroundStyle(IWTheme.textPrimary)
            }
            if let comment = session.comment {
                Text(comment)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    // MARK: - Export

    private var toolbar_content: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Exporter", systemImage: "square.and.arrow.up") {
                Button("GPX") { export_session(.gpx) }
                Button("CSV") { export_session(.csv) }
                Button("JSON") { export_session(.json) }
            }
            if !readOnly {
                Button {
                    recalculate_analysis_task()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Recalculer l'analyse")
            }
        }
    }

    private enum SessionExportFormat: String {
        case gpx
        case csv
        case json
    }

    private func export_session(_ format: SessionExportFormat) {
        let fileName = "iworkout-\(session.id.uuidString.prefix(8))-\(format.rawValue)"
        var url: URL?
        switch format {
        case .gpx:
            let content = SessionExporters.gpx_string(session: session, name: session.name ?? "Séance iWorkout")
            url = write_export_file(content: content, fileName: fileName, extensionName: "gpx")
        case .csv:
            let content = SessionExporters.csv_string(session: session)
            url = write_export_file(content: content, fileName: fileName, extensionName: "csv")
        case .json:
            if let data = SessionExporters.json_data(session: session) {
                let directory = FileManager.default.temporaryDirectory
                let candidate = directory.appendingPathComponent("\(fileName).json")
                do {
                    try data.write(to: candidate)
                    url = candidate
                } catch {
                    url = nil
                }
            }
        }
        if let url {
            exportURL = url
            showShareSheet = true
        }
    }

    private func write_export_file(content: String, fileName: String, extensionName: String) -> URL? {
        var result: URL?
        let directory = FileManager.default.temporaryDirectory
        let candidate = directory.appendingPathComponent("\(fileName).\(extensionName)")
        do {
            try content.write(to: candidate, atomically: true, encoding: .utf8)
            result = candidate
        } catch {
            result = nil
        }
        return result
    }

    private var share_sheet: some View {
        NavigationStack {
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Partager \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                }
            } else {
                Text("Export indisponible.")
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Formats locaux

    private static let titleDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()
}

// MARK: - Groupes de cartes (IW-STABILITY-01)

/// Découpage des cartes en trois sous-vues : le body du détail ne compose plus
/// un seul type variadique géant dont la matérialisation au push NavigationStack
/// déborde la pile du thread principal sur appareil (crash P0). L'ordre imposé
/// est conservé ; le filtre masque les cartes sans changer leur position.

/// Vrai si la catégorie demandée est visible avec le filtre courant.
private func detail_filter_visible(_ category: DetailFilter, filter: DetailFilter) -> Bool {
    var result = false
    if filter == .all {
        result = true
    } else if filter == category {
        result = true
    }
    return result
}

/// Groupe 1 — Parcours et cardio : Parcours, Allure/vitesse, FC, Zones.
struct CardioRouteCards: View {
    let session: RunningSession
    let unitSystem: UnitSystem
    let analysis: SessionAnalysis
    let chartData: SessionChartData
    @Binding var trackColorMode: TrackColorMode
    let filter: DetailFilter
    @Binding var chartAxis: MetricChartAxis
    @Binding var cursorX: Double?
    @Binding var paceSpeedMetric: PaceSpeedMetric
    @State private var paceAxis: MetricChartAxis = .distance
    @State private var heartAxis: MetricChartAxis = .distance

    var body: some View {
        content.onAppear {
            if !chartData.hasDistanceSamples { paceAxis = .time; heartAxis = .time }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
        if detail_filter_visible(.route, filter: filter) {
            route_preview_card
        }
        if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
            cardio_cards
            pace_card
        } else {
            pace_card
            cardio_cards
        }
        }
    }

    @ViewBuilder private var pace_card: some View {
        if detail_filter_visible(.performance, filter: filter) {
            PaceSpeedCard(
                session: session, data: chartData, unitSystem: unitSystem,
                metric: $paceSpeedMetric, axis: $paceAxis, cursorX: $cursorX
            )
            .id("card-allure")
            .accessibilityIdentifier("card-allure")
        }
    }

    @ViewBuilder private var cardio_cards: some View {
        if detail_filter_visible(.cardio, filter: filter) {
            HeartRateCard(
                session: session, data: chartData, analysis: analysis, unitSystem: unitSystem,
                axis: $heartAxis, cursorX: $cursorX
            )
            .id("card-fc")
            .accessibilityIdentifier("card-fc")
            HeartRateZonesCard(session: session, analysis: analysis)
                .id("card-zones")
            .accessibilityIdentifier("card-zones")
        }
    }

    /// Carte du parcours (210 pt) : miniature STATIQUE ou état indisponible.
    private var route_preview_card: some View {
        // Identifiant sur l'en-tête uniquement : posé sur toute la carte, il
        // masquerait « route-mini » (zone de tracé) dans les tests UI.
        SectionCard(
            title: "Parcours",
            systemImage: "map",
            tint: IWTheme.metricDistance,
            headerAccessibilityID: "card-parcours"
        ) {
            if session.gpsPoints.count >= 2 {
                RoutePreview(points: session.gpsPoints, splits: analysis.kilometerSplits, colorMode: $trackColorMode,
                             windFromDegrees: session.weather.sorted { $0.observedAt < $1.observedAt }.compactMap(\.windFromDegrees).first)
            } else {
                UnavailableNote(message: "Aucun tracé GPS exploitable.", systemImage: "map")
            }
        }
    }
}

/// Groupe 2 — Performance : splits, Cadence, Puissance, Biomécanique.
struct MetricsCards: View {
    let session: RunningSession
    let unitSystem: UnitSystem
    let analysis: SessionAnalysis
    let chartData: SessionChartData
    let filter: DetailFilter
    @Binding var chartAxis: MetricChartAxis
    @Binding var cursorX: Double?
    @State private var cadenceAxis: MetricChartAxis = .time
    @State private var powerAxis: MetricChartAxis = .distance
    @State private var bioAxis: MetricChartAxis = .time

    var body: some View {
        if detail_filter_visible(.performance, filter: filter) {
            PerformanceSection(session: session, analysis: analysis, unitSystem: unitSystem)
                .id("card-performance")
            .accessibilityIdentifier("card-performance")
            CadenceCard(session: session, data: chartData, analysis: analysis, axis: $cadenceAxis, cursorX: $cursorX)
                .id("card-cadence")
            .accessibilityIdentifier("card-cadence")
            PowerCard(session: session, data: chartData, axis: $powerAxis, cursorX: $cursorX)
                .id("card-puissance")
            .accessibilityIdentifier("card-puissance")
        }
        if detail_filter_visible(.biomechanics, filter: filter) {
            BiomechanicsCard(session: session, data: chartData, analysis: analysis, unitSystem: unitSystem, axis: $bioAxis, cursorX: $cursorX)
                .id("card-biomecanique")
            .accessibilityIdentifier("card-biomecanique")
        }
    }
}

/// Groupe 3 — Environnement et récupération : Altimétrie, VO2max, Météo,
/// Sommeil précédent, Sommeil suivant+récupération, Qualité des données.
struct EnvironmentRecoveryCards: View {
    let session: RunningSession
    let analysis: SessionAnalysis
    let filter: DetailFilter
    let onRefreshRecovery: () -> Void

    var body: some View {
        if detail_filter_visible(.elevation, filter: filter) {
            ElevationCard(analysis: analysis)
                .id("card-altimetrie")
            .accessibilityIdentifier("card-altimetrie")
        }
        if detail_filter_visible(.cardio, filter: filter) {
            Vo2maxCard(session: session)
                .id("card-vo2max")
            .accessibilityIdentifier("card-vo2max")
        }
        if detail_filter_visible(.weather, filter: filter) {
            WeatherCard(session: session, analysis: analysis)
                .id("card-meteo")
            .accessibilityIdentifier("card-meteo")
        }
        if detail_filter_visible(.sleep, filter: filter) {
            SleepNightCard(
                title: "Sommeil précédent",
                systemImage: "moon.stars.fill",
                detail: analysis.recovery?.previousNightDetail,
                isWindowClosed: true,
                noEpisodeMessage: "Aucun épisode de sommeil significatif trouvé avant la séance.",
                onRefresh: onRefreshRecovery
            )
            .id("card-sommeil-precedent")
            .accessibilityIdentifier("card-sommeil-precedent")
            SleepNightCard(
                title: "Sommeil suivant et récupération",
                systemImage: "bed.double",
                detail: analysis.recovery?.nightDetail,
                isWindowClosed: RecoveryService.is_window_closed(sessionEnd: session.endDate),
                noEpisodeMessage: "Aucun épisode de sommeil significatif trouvé après la séance.",
                recoveryReport: analysis.recovery,
                onRefresh: onRefreshRecovery
            )
            .accessibilityIdentifier("card-sommeil-suivant")
        }
        if detail_filter_visible(.quality, filter: filter) {
            SectionCard(title: "Signal GPS", systemImage: "location", tint: IWTheme.metricDistance) {
                GPSAccuracyDistribution(points: session.gpsPoints)
            }
            TechnicalSection(session: session, analysis: analysis)
                .id("card-qualite")
            .accessibilityIdentifier("card-qualite")
        }
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return NavigationStack {
        SessionDetailIOSView(session: RunningSession(id: UUID(), startDate: Date(), endDate: Date(), sourceDevice: "watch"))
    }
    .environment(model)
}
#endif

// Vue d’ensemble de la séance. Les cartes de détail conservent les séries,
// leur provenance et leurs commandes de sélection.
private struct HealthStyleSessionOverview: View {
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let previewSeries: [WorkoutPreviewMetric: [MetricChartSegment]]
    let speedStats: ChartSeriesStats?
    let unitSystem: UnitSystem
    @Binding var trackColorMode: TrackColorMode
    let open: (DetailFilter, String?) -> Void

    private func number(_ value: Double?, _ unit: String, _ decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "—" }
        return "\(Formatters.number_string(value, decimals: decimals)) \(unit)"
    }

    private func group(_ title: String, icon: String, color: Color, filter: DetailFilter,
                       anchor: String?, rows: [(String, String)]) -> some View {
        Button {
            open(filter, anchor)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(title, systemImage: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IWTheme.textSecondary)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.0).foregroundStyle(IWTheme.textSecondary)
                        Spacer(minLength: 4)
                        Text(row.1)
                            .foregroundStyle(IWTheme.textPrimary)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(IWCardPressStyle())
        .accessibilityIdentifier("overview-\(anchor ?? filter.rawValue)")
    }


    private var workout_header: some View {
        let type = session.activityTypeName.lowercased()
        let symbol = type.contains("vélo") || type.contains("cycl") ? "bicycle" :
            type.contains("marche") ? "figure.walk" : "figure.run"
        let effortZone = session.avgHeartRate.flatMap { bpm in
            session.heartRateZones.zones.first { bpm <= $0.upperBoundBpm }
        }
        let name = session.name.flatMap { $0.hasPrefix("Importée depuis") ? nil : $0 }
        return VStack(alignment: .leading, spacing: 10) {
            Text(Self.workout_date(session.startDate))
                .font(.title3.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            if let name {
                Text(name).font(.headline).foregroundStyle(IWTheme.textPrimary)
            }
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                Text(Formatters.distance_string(meters: session.distanceMeters))
                    .font(.title2.bold().monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                Spacer()
                if let effortZone {
                    Label("Z\(effortZone.index) · \(effortZone.name)", systemImage: "heart.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(IWTheme.metricHeartRate)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(IWTheme.metricHeartRate.opacity(0.1), in: Capsule())
                        .accessibilityLabel("Zone de fréquence cardiaque moyenne : \(effortZone.name)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func workout_date(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var zoneColors: [Color] { IWTheme.zoneColors }
    private var zones: [HeartRateZone] {
        session.heartRateZones.zones.filter { (session.zoneSeconds[$0.index] ?? 0) > 0 }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            workout_header
            VStack(spacing: 10) {
                if session.gpsPoints.count >= 2 {
                    RoutePreview(points: session.gpsPoints, splits: analysis.kilometerSplits, colorMode: $trackColorMode,
                                 windFromDegrees: session.weather.sorted { $0.observedAt < $1.observedAt }.compactMap(\.windFromDegrees).first)
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                }
                WorkoutPreviewCarousel(session: session, analysis: analysis, data: data, series: previewSeries, unitSystem: unitSystem) { filter, anchor in
                    open(filter, anchor)
                }
            }
            .padding(.vertical, 4)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            group("Temps", icon: "clock", color: IWTheme.accent, filter: .summary, anchor: "card-temps", rows: [
                ("Départ", session.startDate.formatted(date: .omitted, time: .shortened)),
                ("Arrivée", session.endDate.formatted(date: .omitted, time: .shortened)),
                ("Temps actif", Formatters.duration_string(seconds: session.activeDuration)),
                ("Temps total", Formatters.duration_string(seconds: session.totalDuration))
            ])
            group("Vitesse", icon: "speedometer", color: IWTheme.metricPace, filter: .performance,
                  anchor: "card-vitesse", rows: [
                    ("Vitesse minimale", Formatters.speed_string(kmh: speedStats?.min, unitSystem: unitSystem)),
                    ("Vitesse moyenne", Formatters.speed_string(kmh: speedStats?.mean ?? session.avgSpeedKmh, unitSystem: unitSystem)),
                    ("Vitesse maximale", Formatters.speed_string(kmh: speedStats?.max, unitSystem: unitSystem))
                  ])
            group("Allure", icon: "gauge.with.dots.needle.50percent", color: IWTheme.metricPace,
                  filter: .performance, anchor: "card-allure", rows: [
                    ("Allure moyenne", Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: unitSystem)),
                    ("Meilleure allure mesurée", number_pace(data.paceStats?.min))
                  ])
            splits_overview
            group("Puissance", icon: "bolt.fill", color: IWTheme.metricPower, filter: .performance,
                  anchor: "card-puissance", rows: [
                    ("Puissance moyenne", number(session.avgPower, "W")),
                    ("Puissance maximale", number(session.maxPower, "W")),
                    ("Puissance minimale", number(data.powerStats?.min, "W"))
                  ])
            group("Dynamiques de course", icon: "figure.run", color: IWTheme.metricCadence,
                  filter: .biomechanics, anchor: "card-biomecanique", rows: [
                    ("Cadence moyenne", number(session.avgCadence, "pas/min")),
                    ("Cadence maximale", number(session.maxCadence, "pas/min")),
                    ("Pas", number(session.totalSteps, "")),
                    ("Longueur de pas", number(data.strideLengthStats?.mean, "m", 2)),
                    ("Oscillation verticale", number(data.verticalOscillationCmStats?.mean, "cm", 1)),
                    ("Contact au sol", number(data.groundContactMsStats?.mean, "ms"))
                  ])
            group("Dénivelé", icon: "mountain.2", color: IWTheme.metricElevation, filter: .elevation,
                  anchor: "card-altimetrie", rows: [
                    ("Dénivelé positif", elevation_value(positive: true)),
                    ("Dénivelé négatif", elevation_value(positive: false)),
                    ("Altitude minimale", number(analysis.elevation?.minElevationM, "m")),
                    ("Altitude maximale", number(analysis.elevation?.maxElevationM, "m"))
                  ])
            group("Cœur", icon: "heart.fill", color: IWTheme.metricHeartRate, filter: .cardio,
                  anchor: "card-fc", rows: [
                    ("FC moyenne", number(session.avgHeartRate, "bpm")),
                    ("FC maximale", number(session.maxHeartRate, "bpm")),
                    ("VO₂ max", number(session.vo2maxAtDate?.valueMlPerKgMin, "mL/(kg·min)", 1))
                  ])
            zone_overview
            group("Énergie", icon: "flame.fill", color: IWTheme.metricPace, filter: .summary,
                  anchor: "card-energie", rows: [
                    ("Énergie active", number(session.activeEnergyKcal, "kcal")),
                    ("Énergie totale", number(session.totalEnergyKcal, "kcal")),
                    ("Par kilomètre", number(energy_per_km, "kcal/km", 1))
                  ])
            group("Charge d’entraînement", icon: "chart.bar.xaxis", color: IWTheme.metricHeartRate,
                  filter: .cardio, anchor: "card-zones", rows: [
                    ("TRIMP", number(analysis.trimp?.totalTrimp, "")),
                    ("TRIMP / km", number(analysis.trimp?.trimpPerKm, "", 1)),
                    ("TRIMP / min", number(analysis.trimp?.trimpPerMinute, "", 2))
                  ])
            weather_preview
            sleep_preview
            VStack(alignment: .leading, spacing: 10) {
                Button { open(.quality, "card-qualite") } label: {
                    Label("Signal GPS", systemImage: "location")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IWTheme.metricDistance)
                }.buttonStyle(.plain)
                GPSAccuracyDistribution(points: session.gpsPoints)
                Text(session.sourceDevice == HealthWorkoutImporter.sourceDevice ? "Source : Santé" : "Source : \(session.sourceDevice)")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
            .padding(16)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var weather_preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open(.weather, nil) } label: {
                Label("Météo", systemImage: "cloud.sun")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IWTheme.accent)
            }.buttonStyle(.plain)
            if let weather = session.weather.last {
                HStack(spacing: 10) {
                    Image(systemName: weather.symbolName)
                        .font(.largeTitle).symbolRenderingMode(.multicolor)
                    Text(number(weather.temperatureCelsius, "°C"))
                        .font(.title.bold().monospacedDigit())
                    Spacer()
                    Text(weather.observedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 12) {
                    weather_tile("Humidité", icon: "humidity", value: weather.humidity.map { number($0 * 100, "%") })
                    weather_tile("Vent", icon: "wind", value: weather.windSpeedMs.map { number($0 * 3.6, "km/h") })
                    weather_tile("Rafales", icon: "wind.circle", value: weather.windGustMs.map { number($0 * 3.6, "km/h") })
                    weather_tile("Pression", icon: "gauge.medium", value: weather.pressureHpa.map { number($0, "hPa") })
                    weather_tile("Pluie", icon: "cloud.rain", value: weather.precipitationIntensityMmH.map { number($0, "mm/h", 1) })
                    weather_tile("UV", icon: "sun.max", value: weather.uvIndex.map { number($0, "") })
                }
                Text(weather.source.label).font(.caption).foregroundStyle(IWTheme.textSecondary)
            } else {
                Text("Météo indisponible").font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func weather_tile(_ title: String, icon: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption).foregroundStyle(IWTheme.accent)
            Text(value ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
        }
    }

    private var sleep_preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open(.sleep, "card-sommeil-precedent") } label: {
                Label("Sommeil et récupération", systemImage: "bed.double")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
            }.buttonStyle(.plain)
            if let detail = analysis.recovery?.previousNightDetail {
                sleep_chart(detail, title: "Nuit précédente")
            }
            if let detail = analysis.recovery?.nightDetail {
                sleep_chart(detail, title: "Nuit suivante")
            }
            if analysis.recovery?.previousNightDetail == nil && analysis.recovery?.nightDetail == nil {
                Text("Aucune nuit disponible pour cette séance.")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func sleep_chart(_ detail: NightDetail, title: String) -> some View {
        let anchor = title == "Nuit précédente" ? "card-sommeil-precedent" : "card-sommeil-suivant"
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Button { open(.sleep, anchor) } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(IWTheme.accent)
                .accessibilityLabel("Détail du sommeil, \(title)")
            }
            preview_sleep_row("Durée du sommeil", Formatters.duration_string(seconds: detail.report.totalSleepSeconds))
            preview_sleep_row("Score de sommeil Apple", "Indisponible")
            if let seconds = detail.report.deepSleepSeconds {
                preview_sleep_row("Sommeil profond", Formatters.duration_string(seconds: seconds))
            }
            if let seconds = detail.report.remSleepSeconds {
                preview_sleep_row("Sommeil paradoxal", Formatters.duration_string(seconds: seconds))
            }
            if let seconds = detail.report.coreSleepSeconds {
                preview_sleep_row("Sommeil lent", Formatters.duration_string(seconds: seconds))
            }
            preview_sleep_row("Réveils", "\(detail.wakeCount) · \(Formatters.duration_string(seconds: detail.wakeTotalSeconds))")
            if !detail.segments.isEmpty {
                HypnogramChart(segments: detail.segments, episodeStart: detail.report.episodeStart, episodeEnd: detail.report.episodeEnd)
            }
            sleep_measure_preview("Fréquence cardiaque", samples: detail.heartRateSamples, unit: "bpm")
            sleep_measure_preview("Respiration", samples: detail.respiratoryRateSamples, unit: "resp/min")
            sleep_measure_preview("VFC", samples: detail.hrvSdnnSamples, unit: "ms")
            sleep_measure_preview("SpO₂", samples: detail.spo2Samples, unit: "%")
            sleep_measure_preview("Température du poignet", samples: detail.wristTemperatureCelsiusSamples, unit: "°C")
        }
    }

    private func preview_sleep_row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(IWTheme.textSecondary)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
                .multilineTextAlignment(.trailing)
        }.font(.caption)
    }

    private func sleep_measure_preview(_ title: String, samples: [MetricSample], unit: String) -> some View {
        let values = samples.map(\.value).filter { $0.isFinite }
        func formatted(_ value: Double?) -> String {
            guard let value else { return "—" }
            return Formatters.number_string(value, decimals: 1) + " " + unit
        }
        let mean = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(IWTheme.accent)
            if values.isEmpty {
                Text("Non mesurée").font(.caption).foregroundStyle(IWTheme.textSecondary)
            } else {
                preview_sleep_row("Minimum", formatted(values.min()))
                preview_sleep_row("Moyenne", formatted(mean))
                preview_sleep_row("Maximum", formatted(values.max()))
            }
        }
    }

    private var splits_overview: some View {
        WorkoutSplitsPreview(splits: analysis.kilometerSplits, unitSystem: unitSystem) {
            open(.performance, "card-performance")
        }
    }

    private var zone_overview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open(.cardio, "card-zones") } label: {
                Label("Zones de fréquence cardiaque", systemImage: "heart.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IWTheme.metricHeartRate)
            }.buttonStyle(.plain)
            if !zones.isEmpty {
                Chart(zones, id: \.index) { zone in
                    SectorMark(angle: .value("Durée", session.zoneSeconds[zone.index] ?? 0),
                               innerRadius: .ratio(0.64), angularInset: 2)
                        .foregroundStyle(zoneColors[min(4, max(0, zone.index - 1))])
                }
                .chartLegend(.hidden)
                .frame(height: 145)
                let classified = zones.reduce(0.0) { $0 + (session.zoneSeconds[$1.index] ?? 0) }
                ForEach(zones, id: \.index) { zone in
                    let seconds = session.zoneSeconds[zone.index] ?? 0
                    let fraction = classified > 0 ? min(1, max(0, seconds / classified)) : 0
                    let color = zoneColors[min(4, max(0, zone.index - 1))]
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Z\(zone.index) · \(zone.name)").foregroundStyle(color)
                            Spacer()
                            Text(Formatters.duration_string(seconds: seconds)).monospacedDigit()
                        }.font(.caption)
                        HStack {
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(color.opacity(0.16))
                                    Capsule().fill(color).frame(width: proxy.size.width * fraction)
                                }
                            }.frame(height: 10)
                            Text(Formatters.number_string(fraction * 100, decimals: 0) + " %")
                                .font(.caption.monospacedDigit()).frame(width: 42, alignment: .trailing)
                        }
                    }
                }
            } else {
                Text("Zones indisponibles").font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(16)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var energy_per_km: Double? {
        guard let energy = session.activeEnergyKcal, session.distanceMeters > 0 else { return nil }
        return energy / (session.distanceMeters / 1000)
    }

    private func number_pace(_ value: Double?) -> String {
        Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem)
    }

    private func elevation_value(positive: Bool) -> String {
        guard let elevation = analysis.elevation,
              (positive ? elevation.positiveElevationAvailable : elevation.negativeElevationAvailable) != false else { return "—" }
        return number(positive ? elevation.positiveElevationM : elevation.negativeElevationM, "m")
    }

    private func sleep_duration(_ seconds: Double?) -> String {
        guard let seconds else { return "—" }
        return Formatters.duration_string(seconds: seconds)
    }
}

private struct SessionMetricRoute: Hashable {
    let filter: DetailFilter
    let anchor: String?
}

private struct SessionMetricDetailScreen: View {
    let route: SessionMetricRoute
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let unitSystem: UnitSystem
    @Binding var trackColorMode: TrackColorMode
    let onRefreshRecovery: () -> Void
    @State private var axis: MetricChartAxis = .distance
    @State private var cursor: Double?
    @State private var metric: PaceSpeedMetric = .pace

    var body: some View {
        if let kind = RunningMetricDetail.Kind(anchor: route.anchor) {
            RunningMetricDetail(kind: kind, session: session, analysis: analysis, data: data, unitSystem: unitSystem)
        } else {
            other_details
        }
    }

    private var other_details: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if route.filter == .summary && route.anchor == "card-temps" {
                        WorkoutTimeDetail(session: session)
                            .id("card-temps")
                    } else if route.anchor == "card-energie" {
                        WorkoutEnergyDetail(session: session)
                            .id("card-energie")
                    } else if route.filter == .summary {
                        SummaryCard(session: session, unitSystem: unitSystem, analysis: analysis)
                    }
                    if route.anchor != "card-energie" {
                    CardioRouteCards(
                        session: session, unitSystem: unitSystem, analysis: analysis, chartData: data,
                        trackColorMode: $trackColorMode, filter: route.filter, chartAxis: $axis,
                        cursorX: $cursor, paceSpeedMetric: $metric
                    )
                    MetricsCards(session: session, unitSystem: unitSystem, analysis: analysis,
                                 chartData: data, filter: route.filter, chartAxis: $axis, cursorX: $cursor)
                    EnvironmentRecoveryCards(session: session, analysis: analysis, filter: route.filter,
                                             onRefreshRecovery: onRefreshRecovery)
                    }
                }
                .padding(IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle(route.anchor == "card-temps" ? "Temps" : route.anchor == "card-energie" ? "Énergie" : route.filter.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task {
                if !data.hasDistanceSamples { axis = .time }
                if route.anchor == "card-vitesse" { metric = .speed }
                if let anchor = route.anchor {
                    await Task.yield()
                    proxy.scrollTo(anchor == "card-vitesse" ? "card-allure" : anchor, anchor: .top)
                }
            }
        }
    }
}

/// Chaque entrée ouvre une page dédiée, avec son propre curseur et ses unités.
private struct RunningMetricDetail: View {
    enum Kind: String {
        case pace = "Allure", speed = "Vitesse", power = "Puissance"

        init?(anchor: String?) {
            switch anchor {
            case "card-allure": self = .pace
            case "card-vitesse": self = .speed
            case "card-puissance": self = .power
            default: return nil
            }
        }
    }

    let kind: Kind
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let unitSystem: UnitSystem
    @State private var axis: MetricChartAxis = .distance
    @State private var cursor: Double?
    @State private var metric: PaceSpeedMetric

    init(kind: Kind, session: RunningSession, analysis: SessionAnalysis, data: SessionChartData, unitSystem: UnitSystem) {
        self.kind = kind
        self.session = session
        self.analysis = analysis
        self.data = data
        self.unitSystem = unitSystem
        _metric = State(initialValue: kind == .speed ? .speed : .pace)
    }

    private func split_value(_ split: SessionSplit) -> String {
        switch kind {
        case .pace: return Formatters.pace_string(sec_per_km: split.paceSecPerKm, unitSystem: unitSystem)
        case .speed: return Formatters.speed_string(kmh: split.speedKmh, unitSystem: unitSystem)
        case .power:
            guard let power = split.avgPowerW else { return "—" }
            return Formatters.number_string(power, decimals: 2) + " W"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if kind == .power {
                    PowerCard(session: session, data: data, axis: $axis, cursorX: $cursor)
                } else {
                    PaceSpeedCard(session: session, data: data, unitSystem: unitSystem,
                                  metric: $metric, axis: $axis, cursorX: $cursor, showsMetricPicker: false)
                }
                SectionCard(title: kind.rawValue + " par kilomètre", systemImage: "list.number", tint: IWTheme.accent) {
                    let splits = analysis.kilometerSplits.filter { $0.kind == .kilometer || $0.kind == .finalPartial }
                    if splits.isEmpty {
                        Text("Aucun segment exploitable.").foregroundStyle(IWTheme.textSecondary)
                    } else {
                        ForEach(splits) { split in
                            DetailRow(
                                title: split.kind == .finalPartial
                                    ? "Fin de course · \(Formatters.number_string(split.distanceM / 1000, decimals: 2)) km"
                                    : "Kilomètre \(split.index)",
                                value: split_value(split)
                            )
                        }
                    }
                }
            }
            .padding(IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { if !data.hasDistanceSamples { axis = .time } }
    }
}

/// Distribution lissée des précisions horizontales observées, en mètres.
/// La densité décrit les points GPS disponibles, sans créer de mesures GPS.
struct GPSAccuracyDistribution: View {
    private struct DensityPoint: Identifiable {
        let x: Double
        let density: Double
        var id: Double { x }
    }
    private let curve: [DensityPoint]
    private let median: Double?
    private let count: Int
    @State private var selection: Double?

    init(points: [GPSSample]) {
        let values = points.map(\.horizontalAccuracy).filter { $0.isFinite && $0 > 0 }
        count = values.count
        median = RunningMath.median(values)
        guard let low = values.min(), let high = values.max() else {
            curve = []
            return
        }
        let bandwidth = max(0.1, (high - low) / max(4, pow(Double(values.count), 0.2) * 2))
        let start = max(0, low - 3 * bandwidth)
        let end = high + 3 * bandwidth
        curve = (0...80).map { index in
            let x = start + (end - start) * Double(index) / 80
            let sum = values.reduce(0.0) { partial, value in
                let z = (x - value) / bandwidth
                return partial + exp(-0.5 * z * z)
            }
            return DensityPoint(x: x, density: sum / (Double(values.count) * bandwidth * sqrt(2 * .pi)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let median, !curve.isEmpty {
                Text("Précision médiane  \(Formatters.number_string(median, decimals: 2)) m")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricDistance)
                Chart {
                    ForEach(curve) { point in
                        AreaMark(x: .value("Précision (m)", point.x), y: .value("Densité", point.density))
                            .foregroundStyle(IWTheme.metricDistance.opacity(0.2))
                        LineMark(x: .value("Précision (m)", point.x), y: .value("Densité", point.density))
                            .foregroundStyle(IWTheme.metricDistance)
                    }
                    RuleMark(x: .value("Médiane", median)).foregroundStyle(IWTheme.textSecondary)
                    if let selection {
                        RuleMark(x: .value("Sélection", selection)).foregroundStyle(IWTheme.accent)
                    }
                }
                .chartXSelection(value: $selection)
                .chartYAxis(.hidden)
                .frame(height: 155)
                if let selection {
                    Text("Précision sélectionnée : \(Formatters.number_string(selection, decimals: 2)) m")
                        .font(.caption.monospacedDigit())
                }
                Text("Précision horizontale (m) · \(count) points · plus faible = meilleure")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            } else {
                Text("Précision GPS indisponible")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }
}

private struct WorkoutEnergyDetail: View {
    let session: RunningSession

    private func formatted(_ value: Double?, unit: String) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return Formatters.number_string(value, decimals: 2) + " " + unit
    }

    var body: some View {
        let active = session.activeEnergyKcal
        let minutes = session.activeDuration / 60
        let kilometers = session.distanceMeters / 1000
        SectionCard(title: "Énergie", systemImage: "flame.fill", tint: IWTheme.metricPace) {
            DetailRow(title: "Énergie active", value: formatted(active, unit: "kcal"))
            DetailRow(title: "Énergie totale", value: formatted(session.totalEnergyKcal, unit: "kcal"))
            DetailRow(title: "Énergie active / minute", value: formatted(minutes > 0 ? active.map { $0 / minutes } : nil, unit: "kcal/min"))
            DetailRow(title: "Énergie active / kilomètre", value: formatted(kilometers > 0 ? active.map { $0 / kilometers } : nil, unit: "kcal/km"))
            ProvenanceLine(text: "Santé · énergie active enregistrée pendant la séance. Le total inclut l’énergie de repos lorsqu’elle est disponible.")
        }
    }
}

private struct WorkoutTimeDetail: View {
    let session: RunningSession
    private var pauses: [PauseInterval] {
        session.pauses.compactMap { pause in
            let start = max(session.startDate, pause.start)
            let end = min(session.endDate, pause.end)
            return end > start ? PauseInterval(start: start, end: end) : nil
        }.sorted { $0.start < $1.start }
    }
    private func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }
    var body: some View {
        SectionCard(title: "Temps", systemImage: "clock", tint: IWTheme.accent) {
            DetailRow(title: "Départ", value: clock(session.startDate))
            DetailRow(title: "Arrivée", value: clock(session.endDate))
            DetailRow(title: "Durée active", value: Formatters.duration_string(seconds: session.activeDuration))
            DetailRow(title: "Durée écoulée, pauses incluses", value: Formatters.duration_string(seconds: session.endDate.timeIntervalSince(session.startDate)))
            if pauses.isEmpty {
                Text("Aucun intervalle de pause enregistré.")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            } else {
                ForEach(Array(pauses.enumerated()), id: \.offset) { index, pause in
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Pause \(index + 1)", systemImage: "pause.circle")
                        DetailRow(title: "Arrêt", value: clock(pause.start))
                        DetailRow(title: "Reprise", value: clock(pause.end))
                        DetailRow(title: "Durée", value: Formatters.duration_string(seconds: pause.end.timeIntervalSince(pause.start)))
                    }
                }
            }
        }
    }
}

private enum WorkoutPreviewMetric: String, CaseIterable {
    case heart, power, pace, elevation

    static func prepare(session: RunningSession, data: SessionChartData) -> [Self: [MetricChartSegment]] {
        let axis: MetricChartAxis = data.hasDistanceSamples ? .distance : .time
        let pauses = session.pauses.compactMap { pause -> ClosedRange<Double>? in
            let start = max(0, pause.start.timeIntervalSince(session.startDate))
            let end = min(session.totalDuration, pause.end.timeIntervalSince(session.startDate))
            return end > start ? start...end : nil
        }
        let lookup = KMLookup(series: data.distanceSeries)
        var result: [Self: [MetricChartSegment]] = [:]
        for metric in allCases {
            let series: [ChartSeriesPoint]
            switch metric {
            case .heart: series = data.heartRatePoints
            case .power: series = data.powerPoints
            case .pace: series = data.pacePoints
            case .elevation:
                series = data.elevationPoints.map {
                    ChartSeriesPoint(id: $0.id, timestamp: $0.timestamp, km: lookup.km(at: $0.timestamp), value: $0.value)
                }
            }
            let points = MetricChartSeries.prepare(series, sessionStart: session.startDate)
            result[metric] = MetricChartSeries.segments(points, axis: axis, pauses: pauses)
        }
        return result
    }

    var title: String {
        switch self {
        case .heart: return "Rythme cardiaque"
        case .power: return "Puissance"
        case .pace: return "Allure"
        case .elevation: return "Dénivelé"
        }
    }

    var tint: Color {
        switch self {
        case .heart: return IWTheme.metricHeartRate
        case .power: return IWTheme.metricPower
        case .pace: return IWTheme.metricPace
        case .elevation: return IWTheme.metricElevation
        }
    }

    var destination: (DetailFilter, String) {
        switch self {
        case .heart: return (.cardio, "card-fc")
        case .power: return (.performance, "card-puissance")
        case .pace: return (.performance, "card-allure")
        case .elevation: return (.elevation, "card-altimetrie")
        }
    }
}

/// Les quatre vues du graphique de la séance se parcourent horizontalement.
private struct WorkoutPreviewCarousel: View {
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let series: [WorkoutPreviewMetric: [MetricChartSegment]]
    let unitSystem: UnitSystem
    let open: (DetailFilter, String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var chartHeight = 180.0
    @State private var page: WorkoutPreviewMetric = .heart
    @GestureState private var dragOffset: CGFloat = 0
    @State private var isScrubbing = false

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let index = WorkoutPreviewMetric.allCases.firstIndex(of: page) ?? 0
                HStack(alignment: .top, spacing: 0) {
                    ForEach(WorkoutPreviewMetric.allCases, id: \.self) { metric in
                        WorkoutPreviewChart(session: session, analysis: analysis, data: data,
                            segments: series[metric] ?? [], unitSystem: unitSystem, metric: metric,
                            chartHeight: chartHeight, isScrubbing: $isScrubbing, open: {
                                let destination = metric.destination
                                open(destination.0, destination.1)
                            })
                            .padding(.horizontal, 4)
                            .frame(width: width)
                    }
                }
                .offset(x: -CGFloat(index) * width + dragOffset)
                .frame(width: width, alignment: .leading)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .updating($dragOffset) { value, offset, _ in
                            guard !isScrubbing, abs(value.translation.width) > abs(value.translation.height) else { return }
                            let dx = value.translation.width
                            offset = (index == 0 && dx > 0) || (index == WorkoutPreviewMetric.allCases.count - 1 && dx < 0) ? dx * 0.18 : dx
                        }
                        .onEnded { value in
                            guard !isScrubbing, abs(value.translation.width) > abs(value.translation.height) else { return }
                            let dx = value.predictedEndTranslation.width
                            let step = dx < -width * 0.22 ? 1 : (dx > width * 0.22 ? -1 : 0)
                            let next = min(max(0, index + step), WorkoutPreviewMetric.allCases.count - 1)
                            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
                                page = WorkoutPreviewMetric.allCases[next]
                            }
                        }
                )
            }
            .frame(height: chartHeight + 120)

            HStack(spacing: 6) {
                ForEach(WorkoutPreviewMetric.allCases, id: \.self) { metric in
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { page = metric }
                    } label: {
                        Capsule()
                            .fill(page == metric ? IWTheme.accent : IWTheme.textSecondary.opacity(0.3))
                            .frame(width: page == metric ? 18 : 7, height: 7)
                            .frame(width: 26, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(metric.title)
                    .accessibilityIdentifier("preview-page-\(metric.rawValue)")
                    .accessibilityValue(page == metric ? "Sélectionné" : "Non sélectionné")
                    .accessibilityAddTraits(page == metric ? .isSelected : [])
                }
            }
            .accessibilityLabel("Graphiques de la séance")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}

private struct WorkoutPreviewChart: View {
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let segments: [MetricChartSegment]
    let unitSystem: UnitSystem
    let metric: WorkoutPreviewMetric
    let chartHeight: Double
    @Binding var isScrubbing: Bool
    let open: () -> Void
    @State private var selection: Double?

    private var axis: MetricChartAxis { data.hasDistanceSamples ? .distance : .time }
    private var total: Double { axis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds }
    private var selected: MetricChartPoint? {
        guard let selection else { return nil }
        return MetricChartSeries.display_point(selection, segments: segments, axis: axis, singletonTolerance: total * 0.02)
    }
    private var summary: (String, String, String, String) {
        switch metric {
        case .heart:
            return ("Moyenne", number(session.avgHeartRate, "bpm"), "Maximum", number(session.maxHeartRate, "bpm"))
        case .power:
            return ("Moyenne", number(session.avgPower, "W"), "Maximum", number(session.maxPower, "W"))
        case .pace:
            return ("Moyenne", Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: unitSystem),
                    "Meilleure", Formatters.pace_string(sec_per_km: data.paceStats?.min, unitSystem: unitSystem))
        case .elevation:
            let report = analysis.elevation
            return ("Dénivelé positif", report?.positiveElevationAvailable == true ? number(report?.positiveElevationM, "m") : "—",
                    "Dénivelé négatif", report?.negativeElevationAvailable == true ? number(report?.negativeElevationM, "m") : "—")
        }
    }
    private func number(_ value: Double?, _ unit: String) -> String {
        guard let value else { return "—" }
        return Formatters.number_string(value, decimals: 0) + " " + unit
    }
    private func format(_ value: Double) -> String {
        switch metric {
        case .heart: return number(value, "bpm")
        case .power: return number(value, "W")
        case .pace: return Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem)
        case .elevation: return number(value, "m")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: open) {
                HStack {
                    Text(metric.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .foregroundStyle(metric.tint)
            }
            .buttonStyle(.plain)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.1).font(.title2.bold().monospacedDigit()).foregroundStyle(metric.tint)
                    Text(summary.0).font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(summary.3).font(.headline.monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                    Text(summary.2).font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
            if segments.isEmpty {
                Text("Données indisponibles").font(.caption).foregroundStyle(IWTheme.textSecondary)
                Spacer()
            } else {
                preview_chart
                Group {
                    if let selected {
                        Text(format(selected.value)).font(.caption.monospacedDigit()).foregroundStyle(metric.tint)
                            .accessibilityIdentifier("preview-selection-\(metric.rawValue)")
                    } else {
                        Text(" ").font(.caption).accessibilityHidden(true)
                    }
                }
                .frame(height: 15)
            }
        }
        .padding(.top, 8)
    }

    private func summary_item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(metric.tint)
            Text(title).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }.frame(maxWidth: .infinity)
    }

    private var preview_baseline: Double {
        let values = segments.flatMap(\.points).map(\.value).filter(\.isFinite)
        return metric == .pace ? (values.max() ?? 0) : (values.min() ?? 0)
    }

    private var heart_gradient: LinearGradient {
        let values = segments.flatMap(\.points).map(\.value).filter(\.isFinite)
        let low = values.min() ?? 0
        let high = max(low + 1, values.max() ?? 1)
        let colors = IWTheme.zoneColors
        let zones = session.heartRateZones.zones.sorted { $0.upperBoundBpm < $1.upperBoundBpm }
        func color(_ bpm: Double) -> Color {
            let index = zones.firstIndex { bpm <= $0.upperBoundBpm } ?? max(0, zones.count - 1)
            return colors.isEmpty ? IWTheme.metricHeartRate : colors[min(index, colors.count - 1)]
        }
        var stops: [Gradient.Stop] = [.init(color: color(low), location: 0)]
        for zone in zones where zone.upperBoundBpm > low && zone.upperBoundBpm < high {
            let position = (zone.upperBoundBpm - low) / (high - low)
            stops.append(.init(color: color(zone.upperBoundBpm), location: position))
        }
        stops.append(.init(color: color(high), location: 1))
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }

    private var preview_chart: some View {
        let baseline = preview_baseline
        let chartSegments = segments
        return Chart {
            ForEach(chartSegments) { segment in
                ForEach(segment.points) { point in
                    if let x = MetricChartSeries.x_value(point, axis: axis) {
                        if segment.points.count == 1 {
                            PointMark(x: .value("Position", x), y: .value("Valeur", point.value))
                                .foregroundStyle(metric.tint)
                        } else {
                            if metric != .heart {
                                AreaMark(
                                    x: .value("Position", x),
                                    yStart: .value("Valeur", baseline),
                                    yEnd: .value("Valeur", point.value),
                                    series: .value("Zone", segment.id)
                                )
                                .foregroundStyle(metric.tint.opacity(0.08))
                            }
                            LineMark(x: .value("Position", x), y: .value("Valeur", point.value),
                                     series: .value("Segment", segment.id))
                                .foregroundStyle(metric == .heart ? AnyShapeStyle(heart_gradient) : AnyShapeStyle(metric.tint))
                                .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        }
                    }
                }
            }
            if let selected, let x = MetricChartSeries.x_value(selected, axis: axis) {
                RuleMark(x: .value("Sélection", x)).foregroundStyle(IWTheme.textSecondary)
                PointMark(x: .value("Position", x), y: .value("Valeur", selected.value)).foregroundStyle(metric.tint)
            }
        }
        .chartForegroundStyleScale(range: [metric.tint])
        .chartLegend(.hidden)
        .chartXScale(domain: 0...max(0.01, total))
        .chartYScale(domain: .automatic(includesZero: false, reversed: metric == .pace))
        .chartXAxis {
            AxisMarks(values: WorkoutChartTicks.values(total: total, distance: axis == .distance)) { value in
                if let x = value.as(Double.self) {
                    let anchor: UnitPoint = x == 0 ? .topLeading : (x == total ? .topTrailing : .top)
                    AxisValueLabel(anchor: anchor) {
                        Text(axis == .distance ? Formatters.number_string(x, decimals: x.rounded() == x ? 0 : 1) + " km" : Formatters.duration_string(seconds: x))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(IWTheme.separator)
                AxisValueLabel {
                    if let raw = value.as(Double.self) {
                        Text(format(raw)).font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
        }
        .paged_metric_chart($selection, isScrubbing: $isScrubbing) { x in
            guard let point = MetricChartSeries.display_point(x, segments: segments, axis: axis,
                singletonTolerance: total * 0.02) else { return nil }
            return MetricChartSeries.x_value(point, axis: axis)
        }
        .frame(height: chartHeight)
        .accessibilityIdentifier("preview-chart-\(metric.rawValue)")
    }
}

private struct WorkoutSplitsPreview: View {
    let splits: [SessionSplit]
    let unitSystem: UnitSystem
    let open: () -> Void
    @State private var selectedIndex: Double?

    private var full: [SessionSplit] {
        splits.filter { $0.kind == .kilometer && ($0.paceSecPerKm ?? 0) > 0 }
    }
    private var median: Double { RunningMath.median(full.compactMap(\.paceSecPerKm)) ?? 0 }
    private var powerRange: ClosedRange<Double>? {
        let values = full.compactMap(\.avgPowerW).filter { $0.isFinite && $0 > 0 }
        guard let low = values.min(), let high = values.max(), high > low else { return nil }
        return low...high
    }
    private var deviationRange: ClosedRange<Double> {
        let values = full.compactMap(\.paceSecPerKm).map { median - $0 } + [0]
        let extent = max(5, values.map(abs).max() ?? 5)
        return (-extent)...extent
    }
    private func power_y(_ value: Double, range: ClosedRange<Double>) -> Double {
        let y = deviationRange
        return y.lowerBound + (value - range.lowerBound) / (range.upperBound - range.lowerBound) * (y.upperBound - y.lowerBound)
    }
    private var selected: SessionSplit? {
        guard let selectedIndex else { return nil }
        return full.min { abs(Double($0.index) - selectedIndex) < abs(Double($1.index) - selectedIndex) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                Label("Splits de 1 km", systemImage: "chart.bar.xaxis")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricPace)
            }.buttonStyle(.plain)
            if !full.isEmpty {
                HStack {
                    Text("Médiane  \(Formatters.pace_string(sec_per_km: median, unitSystem: unitSystem))")
                    Spacer()
                    Text("Meilleur  \(Formatters.pace_string(sec_per_km: full.compactMap(\.paceSecPerKm).min(), unitSystem: unitSystem))")
                }.font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                Chart {
                    ForEach(full) { split in
                        if let pace = split.paceSecPerKm {
                            BarMark(x: .value("Km", Double(split.index)), y: .value("Écart à la médiane", median - pace))
                                .foregroundStyle(pace < median ? IWTheme.metricDistance : IWTheme.metricPace)
                        }
                    }
                    if let range = powerRange {
                        ForEach(full) { split in
                            if let power = split.avgPowerW, power > 0 {
                                LineMark(x: .value("Km", Double(split.index)), y: .value("Puissance comparée", power_y(power, range: range)), series: .value("Série", "Puissance"))
                                    .foregroundStyle(IWTheme.metricPower)
                                PointMark(x: .value("Km", Double(split.index)), y: .value("Puissance comparée", power_y(power, range: range)))
                                    .foregroundStyle(IWTheme.metricPower)
                            }
                        }
                    }
                    if let selected {
                        RuleMark(x: .value("Km", Double(selected.index))).foregroundStyle(IWTheme.textSecondary.opacity(0.6))
                    }
                }
                .chartXScale(domain: 0.5...(Double(full.count) + 0.5))
                .chartYScale(domain: deviationRange)
                .chartXAxis {
                    AxisMarks(values: full.map { Double($0.index) }) { value in
                        AxisValueLabel { if let x = value.as(Double.self) { Text("\(Int(x))") } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let y = value.as(Double.self) {
                                Text(Formatters.pace_string(sec_per_km: median - y, unitSystem: unitSystem))
                            }
                        }
                    }
                    if let range = powerRange {
                        AxisMarks(position: .trailing, values: [deviationRange.lowerBound, 0, deviationRange.upperBound]) { value in
                            AxisValueLabel {
                                if let y = value.as(Double.self) {
                                    let fraction = (y - deviationRange.lowerBound) / (deviationRange.upperBound - deviationRange.lowerBound)
                                    Text(Formatters.number_string(range.lowerBound + fraction * (range.upperBound - range.lowerBound), decimals: 0) + " W")
                                }
                            }
                        }
                    }
                }
                .selectable_metric_chart($selectedIndex) { x in
                    full.min { abs(Double($0.index) - x) < abs(Double($1.index) - x) }.map { Double($0.index) }
                }
                .frame(height: 165)
                if powerRange != nil {
                    Label("Comparaison de puissance", systemImage: "bolt.fill")
                        .font(.caption).foregroundStyle(IWTheme.metricPower)
                }
                if let selected {
                    Text("Km \(selected.index) · \(Formatters.pace_string(sec_per_km: selected.paceSecPerKm, unitSystem: unitSystem)) · \(selected.avgPowerW.map { Formatters.number_string($0, decimals: 0) + " W" } ?? "—")")
                        .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                }
            } else {
                Text("Splits indisponibles").font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}
