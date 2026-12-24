import SwiftUI
import iWorkoutShared

/// Racine de l'application compagnon (IW-UI-01). Chaque onglet possède sa
/// propre NavigationStack ; l'accent suit la charte.
struct ContentView: View {
    /// Écran de vérification demandé au lancement (nil en usage normal).
    let demoScreen: DemoScreen?
    @State private var selectedTab: Int

    init(demoScreen: DemoScreen? = nil) {
        self.demoScreen = demoScreen
        _selectedTab = State(initialValue: Self.initial_tab(for: demoScreen))
    }

    /// Onglet initial selon l'écran de vérification demandé.
    private static func initial_tab(for screen: DemoScreen?) -> Int {
        if screen == .stats {
            return 2
        }
        if screen == .detail || screen == .activities {
            return 1
        }
        if screen == .settings {
            return 4
        }
        return 0
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Accueil", systemImage: "house.fill")
                }
                .tag(0)
            ActivitiesView(autoOpenFirstSession: demoScreen == .detail)
                .tabItem {
                    Label("Activités", systemImage: "figure.run")
                }
                .tag(1)
            StatsDashboardView()
                .tabItem {
                    Label("Statistiques", systemImage: "chart.bar.xaxis")
                }
                .tag(2)
            WorkoutPlannerView()
                .tabItem {
                    Label("Entraînement", systemImage: "list.clipboard.fill")
                }
                .tag(3)
            SettingsView()
                .tabItem {
                    Label("Réglages", systemImage: "gearshape")
                }
                .tag(4)
        }
        .tint(IWTheme.accent)
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return ContentView().environment(model)
}
#endif
