import SwiftUI
import Charts
import MapKit
import CoreLocation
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
    @State private var analysisReady = false
    @State private var chartData: SessionChartData?
    @State private var previewSeries: [WorkoutPreviewMetric: [MetricChartSegment]] = [:]
    @State private var requestedWeather = false
    @State private var cachedSpeedStats: ChartSeriesStats?
    @State private var postWorkoutHeartRate: [MetricSample] = []
    @State private var flatEquivalentMeters: Double?
    @State private var openedDemoMetric = false
    @State private var exportURL: URL?
    @State private var showShareSheet = false
    @State private var showStrava = false
    @State private var showStory = false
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
                if chartData != nil && !analysisReady {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Les mesures sont affichées · analyse complémentaire en cours")
                            .font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }
                    .padding(.horizontal, 4)
                }
                if let analysis {
                    HealthStyleSessionOverview(
                        session: session, analysis: analysis, data: chart_data, previewSeries: previewSeries, speedStats: cachedSpeedStats,
                        unitSystem: model.settings.unitSystem, postWorkoutHeartRate: postWorkoutHeartRate,
                        flatEquivalentMeters: flatEquivalentMeters,
                        trackColorMode: $trackColorMode
                    ) { filter, anchor in
                        detailRoute = SessionMetricRoute(filter: filter, anchor: anchor)
                    }
                } else {
                    SessionPreparingOverview(session: session, unitSystem: model.settings.unitSystem,
                                             hasPreparedCharts: chartData != nil)
                }
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
            .navigationDestination(item: $detailRoute) { route in
                if let analysis, analysisReady {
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
                    await load_analysis()
                    if readOnly && !LaunchArguments.is_demo_mode { refresh_recovery_task() }
                }
                if !LaunchArguments.is_demo_mode {
                    postWorkoutHeartRate = await model.post_workout_heart_rate(for: session, readOnly: readOnly)
                } else {
                    postWorkoutHeartRate = (0...24).map { index in
                        MetricSample(timestamp: session.endDate.addingTimeInterval(Double(index) * 5),
                                     value: 95 + 73 * exp(-Double(index) / 7))
                    }
                    if !openedDemoMetric, let metric = LaunchArguments.demo_metric() {
                        let routes: [String: SessionMetricRoute] = [
                            "dynamics": .init(filter: .biomechanics, anchor: "card-biomecanique"),
                            "heart": .init(filter: .cardio, anchor: "card-fc"),
                            "energy": .init(filter: .summary, anchor: "card-energie"),
                            "zones": .init(filter: .cardio, anchor: "card-zones")
                        ]
                        if let route = routes[metric] {
                            openedDemoMetric = true
                            detailRoute = route
                        }
                    }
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
            .sheet(isPresented: $showStrava) {
                StravaExportSheet(session: session)
            }
            .sheet(isPresented: $showStory) {
                InstagramStoryExportView(session: session)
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

    private func load_analysis() async {
        let source = session
        // Les métriques enregistrées sont prêtes immédiatement; afficher le
        // résumé et les graphiques de base pendant que l’analyse dérivée tourne.
        let initialData = await Task.detached(priority: .userInitiated) {
            SessionChartData.build(session: source, analysis: nil)
        }.value
        guard !Task.isCancelled else { return }
        chartData = initialData
        // Publie tout de suite la vue complète avec les métriques directement
        // enregistrées. Les résultats dérivés remplaceront ces valeurs neutres.
        analysis = SessionAnalysis(sessionId: source.id)
        await Task.yield()
        let computed = await model.analysis_for_display(for: source, readOnly: readOnly)
        let prepared = await Task.detached(priority: .userInitiated) {
            let data = SessionChartData.build(session: source, analysis: computed)
            let series = WorkoutPreviewMetric.prepare(session: source, data: data)
            let speed = PaceSpeedSeries.resolve(session: source, metric: .speed,
                kmLookup: KMLookup(series: data.distanceSeries), sessionStart: source.startDate).stats
            let flat = TrackSeries.grade_adjusted_pace_sec_per_km(from: source.gpsPoints)
                .flatMap { $0 > 0 ? source.activeDuration / $0 * 1000 : nil }
            return (data, series, speed, flat)
        }.value
        guard !Task.isCancelled else { return }
        let (data, series, speed, flat) = prepared
        chartData = data
        previewSeries = series
        cachedSpeedStats = speed
        flatEquivalentMeters = flat
        analysis = computed
        analysisReady = true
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
            Button {
                showStrava = true
            } label: {
                StravaMark().frame(width: 20, height: 20)
                    .accessibilityLabel("Exporter vers Strava")
            }
            .help("Exporter vers Strava")
            Button { showStory = true } label: {
                Image(systemName: "camera.viewfinder")
                    .accessibilityLabel("Exporter en story Instagram")
            }
            .help("Exporter en story Instagram")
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

/// Premier rendu rapide du détail; les sections calculées remplacent ce résumé
/// dès que le sidecar d’analyse est prêt.
private struct SessionPreparingOverview: View {
    let session: RunningSession
    let unitSystem: UnitSystem
    let hasPreparedCharts: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
            SectionCard(title: "Résumé", systemImage: "figure.run", tint: IWTheme.accent) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: IWTheme.cardSpacing) {
                    quick_metric("Distance", distance_value, "map", IWTheme.metricDistance)
                    quick_metric("Durée", Formatters.duration_string(seconds: session.activeDuration), "timer", IWTheme.accent)
                    quick_metric("Allure", Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: unitSystem), "speedometer", IWTheme.metricPace)
                    quick_metric("Fréquence cardiaque", bpm_value(session.avgHeartRate), "heart.fill", IWTheme.metricHeartRate)
                    quick_metric("Puissance", watts_value(session.avgPower), "bolt.fill", IWTheme.metricPower)
                    quick_metric("Cadence", cadence_value, "metronome", IWTheme.metricCadence)
                }
            }
            SectionCard(title: hasPreparedCharts ? "Analyse en cours" : "Préparation des données", systemImage: "chart.xyaxis.line", tint: IWTheme.metricPower) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(hasPreparedCharts ? "Les mesures brutes sont chargées; calcul des splits, tendances et récupération…" : "Chargement des séries de la séance…")
                        .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }
    }

    private var distance_value: String {
        unitSystem == .imperial ? Formatters.distance_string_imperial(meters: session.distanceMeters) : Formatters.distance_string(meters: session.distanceMeters)
    }

    private var cadence_value: String {
        session.avgCadence.map { Formatters.number_string($0, decimals: 0) + " pas/min" } ?? "—"
    }

    private func bpm_value(_ value: Double?) -> String {
        value.map { Formatters.number_string($0, decimals: 0) + " bpm" } ?? "—"
    }

    private func watts_value(_ value: Double?) -> String {
        value.map { Formatters.number_string($0, decimals: 0) + " W" } ?? "—"
    }

    private func quick_metric(_ title: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            Text(value).font(IWTheme.cardValue()).monospacedDigit().foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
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
                             activityTypeName: session.activityTypeName, windFromDegrees: session.weather.sorted { $0.observedAt < $1.observedAt }.compactMap(\.windFromDegrees).first)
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

    private var isWalking: Bool {
        let name = session.activityTypeName.lowercased()
        return name.contains("marche") || name.contains("walk")
    }

    var body: some View {
        if detail_filter_visible(.performance, filter: filter) {
            PerformanceSection(session: session, analysis: analysis, unitSystem: unitSystem)
                .id("card-performance")
            .accessibilityIdentifier("card-performance")
            CadenceCard(session: session, data: chartData, analysis: analysis, axis: $cadenceAxis, cursorX: $cursorX)
                .id("card-cadence")
            .accessibilityIdentifier("card-cadence")
            if !isWalking || session.powerSamples.contains(where: { $0.value.isFinite && $0.value > 0 }) {
                PowerCard(session: session, data: chartData, axis: $powerAxis, cursorX: $cursorX)
                    .id("card-puissance")
                    .accessibilityIdentifier("card-puissance")
            }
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
    @State private var placeTitle: String?
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let previewSeries: [WorkoutPreviewMetric: [MetricChartSegment]]
    let speedStats: ChartSeriesStats?
    let unitSystem: UnitSystem
    let postWorkoutHeartRate: [MetricSample]
    let flatEquivalentMeters: Double?
    @Binding var trackColorMode: TrackColorMode
    let open: (DetailFilter, String?) -> Void

    private func number(_ value: Double?, _ unit: String, _ decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "—" }
        return "\(Formatters.number_string(value, decimals: decimals)) \(unit)"
    }

    @ViewBuilder private func group(_ title: String, icon: String, color: Color, filter: DetailFilter,
                       anchor: String?, rows: [(String, String)]) -> some View {
        if let anchor {
            Button { open(filter, anchor) } label: {
                groupContent(title, icon: icon, color: color, rows: rows, hasDetail: true)
            }
            .buttonStyle(IWCardPressStyle())
            .accessibilityIdentifier("overview-\(anchor)")
        } else {
            groupContent(title, icon: icon, color: color, rows: rows, hasDetail: false)
        }
    }

    private func groupContent(_ title: String, icon: String, color: Color,
                              rows: [(String, String)], hasDetail: Bool) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(title, systemImage: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                    Spacer()
                    if hasDetail {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IWTheme.textSecondary)
                    }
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
            if let title = placeTitle ?? name {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            } else {
                Text(session.activityTypeName).font(.title2.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            }
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                Text(Formatters.distance_string(meters: session.distanceMeters))
                    .font(.title2.bold().monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                Spacer()
                HStack(spacing: 6) {
                    if let effortZone {
                        Label("Z\(effortZone.index) · \(effortZone.name)", systemImage: "heart.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(IWTheme.metricHeartRate)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(IWTheme.metricHeartRate.opacity(0.1), in: Capsule())
                        .accessibilityLabel("Zone de fréquence cardiaque moyenne : \(effortZone.name)")
                    }
                    if let vo2 = session.vo2maxAtDate?.valueMlPerKgMin {
                        Label("VO₂ \(Formatters.number_string(vo2, decimals: 1))", systemImage: "lungs.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(.teal)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.teal.opacity(0.1), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func workout_date(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var zoneColors: [Color] { IWTheme.zoneColors }
    private var zones: [HeartRateZone] { session.heartRateZones.zones.sorted { $0.index > $1.index } }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            workout_header
            VStack(spacing: 10) {
                if session.gpsPoints.count >= 2 {
                    RoutePreview(points: session.gpsPoints, splits: analysis.kilometerSplits, colorMode: $trackColorMode,
                                 activityTypeName: session.activityTypeName, windFromDegrees: session.weather.sorted { $0.observedAt < $1.observedAt }.compactMap(\.windFromDegrees).first,
                                 compact: true)
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                }
                WorkoutPreviewCarousel(session: session, analysis: analysis, data: data, series: previewSeries, unitSystem: unitSystem) { filter, anchor in
                    open(filter, anchor)
                }
            }
            .padding(.vertical, 4)
            .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            effort_profile
            if let trimp = analysis.trimp, trimp.totalTrimp > 0 {
                TrainingFocusPanel(report: trimp).padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            if !session.heartRateSamples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Profil de fréquence cardiaque").font(.subheadline.weight(.semibold))
                    HeartRateDensityPlot(samples: session.heartRateSamples, zones: session.heartRateZones)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            group("Temps", icon: "clock", color: IWTheme.accent, filter: .summary, anchor: "card-temps", rows: [
                ("Départ", session.startDate.formatted(date: .omitted, time: .shortened)),
                ("Arrivée", session.endDate.formatted(date: .omitted, time: .shortened)),
                ("Temps actif", Formatters.duration_string(seconds: session.activeDuration)),
                ("Temps total", Formatters.duration_string(seconds: session.totalDuration))
            ])
            group("Distance", icon: "point.topleft.down.to.point.bottomright.curvepath", color: IWTheme.metricDistance,
                  filter: .summary, anchor: nil, rows: [
                    ("Distance", Formatters.distance_string(meters: session.distanceMeters)),
                    ("Équivalent plat", flatEquivalent)
                  ])
            group("Vitesse", icon: "speedometer", color: IWTheme.metricPace, filter: .performance,
                  anchor: "card-vitesse", rows: [
                    ("Vitesse minimale", Formatters.speed_string(kmh: speedStats?.min, unitSystem: unitSystem)),
                    ("Vitesse moyenne", Formatters.speed_string(kmh: speedStats?.mean ?? session.avgSpeedKmh, unitSystem: unitSystem)),
                    ("Vitesse maximale", Formatters.speed_string(kmh: speedStats?.max ?? session.maxSpeedKmh, unitSystem: unitSystem))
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
                    ("Longueur des foulées", number(data.strideLengthStats.map { $0.mean * 100 }, "cm", 0)),
                    ("Oscillation verticale", number(data.verticalOscillationCmStats?.mean, "cm", 1)),
                    ("Contact au sol", number(data.groundContactMsStats?.mean, "ms")),
                    ("Temps de vol estimé", number(flightTimeMs, "ms", 1)),
                    ("Rapport vertical estimé", number(verticalRatio, "%", 1)),
                    ("Ratio de vol estimé", number(flightRatio, "%", 1))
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
                    ("FC minimale", number(session.minHeartRate ?? data.heartRateStats?.min, "bpm")),
                    ("FC moyenne", number(session.avgHeartRate, "bpm")),
                    ("FC maximale", number(session.maxHeartRate, "bpm")),
                    ("VO₂ max", number(session.vo2maxAtDate?.valueMlPerKgMin, "mL/(kg·min)", 1))
                  ])
            if !postWorkoutHeartRate.isEmpty {
                recoveryHeartCard
            }
            zone_overview
            group("Énergie", icon: "flame.fill", color: IWTheme.metricPace, filter: .summary,
                  anchor: "card-energie", rows: [
                    ("Énergie active", number(session.activeEnergyKcal, "kcal")),
                    ("Énergie totale", number(session.totalEnergyKcal, "kcal")),
                    ("Par kilomètre", number(energy_per_km, "kcal/km", 1)),
                    ("Par minute", number(session.activeEnergyKcal.flatMap { session.activeDuration > 0 ? $0 * 60 / session.activeDuration : nil }, "kcal/min", 1))
                  ])
            if let intervals = session.activeEnergyIntervals, !intervals.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Énergie en activité").font(.subheadline.weight(.semibold))
                    EnergyHistoryPlot(intervals: intervals.sorted { $0.start < $1.start },
                                      start: session.startDate, end: session.endDate, cumulative: false)
                    Text("Énergie en activité cumulée").font(.subheadline.weight(.semibold))
                    Text(number(session.activeEnergyKcal, "kcal")).font(.title3.bold()).foregroundStyle(.red)
                    EnergyHistoryPlot(intervals: intervals.sorted { $0.start < $1.start },
                                      start: session.startDate, end: session.endDate, cumulative: true)
                }
                .padding(16).background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            group("Charge d’entraînement", icon: "chart.bar.xaxis", color: IWTheme.metricHeartRate,
                  filter: .cardio, anchor: "card-charge", rows: [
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
        .task(id: session.id) { await resolve_place() }
    }

    @MainActor private func resolve_place() async {
        let key = "workout-place-" + session.id.uuidString
        if let cached = UserDefaults.standard.string(forKey: key) {
            placeTitle = cached
            return
        }
        let valid = session.gpsPoints.filter(\.hasValidCoordinate)
        guard let first = valid.first, let last = valid.last else { return }
        let geocoder = CLGeocoder()
        func locality(_ point: GPSSample) async -> String? {
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            return (try? await geocoder.reverseGeocodeLocation(location))?.first?.locality
        }
        guard let origin = await locality(first) else { return }
        let destination: String?
        if abs(first.latitude - last.latitude) + abs(first.longitude - last.longitude) > 0.002 {
            destination = await locality(last)
        } else {
            destination = nil
        }
        let title = destination.flatMap { $0 != origin ? origin + " / " + $0 : nil } ?? origin
        placeTitle = title
        UserDefaults.standard.set(title, forKey: key)
    }

    private var effort_profile: some View {
        let current = profile_values(session, elevation: analysis.elevation?.positiveElevationAvailable == true ? analysis.elevation?.positiveElevationM : nil)
        let history = model.sessions.filter { $0.id != session.id }.map { profile_values($0, elevation: $0.hkElevationAscendedMeters) }
        let averages = (0..<6).map { index in RunningMath.mean(history.compactMap { $0[index] }) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Profil de l’effort").font(.subheadline.weight(.semibold)).foregroundStyle(.teal)
            EffortRadarPlot(values: current, averages: averages)
            if current.contains(where: { $0 == nil }) {
                Text("Les axes sans mesure restent vides.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func profile_values(_ item: RunningSession, elevation: Double?) -> [Double?] {
        [item.avgSpeedKmh, item.avgPower, item.avgHeartRate, elevation, item.distanceMeters / 1000, item.activeDuration / 60]
    }

    private var flightTimeMs: Double? {
        guard let cadence = session.avgCadence, cadence > 0,
              let contact = data.groundContactMsStats?.mean else { return nil }
        let value = 60_000 / cadence - contact
        return value >= 0 ? value : nil
    }

    private var flatEquivalent: String {
        guard let flatEquivalentMeters else { return "—" }
        return Formatters.distance_string(meters: flatEquivalentMeters)
    }

    private var recoveryHeartCard: some View {
        let samples = postWorkoutHeartRate
        let end = session.endDate
        let baseline = session.endHeartRate ?? session.heartRateSamples.last?.value
        func delta(at seconds: Double) -> Double? {
            guard let baseline, let nearest = samples.min(by: {
                abs($0.timestamp.timeIntervalSince(end) - seconds) < abs($1.timestamp.timeIntervalSince(end) - seconds)
            }), abs(nearest.timestamp.timeIntervalSince(end) - seconds) <= 15 else { return nil }
            return nearest.value - baseline
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Fréquence cardiaque après exercice").font(.subheadline.weight(.semibold)).foregroundStyle(.red)
            DetailRow(title: "Fin de l’exercice", value: number(baseline, "bpm"))
            DetailRow(title: "Après 1 min", value: number(delta(at: 60), "bpm"))
            DetailRow(title: "Après 2 min", value: number(delta(at: 120), "bpm"))
            Chart(samples, id: \.timestamp) { sample in
                PointMark(x: .value("Temps", sample.timestamp.timeIntervalSince(end)),
                          y: .value("FC", sample.value))
                    .foregroundStyle(.red).symbolSize(16)
            }
            .chartXScale(domain: 0...120)
            .chartXAxis {
                AxisMarks(values: [0.0, 60.0, 120.0]) { value in
                    AxisValueLabel { if let seconds = value.as(Double.self) { Text("+\(Int(seconds / 60)) min") } }
                    AxisGridLine()
                }
            }
            .chartYAxis(.hidden).frame(height: 130)
        }
        .padding(16).background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
    private var verticalRatio: Double? {
        guard let oscillation = data.verticalOscillationCmStats?.mean,
              let length = data.strideLengthStats?.mean, length > 0 else { return nil }
        return oscillation / (length * 100) * 100
    }
    private var flightRatio: Double? {
        guard let flightTimeMs, let cadence = session.avgCadence, cadence > 0 else { return nil }
        return flightTimeMs / (60_000 / cadence) * 100
    }

    private var weather_preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open(.weather, nil) } label: {
                Label("Météo", systemImage: "cloud.sun")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IWTheme.accent)
            }.buttonStyle(.plain)
            if let weather = session.weather.last {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: weather.symbolName)
                        .font(.title2).symbolRenderingMode(.multicolor)
                    Text("Observation").font(.subheadline.weight(.medium))
                    Spacer()
                    Text(weather.observedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                }
                HStack(alignment: .top, spacing: 16) {
                    weather_tile("Ressenti", icon: "thermometer", value: number(weather.apparentTemperatureCelsius, "°C"))
                    weather_tile("Rafales", icon: "wind.circle", value: weather.windGustMs.map { number($0 * 3.6, "km/h") })
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 12) {
                    weather_tile("Température", icon: "thermometer", value: number(weather.temperatureCelsius, "°C"))
                    weather_tile("Humidité", icon: "humidity", value: weather.humidity.map { number($0 * 100, "%") })
                    weather_tile("Vent", icon: "wind", value: weather.windSpeedMs.map { number($0 * 3.6, "km/h") })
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
            open(.performance, "card-splits")
        }
    }

    private var zone_overview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open(.cardio, "card-zones") } label: {
                Label("Zones de fréquence cardiaque", systemImage: "heart.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IWTheme.metricHeartRate)
            }.buttonStyle(.plain)
            if zones.contains(where: { (session.zoneSeconds[$0.index] ?? 0) > 0 }) {
                Chart(zones.filter { (session.zoneSeconds[$0.index] ?? 0) > 0 }, id: \.index) { zone in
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
                        HStack(alignment: .top) {
                            Text("Z\(zone.index) · \(zone.name)").foregroundStyle(color)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Formatters.number_string(fraction * 100, decimals: 0) + " %")
                                    .fontWeight(.semibold)
                                Text(Formatters.duration_string(seconds: seconds))
                            }.monospacedDigit()
                        }.font(.caption)
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.18))
                                Capsule().fill(color).frame(width: proxy.size.width * fraction)
                            }
                        }.frame(height: 4)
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
                    } else if route.filter == .summary || route.filter == .all {
                        SummaryCard(session: session, unitSystem: unitSystem, analysis: analysis)
                            .id("card-summary")
                            .accessibilityIdentifier("card-summary")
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

/// Pages d’analyse dédiées à chaque métrique.
private struct RunningMetricDetail: View {
    enum Kind: String {
        case pace = "Allure", speed = "Vitesse", power = "Puissance", heart = "Rythme cardiaque"
        case elevation = "Dénivelé", dynamics = "Dynamiques de course à pied"
        case splits = "Intermédiaires", energy = "Énergie", load = "Charge d’entraînement"

        init?(anchor: String?) {
            switch anchor {
            case "card-allure": self = .pace
            case "card-vitesse": self = .speed
            case "card-puissance": self = .power
            case "card-fc": self = .heart
            case "card-altimetrie": self = .elevation
            case "card-biomecanique": self = .dynamics
            case "card-splits": self = .splits
            case "card-energie": self = .energy
            case "card-charge": self = .load
            default: return nil
            }
        }

        var navigationTitle: String {
            switch self {
            case .pace, .speed: return "Analyse de la vitesse"
            case .power: return "Analyse de puissance"
            case .heart: return "Analyse de la fréquence cardiaque"
            case .elevation: return "Analyse du profil d’élévation"
            default: return rawValue
            }
        }
        var color: Color {
            switch self {
            case .pace, .speed: return .blue
            case .power: return .purple
            case .heart, .energy, .load: return .red
            case .elevation: return .green
            case .dynamics: return .orange
            case .splits: return .blue
            }
        }
    }

    @Environment(PhoneAppModel.self) private var model
    @State private var loadPeriod = "30J"
    @State private var loadPoints: [TrainingLoadPoint] = []
    @State private var selectedLoad: Date?
    @State private var powerBins: [PowerProfile.Bin] = []
    @State private var selectedPowerBin: Double?
    @State private var powerEfforts: [PowerProfile.Effort] = []
    @State private var points: [MetricChartPoint] = []
    @State private var plotSegments: [MetricChartSegment] = []
    @State private var plotElevation: [MetricChartPoint] = []
    let kind: Kind
    let session: RunningSession
    let analysis: SessionAnalysis
    let data: SessionChartData
    let unitSystem: UnitSystem
    @State private var axis: MetricChartAxis = .distance
    @State private var cursor: Double?
    @State private var comparison = "Puissance"

    private var pauses: [ClosedRange<Double>] {
        session.pauses.compactMap {
            let start = max(0, $0.start.timeIntervalSince(session.startDate))
            let end = min(session.totalDuration, $0.end.timeIntervalSince(session.startDate))
            return end > start ? start...end : nil
        }
    }
    private var lookup: KMLookup { KMLookup(series: data.distanceSeries) }
    private func mapped(_ points: [ChartSeriesPoint], factor: Double = 1) -> [MetricChartPoint] {
        let lookup = self.lookup
        return MetricChartSeries.prepare(points.map {
            ChartSeriesPoint(id: $0.id, timestamp: $0.timestamp, km: lookup.km(at: $0.timestamp), value: $0.value * factor)
        }, sessionStart: session.startDate)
    }
    private var sourcePoints: [MetricChartPoint] {
        switch kind {
        case .pace, .speed:
            return PaceSpeedSeries.resolve(session: session, metric: kind == .pace ? .pace : .speed,
                                           kmLookup: lookup, sessionStart: session.startDate).points
        case .power: return mapped(data.powerPoints)
        case .heart: return mapped(data.heartRatePoints)
        case .elevation: return mapped(data.elevationPoints)
        default: return []
        }
    }
    private var average: Double? {
        switch kind {
        case .pace: return session.avgPaceSecPerKm
        case .speed: return session.avgSpeedKmh
        case .power: return session.avgPower ?? data.powerStats?.mean
        case .heart: return session.avgHeartRate ?? data.heartRateStats?.mean
        default: return nil
        }
    }
    private var maximum: Double? {
        switch kind {
        case .pace: return data.paceStats?.min
        case .speed: return session.maxSpeedKmh ?? points.map(\.value).max()
        case .power: return session.maxPower ?? data.powerStats?.max
        case .heart: return session.maxHeartRate ?? data.heartRateStats?.max
        case .elevation: return analysis.elevation?.maxElevationM
        default: return nil
        }
    }
    private func number(_ value: Double?, _ unit: String, _ decimals: Int = 0) -> String {
        guard let value else { return "—" }
        return Formatters.number_string(value, decimals: decimals) + " " + unit
    }
    private func formatted(_ value: Double?) -> String {
        switch kind {
        case .pace: return Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem)
        case .speed: return Formatters.speed_string(kmh: value, unitSystem: unitSystem)
        case .power: return number(value, "W")
        case .heart: return number(value, "bpm")
        case .elevation: return number(value, "m")
        default: return "—"
        }
    }
    private var style: HealthFitPlotStyle {
        switch kind {
        case .pace: .pace
        case .speed: .speed
        case .power: .power
        case .heart: .heart
        default: .elevation
        }
    }
    private var selected: MetricChartPoint? {
        guard let cursor else { return nil }
        return MetricChartSeries.display_point(cursor, segments: plotSegments,
                                               axis: axis, singletonTolerance: (axis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds) * 0.02)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch kind {
                case .pace, .speed, .power, .heart, .elevation:
                    primaryPlot
                    if kind == .pace || kind == .speed { halves }
                    if kind == .power { powerAnalysis }
                    if kind == .heart { heartAnalysis }
                    if kind == .elevation { elevationAnalysis }
                case .dynamics: dynamics
                case .splits: splits
                case .energy: energy
                case .load: load
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 12)
        }
        .screen_background()
        .navigationTitle(kind.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if kind == .pace || kind == .speed || kind == .heart || kind == .energy {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: kind.rawValue + " · " + formatted(average)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Partager l’analyse")
                }
            }
        }
        .onAppear { if !data.hasDistanceSamples { axis = .time } }
        .task(id: axis) {
            let prepared = sourcePoints
            points = prepared
            plotSegments = MetricChartSeries.segments(prepared, axis: axis, pauses: pauses)
            plotElevation = kind == .elevation ? [] : mapped(data.elevationPoints)
        }
        .task {
            guard kind == .power else { return }
            let source = session
            let profile = await Task.detached(priority: .userInitiated) {
                let bins = PowerProfile.distribution(source.powerSamples, start: source.startDate, end: source.endDate, pauses: source.pauses)
                let efforts = PowerProfile.best_efforts(source.powerSamples, start: source.startDate, end: source.endDate,
                                                       pauses: source.pauses, durations: [1, 15, 60, 300, 600, 1200, 1800, 2700])
                return (bins, efforts)
            }.value
            if !Task.isCancelled {
                powerBins = profile.0
                powerEfforts = profile.1
            }
        }
    }

    private var primaryPlot: some View {
        HealthFitPanel {
            HStack {
                Text(kind.rawValue).font(.headline)
                Spacer()
                Menu {
                    Button { axis = .time; cursor = nil } label: {
                        Label("Sur le temps", systemImage: axis == .time ? "checkmark" : "clock")
                    }
                    Button { axis = .distance; cursor = nil } label: {
                        Label("Sur la distance", systemImage: axis == .distance ? "checkmark" : "ruler")
                    }.disabled(!data.hasDistanceSamples)
                } label: {
                    Image(systemName: axis == .distance ? "ruler" : "clock").foregroundStyle(.blue)
                }
            }
            HStack {
                if kind == .elevation {
                    stat("Dénivelé positif", analysis.elevation?.positiveElevationAvailable == true ? number(analysis.elevation?.positiveElevationM, "m") : "—")
                } else {
                    stat("Moyenne", formatted(average))
                }
                stat(kind == .pace ? "Meilleur" : "Maximum", formatted(maximum))
            }
            if points.isEmpty {
                UnavailableNote(message: "Série non disponible pour cette séance.", systemImage: "chart.xyaxis.line")
            } else {
                HealthFitPlot(segments: plotSegments,
                              axis: axis, total: axis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds,
                              style: style, tint: kind.color, average: average,
                              elevation: plotElevation,
                              selection: $cursor, height: 245)
                    .accessibilityIdentifier("detail-metric-chart")
                ChartSelectionReadout(value: selected.map { formatted($0.value) }, tint: kind.color, identifier: "metric-selection-value")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            if let space = value.lastIndex(of: " "), space != value.startIndex {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(value[..<space])).font(.headline.monospacedDigit()).foregroundStyle(kind.color)
                    Text(String(value[value.index(after: space)...])).font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Text(value).font(.headline.monospacedDigit()).foregroundStyle(kind.color)
            }
            Text(title).font(.caption).foregroundStyle(.primary)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var halves: some View {
        if let h = RunningMath.distance_halves(session: session, samples: data.distanceSeries) {
            let km = h.halfDistanceM / 1000
            let first = kind == .pace ? h.firstSeconds / km : km * 3600 / h.firstSeconds
            let second = kind == .pace ? h.secondSeconds / km : km * 3600 / h.secondSeconds
            let change = (km * 3600 / h.secondSeconds / (km * 3600 / h.firstSeconds) - 1) * 100
            HealthFitPanel {
                Text("Split \(change >= 0 ? "négatif" : "positif") · \(number(abs(change), "%", 1))").font(.title3.bold())
                HalfComparisonPlot(first: formatted(first), second: formatted(second), distance: data.totalDistanceKm,
                                   firstFaster: change < 0)
                Text(change >= 0 ? "La vitesse était plus rapide pendant la seconde moitié de l’entraînement." : "La vitesse était plus rapide pendant la première moitié de l’entraînement.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var powerAnalysis: some View {
        Group {
            let bins = powerBins
            if !bins.isEmpty {
                HealthFitPanel {
                    Text("Distribution de la puissance").font(.title3.bold())
                    Chart {
                        ForEach(bins) { bin in
                            BarMark(x: .value("Puissance", bin.watts), y: .value("Durée", bin.seconds / 60), width: .fixed(7))
                                .foregroundStyle(bin.watts == selectedPowerBin ? Color.pink : Color.purple)
                        }
                        if let selectedPowerBin {
                            RuleMark(x: .value("Sélection", selectedPowerBin))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .chartYAxisLabel("min").chartXAxisLabel("W").frame(height: 180)
                    .selectable_metric_chart(Binding(get: { selectedPowerBin }, set: { selectedPowerBin = $0 })) { x in
                        bins.min { abs($0.watts - x) < abs($1.watts - x) }?.watts
                    }
                    ChartSelectionReadout(value: bins.first(where: { $0.watts == selectedPowerBin }).map {
                        number($0.watts, "W") + " · " + Formatters.duration_string(seconds: $0.seconds)
                    }, tint: .purple)
                }
            }
            let efforts = powerEfforts
            if !efforts.isEmpty {
                HealthFitPanel {
                    Text("Courbe de puissance").font(.title3.bold())
                    Chart(efforts) { effort in
                        LineMark(x: .value("Durée", log10(effort.seconds)), y: .value("Puissance", effort.watts))
                            .foregroundStyle(Color.purple)
                    }
                    .chartXAxis {
                        AxisMarks(values: powerAxisTicks(efforts)) { value in
                            AxisValueLabel {
                                if let x = value.as(Double.self) {
                                    let seconds = pow(10, x)
                                    Text(seconds < 60 ? "\(Int(seconds.rounded())) s" : "\(Int((seconds / 60).rounded())) min")
                                }
                            }
                        }
                    }.chartYAxisLabel("W").frame(height: 190)
                }
            }
            if let drift = analysis.drift, drift.usedPower, let percent = drift.decouplingPercent {
                HealthFitPanel {
                    Text("Découplage aérobique").font(.title3.bold())
                    DetailRow(title: "Pw:Hr", value: number(percent, "%", 1))
                    if let p1 = drift.firstHalfPowerW, let p2 = drift.secondHalfPowerW,
                       drift.firstHalfHeartRateBpm > 0, drift.secondHalfHeartRateBpm > 0 {
                        HalfComparisonPlot(first: number(p1 / drift.firstHalfHeartRateBpm, "", 2),
                                           second: number(p2 / drift.secondHalfHeartRateBpm, "", 2),
                                           distance: data.totalDistanceKm, firstFaster: percent >= 0)
                    }
                }
            }
        }
    }

    private func powerAxisTicks(_ efforts: [PowerProfile.Effort]) -> [Double] {
        let positions = efforts.map { log10($0.seconds) }.sorted()
        guard let last = positions.last else { return [] }
        var result = [last]
        for position in positions.dropLast().reversed() where result.last! - position >= 0.55 {
            result.append(position)
        }
        return result.reversed()
    }

    private var heartAnalysis: some View {
        Group {
            if !session.heartRateSamples.isEmpty {
                HealthFitPanel {
                    Text("Profil de fréquence cardiaque").font(.title3.bold())
                    HeartRateDensityPlot(samples: session.heartRateSamples, zones: session.heartRateZones)
                }
            }
            if let trimp = analysis.trimp, trimp.totalTrimp > 0 {
                HealthFitPanel { TrainingFocusPanel(report: trimp) }
            }
            HeartRateZonesCard(session: session, analysis: analysis).padding(.horizontal, 12)
            HealthFitPanel {
                Text("Santé cardiovasculaire").font(.title3.bold())
                DetailRow(title: "VO₂ max", value: number(session.vo2maxAtDate?.valueMlPerKgMin, "mL/kg/min", 1))
            }
            let energyPoints = EnergyHeartPlot.points(intervals: session.activeEnergyIntervals ?? [], heart: session.heartRateSamples)
            if !energyPoints.isEmpty {
                HealthFitPanel {
                    Text("Calories/min vs rythme cardiaque").font(.title3.bold())
                    EnergyHeartPlot(values: energyPoints)
                }
            }
        }
    }

    @ViewBuilder private var elevationAnalysis: some View {
        if let report = analysis.elevation {
            HealthFitPanel {
                Text("Profil d’élévation").font(.title3.bold())
                DetailRow(title: "Dénivelé négatif", value: report.negativeElevationAvailable == true ? number(report.negativeElevationM, "m") : "—")
                DetailRow(title: "Dénivelé net", value: number(report.netElevationM, "m"))
                DetailRow(title: "Altitude départ / arrivée", value: number(report.startElevationM, "m") + " / " + number(report.endElevationM, "m"))
                DetailRow(title: "Plus forte montée", value: number(report.maxUphillSlope.map { $0 * 100 }, "%", 1))
                DetailRow(title: "Montée / descente / plat", value: number(report.uphillDistanceM, "m") + " / " + number(report.downhillDistanceM, "m") + " / " + number(report.flatDistanceM, "m"))
            }
        }
    }

    @ViewBuilder private var dynamics: some View {
        dynamicsPlot("Longueur des foulées", points: mapped(data.strideLengthPoints, factor: 100),
                     stats: data.strideLengthStats.map { ChartSeriesStats(min: $0.min * 100, mean: $0.mean * 100, max: $0.max * 100) }, unit: "cm", color: .indigo)
        dynamicsPlot("Cadence", points: mapped(data.cadencePoints), stats: data.cadenceStats, unit: "pas/min", color: .orange)
        dynamicsPlot("Oscillation verticale", points: mapped(data.verticalOscillationCmPoints), stats: data.verticalOscillationCmStats, unit: "cm", color: .purple)
        dynamicsPlot("Temps de contact avec le sol", points: mapped(data.groundContactMsPoints), stats: data.groundContactMsStats, unit: "ms", color: .cyan)
    }

    private func dynamicsPlot(_ title: String, points: [MetricChartPoint], stats: ChartSeriesStats?, unit: String, color: Color) -> some View {
        HealthFitPanel(rounded: true) {
            Text(title).font(.title3.bold())
            if points.isEmpty {
                Text("Série non disponible.").font(.caption).foregroundStyle(.secondary)
            } else {
                IWMetricChart(tint: color, points: points, stats: stats, axis: .time,
                              xDomain: 0...max(1, data.totalElapsedSeconds),
                              formatValue: { number($0, unit, 1) }, unitLabel: unit,
                              unavailableMessage: "Série non disponible.", pauseIntervals: pauses, pointCloud: true)
            }
        }
    }

    private var splits: some View {
        let rows = analysis.kilometerSplits.filter { $0.kind == .kilometer || $0.kind == .finalPartial }
        return Group {
            HealthFitPanel(rounded: true) {
                HStack {
                    Text("Variation des splits").font(.headline)
                    Spacer()
                    Menu(comparison) {
                        ForEach(["Puissance", "Fréquence cardiaque", "Cadence"], id: \.self) { item in
                            Button(item) { comparison = item }
                        }
                    }.foregroundStyle(.purple)
                }
                SplitVariationPlot(splits: rows, comparison: comparison)
            }
            HealthFitPanel(rounded: true) {
                ForEach(rows) { row in
                    HStack {
                        Text("\(row.index)").foregroundStyle(.secondary)
                        Spacer()
                        Text(Formatters.duration_string(seconds: row.activeSeconds)).foregroundStyle(.brown)
                        Spacer()
                        Text(Formatters.pace_string(sec_per_km: row.paceSecPerKm, unitSystem: unitSystem)).foregroundStyle(.blue)
                        Spacer()
                        Text(number(row.avgHeartRate, "bpm")).foregroundStyle(.red)
                    }.font(.subheadline.monospacedDigit())
                    Divider()
                }
            }
        }
    }

    private var energy: some View {
        VStack(alignment: .leading, spacing: 18) {
            let intervals = (session.activeEnergyIntervals ?? []).filter {
                $0.kilocalories.isFinite && $0.kilocalories >= 0 && $0.end >= $0.start
            }.sorted { $0.start < $1.start }
            if !intervals.isEmpty {
                HealthFitPanel(rounded: true) {
                    Text("Énergie en activité").font(.title3.bold())
                    HStack {
                        stat("Moyenne", number(session.activeEnergyKcal.flatMap { session.activeDuration > 0 ? $0 * 60 / session.activeDuration : nil }, "kcal/min", 1))
                        stat("Maximum", number(intervals.compactMap { item -> Double? in
                            let seconds = item.end.timeIntervalSince(item.start)
                            return seconds > 0 ? item.kilocalories * 60 / seconds : nil
                        }.max(), "kcal/min", 1))
                    }
                    EnergyHistoryPlot(intervals: intervals, start: session.startDate, end: session.endDate, cumulative: false)
                }
                HealthFitPanel(rounded: true) {
                    Text("Énergie en activité cumulée").font(.title3.bold())
                    stat("Énergie totale", number(session.activeEnergyKcal, "kcal"))
                    EnergyHistoryPlot(intervals: intervals, start: session.startDate, end: session.endDate, cumulative: true)
                }
            }
            HealthFitPanel(rounded: true) {
                Text("Énergie").font(.title3.bold())
                DetailRow(title: "Énergie active", value: number(session.activeEnergyKcal, "kcal", 1))
                DetailRow(title: "Énergie totale", value: number(session.totalEnergyKcal, "kcal", 1))
                if session.activeDuration > 0 {
                    DetailRow(title: "Énergie par minute", value: number(session.activeEnergyKcal.map { $0 * 60 / session.activeDuration }, "kcal/min", 2))
                }
                if session.distanceMeters > 0 {
                    DetailRow(title: "Énergie par kilomètre", value: number(session.activeEnergyKcal.map { $0 * 1000 / session.distanceMeters }, "kcal/km", 2))
                }
                if intervals.isEmpty {
                    Text("Série d’énergie horodatée indisponible.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var load: some View {
        HealthFitPanel {
            Text("Intensité").font(.title2.bold())
            Label("Course à pied", systemImage: "figure.run").foregroundStyle(.secondary)
            Picker("Période", selection: $loadPeriod) {
                ForEach(["30J", "6S", "3M", "6M", "1A"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            if let trimp = analysis.trimp {
                let chosen = loadPoints.min { abs($0.date.timeIntervalSince(selectedLoad ?? session.startDate)) < abs($1.date.timeIntervalSince(selectedLoad ?? session.startDate)) }
                stat("TRIMP / min", number(chosen?.value ?? trimp.trimpPerMinute, "", 2))
                Text((chosen?.date ?? session.startDate).formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).frame(maxWidth: .infinity)
                if !loadPoints.isEmpty {
                    let end = session.startDate
                    let start = end.addingTimeInterval(-Double(loadDays) * 86400)
                    Chart {
                        ForEach(loadPoints) { point in
                            PointMark(x: .value("Date", point.date), y: .value("TRIMP / min", point.value))
                                .foregroundStyle(.orange)
                                .symbolSize(max(20, min(160, point.minutes * 2)))
                        }
                        if let chosen {
                            RuleMark(y: .value("Sélection", chosen.value))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.secondary)
                        }
                    }
                    .chartXScale(domain: start...end)
                    .chartXSelection(value: $selectedLoad)
                    .chartXAxis { AxisMarks(values: [start, end]) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .chartYAxisLabel("TRIMP / min")
                    .frame(height: 230)
                    Text("La taille des bulles représente la durée des entraînements.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                DetailRow(title: "TRIMP total", value: number(trimp.totalTrimp, "", 1))
            } else {
                Text("Charge indisponible.").foregroundStyle(.secondary)
            }
        }
        .task(id: loadPeriod) { await prepare_load_history() }
    }

    private var loadDays: Int {
        switch loadPeriod {
        case "6S": 42
        case "3M": 90
        case "6M": 180
        case "1A": 365
        default: 30
        }
    }

    @MainActor private func prepare_load_history() async {
        let end = session.startDate
        let start = end.addingTimeInterval(-Double(loadDays) * 86400)
        let candidates = (model.sessions.filter { $0.id != session.id } + [session]).filter {
            $0.startDate >= start && $0.startDate <= end && !$0.heartRateSamples.isEmpty
        }
        let resting = Double(model.settings.restingHeartRateBpm)
        let maximum = Double(model.settings.maxHeartRateBpm)
        let gender = model.settings.trimpGender
        let result = await Task.detached(priority: .userInitiated) {
            candidates.compactMap { item -> TrainingLoadPoint? in
                let input = TrimpCalculator.Input(heartRateSamples: item.heartRateSamples, zones: item.heartRateZones,
                    restingHeartRateBpm: resting, maxHeartRateBpm: maximum, gender: gender,
                    activeDuration: item.activeDuration, distanceMeters: item.distanceMeters, pauses: item.pauses,
                    startDate: item.startDate, endDate: item.endDate)
                guard let value = TrimpCalculator.compute(input)?.trimpPerMinute else { return nil }
                return TrainingLoadPoint(id: item.id, date: item.startDate, value: value, minutes: item.activeDuration / 60)
            }.sorted { $0.date < $1.date }
        }.value
        if !Task.isCancelled {
            loadPoints = result
            selectedLoad = nil
        }
    }

}

private struct TrainingFocusPanel: View {
    let report: TrimpCalculator.Report
    private var rows: [(String, Double, Color)] {
        let zones = report.trimpByZone
        return [("Anaérobie", zones[5] ?? 0, .red),
                ("Aérobie élevée", (zones[3] ?? 0) + (zones[4] ?? 0), .orange),
                ("Aérobie basse", (zones[1] ?? 0) + (zones[2] ?? 0), .cyan)]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Focus de la charge d’entraînement").font(.headline)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let fraction = report.totalTrimp > 0 ? min(1, max(0, row.1 / report.totalTrimp)) : 0
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.0)
                        Spacer()
                        Text(Formatters.number_string(fraction * 100, decimals: 0) + " %")
                    }.font(.caption)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.18))
                            Capsule().fill(row.2).frame(width: geo.size.width * fraction)
                        }
                    }.frame(height: 8)
                }
            }
            Text("Répartition du TRIMP selon les zones configurées.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct EnergyHeartPlot: View {
    struct Point: Identifiable {
        let id: Int
        let heart: Double
        let rate: Double
    }
    let values: [Point]
    static func points(intervals: [EnergyInterval], heart: [MetricSample]) -> [Point] {
        let sorted = heart.filter { $0.value.isFinite && $0.value > 0 }.sorted { $0.timestamp < $1.timestamp }
        guard !sorted.isEmpty else { return [] }
        var result: [Point] = []
        var index = 0
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            let duration = interval.end.timeIntervalSince(interval.start)
            guard duration > 0, interval.kilocalories.isFinite, interval.kilocalories >= 0 else { continue }
            let midpoint = interval.start.addingTimeInterval(duration / 2)
            while index + 1 < sorted.count &&
                abs(sorted[index + 1].timestamp.timeIntervalSince(midpoint)) < abs(sorted[index].timestamp.timeIntervalSince(midpoint)) {
                index += 1
            }
            guard abs(sorted[index].timestamp.timeIntervalSince(midpoint)) <= 15 else { continue }
            result.append(Point(id: result.count, heart: sorted[index].value, rate: interval.kilocalories * 60 / duration))
        }
        return result
    }
    var body: some View {
        Chart(values) { point in
            PointMark(x: .value("FC (bpm)", point.heart), y: .value("kcal/min", point.rate))
                .foregroundStyle(.orange).symbolSize(7)
        }
        .chartXAxisLabel("FC (bpm)").chartYAxisLabel("kcal/min").frame(height: 190)
    }
}

private struct EffortRadarPlot: View {
    let values: [Double?]
    let averages: [Double?]
    private let labels = ["Vitesse moy.", "Puissance moy.", "FC moy.", "Dénivelé positif", "Distance", "Durée"]
    private let colors: [Color] = [.blue, .purple, .red, .green, .indigo, .orange]

    private func position(_ index: Int, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = Double(index) * .pi / 3 - .pi / 2
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    private func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
        }
    }
    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = min(geo.size.width * 0.29, geo.size.height * 0.34)
            let scale = (0..<6).map { i in max(0.001, max(values[i] ?? 0, averages[i] ?? 0) * 1.15) }
            ZStack {
                ForEach(1...4, id: \.self) { ring in
                    polygon((0..<6).map { position($0, radius: radius * CGFloat(ring) / 4, center: center) })
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 0.7)
                }
                ForEach(0..<6, id: \.self) { index in
                    Path { p in p.move(to: center); p.addLine(to: position(index, radius: radius, center: center)) }
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 0.7)
                }
                let actual = (0..<6).map { index -> CGPoint? in
                    guard let value = values[index] else { return nil }
                    return position(index, radius: radius * CGFloat(max(0, value) / scale[index]), center: center)
                }
                if actual.allSatisfy({ $0 != nil }) {
                    polygon(actual.compactMap { $0 }).fill(Color.teal.opacity(0.35))
                }
                ForEach(0..<6, id: \.self) { index in
                    if let point = actual[index], let next = actual[(index + 1) % 6] {
                        Path { p in p.move(to: point); p.addLine(to: next) }
                            .stroke(Color.teal, lineWidth: 1.5)
                    }
                }
                if averages.allSatisfy({ $0 != nil }) {
                    let baseline = (0..<6).map { position($0, radius: radius * CGFloat(max(0, averages[$0] ?? 0) / scale[$0]), center: center) }
                    polygon(baseline).stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                ForEach(0..<6, id: \.self) { index in
                    let point = position(index, radius: radius + 24, center: center)
                    Text(labels[index]).font(.caption2.weight(.semibold)).foregroundStyle(colors[index])
                        .fixedSize()
                        .position(x: min(max(44, point.x), max(44, geo.size.width - 44)), y: point.y)
                }
            }
        }.frame(height: 220)
    }
}

private struct TrainingLoadPoint: Identifiable, Sendable {
    let id: UUID
    let date: Date
    let value: Double
    let minutes: Double
}

private struct HealthFitPanel<Content: View>: View {
    var rounded = false
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: rounded ? 22 : 0))
            .padding(.horizontal, rounded ? 12 : 0)
    }
}

private struct HalfComparisonPlot: View {
    let first: String
    let second: String
    let distance: Double
    let firstFaster: Bool
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 0))
                        p.addLine(to: CGPoint(x: 0, y: geo.size.height))
                        p.move(to: CGPoint(x: 0, y: geo.size.height))
                        p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    }.stroke(Color.secondary.opacity(0.5), lineWidth: 0.7)
                    Path { p in
                        p.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                        p.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
                    }.stroke(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                    HStack(spacing: 0) {
                        half(first, "1ère moitié", firstFaster ? .green : .red)
                        half(second, "2nde moitié", firstFaster ? .red : .green)
                    }
                }
            }.frame(height: 180)
            HStack {
                Text("0 km")
                Spacer()
                Text(Formatters.number_string(distance / 2, decimals: distance.truncatingRemainder(dividingBy: 2) == 0 ? 0 : 1) + " km")
                Spacer()
                Text(Formatters.number_string(distance, decimals: distance.rounded() == distance ? 0 : 1) + " km")
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    private func half(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.subheadline.bold())
            Rectangle().fill(color).frame(height: 2)
            Text(label).font(.caption)
        }.frame(maxWidth: .infinity)
    }

}

