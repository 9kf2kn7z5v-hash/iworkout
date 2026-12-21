import SwiftUI
import iWorkoutShared

/// Point d'entrée de l'application iOS compagnon.
@main
@MainActor
struct iWorkoutApp: App {
    /// État partagé de l'application : séances, paramètres, VO2max, synchronisation.
    private let model = PhoneAppModel()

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
                    // Mode vérification : instantané live factice et activité Santé
                    // factice (jamais en production — argument absent au lancement
                    // normal, et ce code n'est compilé que dans les builds Debug).
                    #if DEBUG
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
                    }
                }
        }
    }

    /// Racine de l'app ; l'apparence forcée des captures n'existe qu'en Debug.
    @ViewBuilder
    private var root_view: some View {
        let base = ContentView(demoScreen: LaunchArguments.demo_screen())
            .environment(model)
        #if DEBUG
        // Mode vérification : apparence forcée pour les captures (clair/sombre).
        let styled = base.preferredColorScheme(LaunchArguments.demo_appearance())
        // Mode vérification : textes dynamiques agrandis (XXXL) pour la capture ;
        // le réglage système n'est pas pilotable en simulateur headless.
        if LaunchArguments.demo_large_text() {
            styled.dynamicTypeSize(.xxxLarge)
        } else {
            styled
        }
        #else
        base
        #endif
    }
}
