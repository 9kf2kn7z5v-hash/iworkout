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
    @State private var exportURL: URL?
    @State private var showShareSheet = false
    @State private var trackColorMode: TrackColorMode = .none
    /// Filtre actif (§13) : « Tous » par défaut, un seul à la fois.
    @State private var activeFilter: DetailFilter = .all
    // État partagé des graphiques de course (§3) : axe global + curseur commun.
    @State private var chartAxis: MetricChartAxis = .distance
    @State private var cursorX: Double?
    /// Métrique de la carte allure/vitesse (§4) : allure par défaut.
    @State private var paceSpeedMetric: PaceSpeedMetric = .pace

    var body: some View {
        // Tab bar masquée sur le détail (IW-UI-01-C01) pour exploiter la hauteur
        // de l'écran ; la navigation retour native est conservée (push dans la
        // NavigationStack de l'onglet parent).
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    // Ancre de repositionnement au changement de filtre (§13).
                    Color.clear
                        .frame(height: 0)
                        .id("detail-top")
                    header
                    // Résumé permanent : toujours visible quel que soit le filtre.
                    SummaryCard(session: session, unitSystem: model.settings.unitSystem, analysis: analysis)
                        .accessibilityIdentifier("card-summary")
                    if let analysis {
                        CardioRouteCards(
                            session: session,
                            unitSystem: model.settings.unitSystem,
                            analysis: analysis,
                            chartData: chart_data,
                            trackColorMode: $trackColorMode,
                            filter: activeFilter,
                            chartAxis: $chartAxis,
                            cursorX: $cursorX,
                            paceSpeedMetric: $paceSpeedMetric
                        )
                        MetricsCards(
                            session: session,
                            unitSystem: model.settings.unitSystem,
                            analysis: analysis,
                            chartData: chart_data,
                            filter: activeFilter,
                            chartAxis: $chartAxis,
                            cursorX: $cursorX
                        )
                        EnvironmentRecoveryCards(
                            session: session,
                            analysis: analysis,
                            filter: activeFilter,
                            onRefreshRecovery: refresh_recovery_task
                        )
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, IWTheme.sectionSpacing)
                    }
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            // Barre de filtres FIXE pendant le défilement (§13).
            .safeAreaInset(edge: .top, spacing: 0) {
                if analysis != nil {
                    filter_bar(proxy: proxy)
                }
            }
            .screen_background()
            .navigationTitle(Self.titleDateFormatter.string(from: session.startDate))
            .toolbar { toolbar_content }
            .toolbar(.hidden, for: .tabBar)
            .task {
                load_analysis()
                if readOnly && !LaunchArguments.is_demo_mode {
                    refresh_recovery_task()
                }
            }
            .task {
                await load_archived_weather_task()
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
            withAnimation(.easeInOut(duration: 0.2)) {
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
        if !data.hasDistanceSamples {
            chartAxis = .time
        }
    }

    /// Recalcul manuel de l'analyse (formules versionnées, données brutes intactes).
    private func recalculate_analysis_task() {
        let recomputed = model.recalculate_analysis(for: session)
        analysis = recomputed
        chartData = SessionChartData.build(session: session, analysis: recomputed)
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

    var body: some View {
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

    @ViewBuilder private var pace_card: some View {
        if detail_filter_visible(.performance, filter: filter) {
            PaceSpeedCard(
                session: session, data: chartData, unitSystem: unitSystem,
                metric: $paceSpeedMetric, axis: $chartAxis, cursorX: $cursorX
            )
            .accessibilityIdentifier("card-allure")
        }
    }

    @ViewBuilder private var cardio_cards: some View {
        if detail_filter_visible(.cardio, filter: filter) {
            HeartRateCard(
                session: session, data: chartData, analysis: analysis, unitSystem: unitSystem,
                axis: $chartAxis, cursorX: $cursorX
            )
            .accessibilityIdentifier("card-fc")
            HeartRateZonesCard(session: session, analysis: analysis)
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
                RoutePreview(points: session.gpsPoints, splits: analysis.kilometerSplits, colorMode: $trackColorMode)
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

    var body: some View {
        if detail_filter_visible(.performance, filter: filter) {
            PerformanceSection(session: session, analysis: analysis, unitSystem: unitSystem)
                .accessibilityIdentifier("card-performance")
            CadenceCard(session: session, data: chartData, analysis: analysis, axis: $chartAxis, cursorX: $cursorX)
                .accessibilityIdentifier("card-cadence")
            PowerCard(session: session, data: chartData, axis: $chartAxis, cursorX: $cursorX)
                .accessibilityIdentifier("card-puissance")
        }
        if detail_filter_visible(.biomechanics, filter: filter) {
            BiomechanicsCard(session: session, data: chartData, analysis: analysis, unitSystem: unitSystem, axis: $chartAxis, cursorX: $cursorX)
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
                .accessibilityIdentifier("card-altimetrie")
        }
        if detail_filter_visible(.cardio, filter: filter) {
            Vo2maxCard(session: session)
                .accessibilityIdentifier("card-vo2max")
        }
        if detail_filter_visible(.weather, filter: filter) {
            WeatherCard(session: session, analysis: analysis)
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
            TechnicalSection(session: session, analysis: analysis)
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