private struct SplitVariationPlot: View {
    let splits: [SessionSplit]
    let comparison: String
    private var median: Double { RunningMath.median(splits.compactMap(\.paceSecPerKm)) ?? 0 }
    private func compared(_ split: SessionSplit) -> Double? {
        switch comparison {
        case "Cadence": split.avgCadence
        case "Fréquence cardiaque": split.avgHeartRate
        default: split.avgPowerW
        }
    }
    private var comparedRange: ClosedRange<Double>? {
        let values = splits.compactMap { compared($0) }
        guard let low = values.min(), let high = values.max(), high > low else { return nil }
        return low...high
    }
    private func overlayValue(_ value: Double) -> Double {
        guard let range = comparedRange else { return 0 }
        return 12 + 15 * (value - range.lowerBound) / (range.upperBound - range.lowerBound)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack { Text(Formatters.pace_string(sec_per_km: median)).foregroundStyle(.blue); Text("Médiane").font(.caption) }
                Spacer()
                VStack { Text(Formatters.pace_string(sec_per_km: splits.compactMap(\.paceSecPerKm).min())).foregroundStyle(.blue); Text("Meilleur").font(.caption) }
            }.font(.subheadline.bold()).padding(.horizontal, 18)
            Chart {
                RuleMark(y: .value("Médiane", 0)).foregroundStyle(.secondary.opacity(0.5))
                ForEach(splits) { split in
                    if let pace = split.paceSecPerKm {
                        BarMark(x: .value("Split", split.index), y: .value("Écart à la médiane", median - pace))
                            .foregroundStyle(pace < median - 2 ? Color.cyan : pace > median + 2 ? Color.orange : Color.gray.opacity(0.45))
                            .cornerRadius(4)
                    }
                    if let value = compared(split), comparedRange != nil {
                        LineMark(x: .value("Split", split.index), y: .value("Comparaison normalisée", overlayValue(value)))
                            .foregroundStyle(Color.purple)
                        PointMark(x: .value("Split", split.index), y: .value("Comparaison normalisée", overlayValue(value)))
                            .foregroundStyle(Color.purple).symbolSize(22)
                    }
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: splits.map(\.index)) }
            .frame(height: 220)
            Text("Splits de 1 km").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                legend("Plus rapide", .cyan)
                legend("Dans l’allure", .gray)
                legend("Plus lent", .orange)
            }.font(.caption2)
        }
    }
    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 3) { Circle().fill(color).frame(width: 8, height: 8); Text(title).foregroundStyle(.secondary) }
    }
}

