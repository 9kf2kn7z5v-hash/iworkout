import SwiftUI
import iWorkoutShared

/// Point d'entrée de l'application watchOS (dans l'extension).
@main
@MainActor
struct iWorkoutWatchApp: App {
    /// Persistance locale des réglages (autonomie : conservés sans lien iPhone).
    private let settingsStore: AppSettingsStore
    /// Moteur de séance partagé par toute l'interface (l'App est instanciée une seule fois).
    /// Réglages chargés depuis la persistance locale (IW-01-C01), défauts sinon.
    private let engine: WorkoutEngine
    /// Coordination de la synchronisation avec l'iPhone.
    private let sync: SyncCoordinator
    /// Historique HealthKit + local fusionné (cache hors ligne, actualisations ciblées).
    private let history: WatchHistoryProvider
    /// Détail de séance unifié (IW-01-C03) : partage le store, l'historique et
    /// la synchronisation (chargement progressif + cache enrichi).
    private let detail: SessionDetailProvider

    init() {
        let store = SessionStore()
        let settings = AppSettingsStore()
        let syncInstance = SyncCoordinator(store: store)
        let historyInstance = WatchHistoryProvider(store: store)
        self.settingsStore = settings
        let initial = Self.load_initial_settings()
        AppLanguage.apply(Self.demoLanguage ?? initial.language, persists: Self.demoLanguage == nil)
        self.engine = WorkoutEngine(settings: initial)
        self.sync = syncInstance
        self.history = historyInstance
        self.detail = SessionDetailProvider(
            store: store,
            history: historyInstance,
            settingsStore: settings,
            sync: syncInstance
        )
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--watch-preview") {
            engine.seed_watch_preview()
        }
        // Vérification au simulateur : bibliothèque de modèles, sans iPhone jumelé.
        if ProcessInfo.processInfo.arguments.contains("--demo-programs") {
            let short = TrainingProgram(name: tr("Essai court"), exercises: [
                .init(muscle: .chest, name: tr("Développé couché"), count: 2, reps: 10, kilos: 50, rest: 90),
                .init(muscle: .back, sets: [.init(reps: 12, kilos: 40), .init(reps: 8, kilos: 47.5)], rest: 45)
            ])
            try? WatchProgramStorage.save(WatchPrograms(programs: TrainingProgram.templates + [short] + TrainingProgram.strengthTemplates, events: [], zones: .defaults))
        }
        #endif
    }

    /// Langue des vérifications au simulateur (`--demo-language en`).
    private static var demoLanguage: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--demo-language").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        #else
        return nil
        #endif
    }

    /// Derniers réglages persistés (reçus de l'iPhone) ou valeurs par défaut.
    private static func load_initial_settings() -> AppSettings {
        var result = AppSettings()
        if let stored = AppSettingsStore().load() {
            result = stored
        }
        #if DEBUG
        // Vérification au simulateur : `--watch-strength elapsed,sets,volume` puis `--watch-strength-hide figure,rings`.
        let arguments = ProcessInfo.processInfo.arguments
        func list(_ name: String) -> [String]? {
            arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1].split(separator: ",").map(String.init) : nil }
        }
        if let metrics = list("--watch-strength") {
            var layouts = WatchLayouts()
            layouts[.strength] = [WatchScreen.Kind.sets, .strength].map {
                WatchScreen(id: $0.rawValue, kind: $0, metrics: metrics.compactMap(WatchMetric.init), hiddenParts: (list("--watch-strength-hide") ?? []).compactMap(WatchScreen.Part.init))
            }
            result.watchLayouts = layouts
        }
        #endif
        return result
    }

    var body: some Scene {
        WindowGroup {
            RootView(engine: engine, sync: sync, history: history, detail: detail, settingsStore: settingsStore)
                .environment(engine)
                .environment(history)
                .environment(detail)
                .environment(\.locale, .app)
        }
    }
}

