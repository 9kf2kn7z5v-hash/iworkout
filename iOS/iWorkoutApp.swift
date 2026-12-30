import SwiftUI
import iWorkoutShared

/// Point d'entrée de l'application iOS compagnon.
@main
@MainActor
struct iWorkoutApp: App {
    /// État partagé de l'application : séances, paramètres, VO2max, synchronisation.
    private let model = PhoneAppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GearAlerts.shared.listen()
        if !LaunchArguments.is_demo_mode {
            model.connect_watch()
            // Santé réveille l'app en arrière-plan : l'inscription se fait dès le lancement.
            HealthUpdates.shared.start(model)
        }
    }

    var body: some Scene {
        WindowGroup {
            root_view
                .onAppear {
                    // Diagnostic HealthKit sur appareil (argument --healthkit-diag) :
                    // rapport des autorisations et de la requête workouts réelle.
                    if HealthKitDiagnostics.is_requested {
                        Task {
                            await HealthKitDiagnostics.run_diagnostics()
                        }
                    }
                    // Comparaison des séances de Santé (argument --workout-comparison), lecture seule.
                    if HistoryBenchmark.is_requested { Task { await HistoryBenchmark.run(model) } }
                    Task { await WorkoutRepair().undo_from_launch(); await WorkoutRepair().list_from_launch(); await WorkoutRepair().retry_from_launch() }
                    if WorkoutComparison.is_requested { Task { await WorkoutComparison.run() } }
                    // Mode vérification : instantané live factice et activité Santé
                    // factice (jamais en production — argument absent au lancement
                    // normal, et ce code n'est compilé que dans les builds Debug).
                    #if DEBUG
                    ScrollProbe.start_if_requested()
                    if LaunchArguments.demo_screen() == .live {
                        model.seed_demo_live_snapshot()
                    }
                    if LaunchArguments.is_demo_mode {
                        model.inject_demo_health_workout()
                    }
                    #endif
                    // En mode vérification (argument de lancement), la synchro est ignorée
                    // pour capturer un écran déterministe.
                    if !LaunchArguments.is_demo_mode {
                        model.start_sync()
                        Task.detached(priority: .utility) { DeviceBackup.include() }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.resume(); AppIconChoice.note_for_watch() }
                    if phase == .background { model.save_caches(); DayWidgetFeed.leave(model) }
                }
        }
    }

    @ViewBuilder
    private var screens: some View {
        #if DEBUG
        if let page = LaunchArguments.value("--demo-page") { DemoPages(name: page) } else { ContentView(demoScreen: LaunchArguments.demo_screen()) }
        #else
        ContentView(demoScreen: LaunchArguments.demo_screen())
        #endif
    }

    /// Racine de l'app ; l'apparence forcée des captures n'existe qu'en Debug.
    @ViewBuilder
    private var root_view: some View {
        let base = screens
            .onAppear { AppLook.shared.apply_appearance() }
            .workoutQuickAccess()
            .modifier(ThemeLettering())
            .environment(model)
            .environment(\.locale, .app)
        #if DEBUG
        // Mode vérification : textes dynamiques agrandis (XXXL) pour la capture ;
        // le réglage système n'est pas pilotable en simulateur headless.
        if LaunchArguments.demo_large_text() {
            base.dynamicTypeSize(.xxxLarge)
        } else {
            base
        }
        #else
        base
        #endif
    }
}