private struct HeartRateDensityPlot: View {
    let samples: [MetricSample]
    let zones: HeartRateZones
    private struct Density: Identifiable {
        let id: Int
        let value: Double
    }
    private var density: [Density] {
        let values = samples.map(\.value).filter { $0.isFinite && $0 >= 30 && $0 <= 240 }
        guard let low = values.min(), let high = values.max() else { return [] }
        let counts = Dictionary(grouping: values.map { Int($0.rounded()) }, by: { $0 }).mapValues(\.count)
        return Array(max(30, Int(low) - 8)...min(240, Int(high) + 8)).map { bpm in
            let weight = counts.reduce(0.0) { sum, entry in
                let d = Double(bpm - entry.key) / 3
                return sum + Double(entry.value) * exp(-0.5 * d * d)
            }
            return Density(id: bpm, value: weight)
        }
    }
    var body: some View {
        let density = self.density
        let lower = Double(density.first?.id ?? 0)
        let upper = Double(density.last?.id ?? 1)
        VStack(spacing: 4) {
            HStack {
                ForEach(zones.zones.sorted { $0.index < $1.index }.filter {
                    $0.upperBoundBpm >= lower && $0.upperBoundBpm <= upper
                }, id: \.index) { zone in
                    Text("Z\(zone.index)").font(.caption.weight(.semibold))
                        .foregroundStyle(IWTheme.zoneColors[min(4, max(0, zone.index - 1))])
                    Spacer(minLength: 2)
                }
            }
            Chart {
            ForEach(density) { point in
                AreaMark(x: .value("FC", point.id), y: .value("Densité", point.value))
                    .foregroundStyle(LinearGradient(colors: [.green.opacity(0.3), .yellow.opacity(0.4), .red.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                LineMark(x: .value("FC", point.id), y: .value("Densité", point.value))
                    .foregroundStyle(.orange).lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            ForEach(zones.zones.sorted { $0.index < $1.index }, id: \.index) { zone in
                if let low = density.first?.id, let high = density.last?.id,
                   zone.upperBoundBpm >= Double(low), zone.upperBoundBpm <= Double(high) {
                    RuleMark(x: .value("Zone", zone.upperBoundBpm))
                        .foregroundStyle(IWTheme.zoneColors[min(4, max(0, zone.index - 1))].opacity(0.7))
                }
            }
        }
        .chartXScale(domain: lower...max(lower + 1, upper))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisTick()
                AxisValueLabel()
            }
        }
        .chartYAxis(.hidden).chartXAxisLabel("Fréquence cardiaque (bpm)").frame(height: 180)
        }
    }
}

private struct EnergyHistoryPlot: View {
    let intervals: [EnergyInterval]
    let start: Date
    let end: Date
    let cumulative: Bool
    private struct Item: Identifiable {
        let id: Int
        let date: Date
        let value: Double
        let segment: Int
    }
    private var items: [Item] {
        var result: [Item] = []
        var sum = 0.0
        var previous: Date?
        var segment = 0
        for interval in intervals {
            if let previous, interval.start.timeIntervalSince(previous) > 10 { segment += 1 }
            let seconds = interval.end.timeIntervalSince(interval.start)
            if cumulative {
                if seconds > 0 { result.append(Item(id: result.count, date: interval.start, value: sum, segment: segment)) }
                sum += interval.kilocalories
                result.append(Item(id: result.count, date: interval.end, value: sum, segment: segment))
            } else if seconds > 0 {
                result.append(Item(id: result.count, date: interval.start.addingTimeInterval(seconds / 2),
                                   value: interval.kilocalories * 60 / seconds, segment: segment))
            }
            previous = interval.end
        }
        return result
    }
    var body: some View {
        if items.isEmpty {
            Text("Durée des échantillons indisponible.").font(.caption).foregroundStyle(.secondary)
        } else {
            Chart(items) { item in
                if cumulative {
                    AreaMark(x: .value("Heure", item.date), y: .value("kcal", item.value), series: .value("Bloc", item.segment))
                        .foregroundStyle(.red.opacity(0.18))
                    LineMark(x: .value("Heure", item.date), y: .value("kcal", item.value), series: .value("Bloc", item.segment))
                        .foregroundStyle(.red)
                } else {
                    PointMark(x: .value("Heure", item.date), y: .value("kcal/min", item.value))
                        .foregroundStyle(.orange).symbolSize(10)
                }
            }
            .chartXScale(domain: start...max(start.addingTimeInterval(1), end))
            .chartXAxis { AxisMarks(values: [start, end]) { _ in AxisValueLabel(format: .dateTime.hour().minute()) } }
            .chartYAxis(.hidden).frame(height: 200)
        }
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
                ChartSelectionReadout(value: selection.map { "Précision : \(Formatters.number_string($0, decimals: 2)) m" })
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

private enum WorkoutPreviewMetric: String, CaseIterable, Sendable {
    case heart, power, pace, elevation

    static func prepare(session: RunningSession, data: SessionChartData) -> [Self: [MetricChartSegment]] {
        let axis: MetricChartAxis = .time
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
    @ScaledMetric(relativeTo: .body) private var chartHeight = 210.0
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
                        Circle()
                            .fill(page == metric ? Color.primary : Color.secondary.opacity(0.7))
                            .frame(width: 6, height: 6)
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
    @State private var preparedSegments: [MetricChartSegment] = []
    @State private var preparedElevation: [MetricChartPoint] = []

    private var axis: MetricChartAxis { data.hasDistanceSamples ? .distance : .time }
    private var total: Double { axis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds }
    private var selected: MetricChartPoint? {
        guard let selection else { return nil }
        return MetricChartSeries.display_point(selection, segments: plotSegments, axis: plotAxis, singletonTolerance: (plotAxis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds) * 0.02)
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
                    "Maximum", number(report?.profile.map(\.elevationM).max(), "m"))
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

    @State private var axisOverride: MetricChartAxis?

    private var plotStyle: HealthFitPlotStyle {
        switch metric {
        case .heart: .heart
        case .power: .power
        case .pace: .pace
        case .elevation: .elevation
        }
    }

    private var plotAxis: MetricChartAxis {
        axisOverride ?? (data.hasDistanceSamples ? .distance : .time)
    }

    private var plotSegments: [MetricChartSegment] {
        preparedSegments
    }

    private var elevationPoints: [MetricChartPoint] {
        let lookup = KMLookup(series: data.distanceSeries)
        let points = data.elevationPoints.map {
            ChartSeriesPoint(id: $0.id, timestamp: $0.timestamp, km: lookup.km(at: $0.timestamp), value: $0.value)
        }
        return MetricChartSeries.prepare(points, sessionStart: session.startDate)
    }

    private var average: Double? {
        switch metric {
        case .heart: session.avgHeartRate
        case .power: session.avgPower
        case .pace: session.avgPaceSecPerKm
        case .elevation: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: open) {
                    Text(metric.title).font(.headline.weight(.semibold))
                        .foregroundStyle(IWTheme.textPrimary)
                }.buttonStyle(.plain)
                Spacer()
                Menu {
                    Button { axisOverride = .time; selection = nil } label: {
                        Label("Sur le temps", systemImage: plotAxis == .time ? "checkmark" : "clock")
                    }
                    Button { axisOverride = .distance; selection = nil } label: {
                        Label("Sur la distance", systemImage: plotAxis == .distance ? "checkmark" : "ruler")
                    }.disabled(!data.hasDistanceSamples)
                } label: {
                    Image(systemName: plotAxis == .distance ? "ruler" : "clock")
                        .foregroundStyle(.blue).font(.subheadline)
                }
                .accessibilityLabel("Axe du graphique")
            }
            HStack(spacing: 0) {
                summary_item(summary.0, summary.1)
                summary_item(summary.2, summary.3)
            }
            if segments.isEmpty {
                Text("Données indisponibles").font(.caption).foregroundStyle(IWTheme.textSecondary)
                Spacer()
            } else {
                HealthFitPlot(segments: plotSegments, axis: plotAxis,
                              total: plotAxis == .distance ? data.totalDistanceKm : data.totalElapsedSeconds,
                              style: plotStyle, tint: metric.tint, average: average,
                              elevation: preparedElevation,
                              selection: $selection, scrubbing: $isScrubbing, height: chartHeight)
                    .accessibilityIdentifier("preview-chart-\(metric.rawValue)")
                ChartSelectionReadout(value: selected.map { format($0.value) }, tint: metric.tint, identifier: "preview-selection-\(metric.rawValue)")
            }
        }
        .padding(.top, 8)
        .task(id: plotAxis) {
            let pauses = session.pauses.compactMap { pause -> ClosedRange<Double>? in
                let start = max(0, pause.start.timeIntervalSince(session.startDate))
                let end = min(session.totalDuration, pause.end.timeIntervalSince(session.startDate))
                return end > start ? start...end : nil
            }
            preparedSegments = MetricChartSeries.segments(segments.flatMap(\.points), axis: plotAxis, pauses: pauses)
            preparedElevation = metric == .elevation ? [] : elevationPoints
        }
    }

    private func summary_item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(metric.tint)
            Text(title).font(.caption).foregroundStyle(IWTheme.textPrimary)
        }.frame(maxWidth: .infinity)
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
            .accessibilityIdentifier("overview-card-splits")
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
                ChartSelectionReadout(value: selected.map {
                    "Km \($0.index) · \(Formatters.pace_string(sec_per_km: $0.paceSecPerKm, unitSystem: unitSystem)) · \($0.avgPowerW.map { Formatters.number_string($0, decimals: 0) + " W" } ?? "—")"
                })
            } else {
                Text("Splits indisponibles").font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}