/// Racine : deux onglets (course, historique) conformes aux usages watchOS.
struct RootView: View {
    let engine: WorkoutEngine
    let sync: SyncCoordinator
    let history: WatchHistoryProvider
    /// Fournisseur du détail de séance unifié (IW-01-C03).
    let detail: SessionDetailProvider
    let settingsStore: AppSettingsStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if showsWorkout {
                HomeView()
            } else {
                TabView {
                    HomeView()
                        .tabItem { Label(tr("Course"), systemImage: "figure.run") }
                    HistoryView()
                        .tabItem { Label(tr("Historique"), systemImage: "list.bullet") }
                }
            }
        }
        .onAppear {
            guard !isWatchPreview else { return }
            // Diagnostic HealthKit sur montre (argument --healthkit-diag).
            if HealthKitDiagnostics.is_requested {
                Task {
                    await HealthKitDiagnostics.run_diagnostics()
                }
            }
            // Test automatique du cycle de vie d'une séance (argument --auto-test-session).
            if AutoSessionTest.is_requested {
                AutoSessionTest.run(engine: engine)
            }
            start_sync()
            start_history()
        }
        // Actualisation de l'historique au retour au premier plan (IW-01-C01).
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && !isWatchPreview {
                sync.refresh()
                Task {
                    await history.refresh()
                }
            }
        }
    }

    private var showsWorkout: Bool {
        if case .error = engine.state { return true }
        return engine.state.is_active || engine.state == .ending || engine.state == .completed || engine.state == .interrupted
    }

    private var isWatchPreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--watch-preview")
        #else
        return false
        #endif
    }

    /// Historique : actualisation immédiate au lancement + observation des
    /// nouvelles activités Santé (HKObserverQuery, étude consignée dans la
    /// checklist IW-01-C01 §9).
    private func start_history() {
        history.start_observer()
        Task {
            if !engine.state.is_active && !AutoSessionTest.is_requested { await engine.request_permissions() }
            await HealthSessionDeleter.shared.flush()
            await history.refresh()
        }
    }

    /// Branche la synchronisation : manifeste au démarrage et après chaque persistance,
    /// paramètres reçus de l'iPhone appliqués AU moteur ET persistés localement
    /// (autonomie), instantanés live publiés vers l'iPhone, commandes exécutées sur
    /// le moteur, accusés de réception marqués (protègent les séances non
    /// synchronisées du trim), actualisation de l'historique à l'activation du lien.
    private func start_sync() {
        sync.is_acked = { [engine] in engine.is_session_acked($0) }
        sync.start()
        engine.on_session_persisted = { [sync, history] in
            sync.refresh()
            Task {
                await history.refresh()
            }
        }
        sync.on_settings_received = { [engine, settingsStore, detail] settings in
            AppLanguage.apply(settings.language)
            engine.apply_settings(settings)
            settingsStore.save(settings)
            // Réglages à jour : invalide la mémoïsation du fournisseur de détail.
            detail.reload_settings()
        }
        // IW-01-C03 : analyses renvoyées par l'iPhone (lien actif) → cache +
        // application au détail affiché si c'est la bonne séance.
        sync.on_analysis_received = { [detail] id, analysis in
            detail.apply_received_analysis(sessionID: id, analysis: analysis)
        }
        sync.on_media_received = { [engine] in engine.receive_media($0) }
        engine.request_phone_media = { [sync] in sync.request_media() }
        engine.on_live_snapshot = { [sync] snapshot in
            sync.publish_live_update(snapshot)
        }
        sync.on_command_received = { [engine] action, id in
            engine.handle_command(action, for: id)
        }
        sync.on_session_acked = { [engine] id in
            engine.mark_session_acked(id)
        }
        sync.on_sessions_deleted = { [history] ids in
            for id in ids { SessionAnalysisStore().delete(sessionID: id) }
            Task {
                await HealthSessionDeleter.shared.erase(ids)
                await history.refresh()
            }
        }
        sync.on_link_activated = { [history] in
            Task {
                await history.refresh()
            }
        }
    }
}
