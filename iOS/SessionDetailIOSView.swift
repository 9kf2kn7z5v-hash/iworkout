import SwiftUI
import iWorkoutShared

/// Rubrique ouverte depuis la vue d'ensemble d'une séance.
enum SessionMetricRoute: String, Hashable, Identifiable {
    case time, pace, speed, splits, power, dynamics, elevation, heart, zones, energy, load, weather, previousNight, nextNight, quality

    var id: String { rawValue }

    var title: String {
        switch self {
        case .time: tr("Temps")
        case .pace: tr("Allure")
        case .speed: tr("Vitesse")
        case .splits: tr("Splits et temps de passage")
        case .power: tr("Puissance")
        case .dynamics: tr("Dynamique de course")
        case .elevation: tr("Dénivelé")
        case .heart: tr("Fréquence cardiaque")
        case .zones: tr("Zones cardiaques")
        case .energy: tr("Énergie")
        case .load: tr("Charge d’entraînement")
        case .weather: tr("Météo")
        case .previousNight, .nextNight: tr("Sommeil")
        case .quality: tr("Qualité des données")
        }
    }
}

/// Fiche d'une séance, qu'elle soit enregistrée par iWorkout, lue dans Santé ou éditée.
/// Les totaux s'affichent à l'ouverture, les mesures et l'analyse les complètent.
struct SessionDetailIOSView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var detail: SessionDetailModel
    @State private var route: SessionMetricRoute?
    @State private var trackColorMode: TrackColorMode = .none
    @State private var openedDemoMetric = false
    @State private var sharedFile: SharedFile?
    @State private var exportFailure: String?
    @State private var showStrava = false
    @State private var showStory = false
    @State private var showVideo = false
    @State private var showPicture = false
    @State private var showTools = false
    @State private var editsLayout = false
    @AppStorage("sessionLayout") private var sportLayout = SessionLayout()
    @AppStorage("strengthLayout") private var strengthLayout = SessionLayout(strength: true)
    @State private var confirmsSplit = false
    @State private var confirmsDelete = false
    @State private var healthPending = false
    @Environment(\.dismiss) private var dismiss

    /// `readOnly` : version éditée ou séance étrangère à l'app, jamais réécrite.
    init(session: RunningSession, readOnly: Bool = false) {
        _detail = State(initialValue: SessionDetailModel(session: session, readOnly: readOnly))
    }

    init(workout: HealthWorkout, zones: HeartRateZones) {
        _detail = State(initialValue: SessionDetailModel(workout: workout, zones: zones))
    }

    var body: some View {
        ScrollView {
            SessionOverview(detail: detail, unitSystem: model.settings.unitSystem, trackColorMode: $trackColorMode,
                            retry: { detail.retry(model) }) { route = $0 }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .folds_tab_bar()
        .toolbar { toolbar_content }
        .navigationDestination(item: $route) { route in
            SessionMetricScreen(route: route, detail: detail, unitSystem: model.settings.unitSystem)
        }
        .onAppear { detail.start(model) }
        .onDisappear {
            // Une rubrique ouverte continue de se remplir ; quitter la fiche annule le reste.
            if route == nil, !showTools { detail.stop() }
        }
        .onChange(of: detail.phase(.analysis)) { _, phase in
            guard phase == .ready, !openedDemoMetric, let metric = LaunchArguments.demo_metric() else { return }
            openedDemoMetric = true
            route = SessionMetricRoute(rawValue: metric)
        }
        .sheet(item: $sharedFile) { file in ShareSheet(url: file.url) }
        .sheet(isPresented: $showStrava) { StravaExportSheet(session: detail.session) }
        .sheet(isPresented: $showStory) { InstagramStoryExportView(session: detail.session, place: detail.place) }
        .sheet(isPresented: $editsLayout) { SessionLayoutEditor(layout: detail.session.isStrength ? $strengthLayout : $sportLayout) }
        .sheet(isPresented: $showPicture) { SessionPictureView(detail: detail) }
        .sheet(isPresented: $showVideo) { SessionVideoView(session: detail.session, place: detail.place) }
        .navigationDestination(isPresented: $showTools) { WorkoutTools(session: detail.session) }
        .confirmationDialog(tr("Séparer les activités ?"), isPresented: $confirmsSplit, titleVisibility: .visible) {
            Button(tr("Séparer"), role: .destructive) { split() }
            Button(tr("Annuler"), role: .cancel) {}
        } message: { Text(tr("Les activités d’origine réapparaissent telles quelles. La version réunie est supprimée.")) }
        .alert(tr("Supprimer cette séance ?"), isPresented: $confirmsDelete) {
            Button(tr("Supprimer"), role: .destructive) { delete() }
            Button(tr("Annuler"), role: .cancel) {}
        } message: {
            Text(tr("Ses mesures et les photos que tu y as jointes seront effacées d’iWorkout, sur l’iPhone et la montre. Elle disparaît aussi de Santé et de Forme. C’est définitif."))
        }
        .alert(tr("Séance supprimée d’iWorkout"), isPresented: $healthPending) {
            Button("OK") { dismiss() }
        } message: {
            Text(tr("Sa copie dans Santé n’a pas encore pu être effacée. iWorkout réessaie à chaque ouverture, sur l’iPhone et sur la montre."))
        }
        .alert(tr("Action impossible"), isPresented: Binding(get: { exportFailure != nil }, set: { if !$0 { exportFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(exportFailure ?? "") }
    }

    private var title: String {
        let session = detail.session
        return tr(stored: session.activityTypeName) + (session.locationTypeName.lowercased().contains("extérieur") && !session.activityTypeName.lowercased().contains("extérieur") ? tr(" (plein air)") : "")
    }

    // MARK: - Outils et export

    private var entry: HistoryEntry { .session(detail.session) }

    /// Un seul bouton : le titre et la carte gardent la place. Les outils travaillent sur la
    /// séance complète, ils attendent donc la fin de la lecture.
    private var toolbar_content: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                let favorite = model.is_favorite(entry)
                Button(favorite ? tr("Retirer des favoris") : tr("Ajouter aux favoris"), systemImage: favorite ? "star.slash" : "star") { model.toggle_favorite(entry) }
                    .accessibilityIdentifier("favorite-toggle")
                Section(tr("Partager")) {
                    Button(tr("Vidéo du parcours"), systemImage: "film") { showVideo = true }
                        .disabled(!detail.isComplete || detail.session.gpsPoints.count < 2)
                        .accessibilityIdentifier("session-video")
                    Button(tr("Photo"), systemImage: "photo") { showPicture = true }.disabled(!detail.isComplete)
                        .accessibilityIdentifier("session-photo-export")
                    Button(tr("Story Instagram"), systemImage: "camera.viewfinder") { showStory = true }.disabled(!detail.isComplete)
                    Button("Strava", systemImage: "arrow.up.forward.app") { showStrava = true }.disabled(!detail.isComplete)
                    Menu(tr("Exporter un fichier"), systemImage: "square.and.arrow.up") {
                        Button("GPX") { export(.gpx) }.disabled(detail.session.gpsPoints.isEmpty)
                        Button("CSV") { export(.csv) }.disabled(detail.session.gpsPoints.isEmpty)
                        Button("JSON") { export(.json) }
                    }
                    .disabled(!detail.isComplete)
                }
                Section {
                    Button(tr("Modifier et outils"), systemImage: "slider.horizontal.3") { showTools = true }.disabled(!detail.isComplete)
                        .accessibilityIdentifier("session-tools")
                    Button(tr("Personnaliser cette page"), systemImage: "rectangle.3.group") { editsLayout = true }
                        .accessibilityIdentifier("session-layout-menu")
                    Button(tr("Recalculer l’analyse"), systemImage: "arrow.clockwise") { detail.recalculate(model) }
                        .disabled(!detail.isComplete || detail.phase(.analysis) != .ready)
                    if model.merges.item(detail.session.id) != nil {
                        Button(tr("Séparer les activités réunies"), systemImage: "arrow.triangle.branch") { confirmsSplit = true }
                    }
                }
                if model.can_delete(detail.session) {
                    Section {
                        Button(tr("Supprimer la séance"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
                            .accessibilityIdentifier("session-delete")
                    }
                }
            } label: {
                Label(tr("Options"), systemImage: "ellipsis")
            }
            .accessibilityIdentifier("session-options")
        }
    }

    private func delete() {
        Task {
            do {
                if try await model.delete_session(detail.session) { dismiss() } else { healthPending = true }
            } catch { exportFailure = tr("La séance n’a pas pu être supprimée. Déverrouille l’iPhone puis réessaie.") }
        }
    }

    private func split() {
        Task {
            do {
                try await model.undo_merge(detail.session.id)
                dismiss()
            } catch { exportFailure = tr("Les activités n’ont pas pu être séparées. Rien n’a changé.") }
        }
    }

    private enum ExportFormat: String { case gpx, csv, json }

    private struct SharedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private func export(_ format: ExportFormat) {
        let session = detail.session
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                let data: Data?
                switch format {
                case .gpx: data = Data(SessionExporters.gpx_string(session: session, name: session.name ?? tr("Séance iWorkout")).utf8)
                case .csv: data = Data(SessionExporters.csv_string(session: session).utf8)
                case .json: data = SessionExporters.json_data(session: session)
                }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("iworkout-\(session.id.uuidString.prefix(8)).\(format.rawValue)")
                guard let data, (try? data.write(to: file, options: .atomic)) != nil else { return nil }
                return file
            }.value
            if let url { sharedFile = SharedFile(url: url) } else { exportFailure = tr("Le fichier \(format.rawValue.uppercased()) n’a pas pu être créé. Vérifie l’espace disponible.") }
        }
    }
}

/// Feuille de partage du système.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    init(url: URL) { items = [url] }
    init(items: [Any]) { self.items = items }
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
