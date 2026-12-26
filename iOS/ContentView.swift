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
        if screen == .trends {
            return 3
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
            TrendsDashboardView()
                .tabItem {
                    Label("Tendances", systemImage: "chart.xyaxis.line")
                }
                .tag(3)
            SettingsView()
                .tabItem {
                    Label("Réglages", systemImage: "gearshape")
                }
                .tag(4)
        }
        // Une carte demandée par un widget se trouve sur l'accueil.
        .onChange(of: HomeRouter.shared.target, initial: true) { _, card in if card != nil { selectedTab = 0 } }
        .tint(IWTheme.accent)
        .modifier(FoldingTabBar())
    }
}

/// Pages de détail affichées. La barre du bas n'est jamais masquée, donc elle ne surgit pas au retour :
/// en lisant une fiche elle se replie en une icône, et se déplie dès qu'on en sort.
@MainActor @Observable
final class TabBarFold {
    static let shared = TabBarFold()
    fileprivate(set) var pages = Set<UUID>()
}

private struct FoldingTabBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(TabBarFold.shared.pages.isEmpty ? .never : .onScrollDown)
        } else { content }
    }
}

private struct FoldsTabBar: ViewModifier {
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { TabBarFold.shared.pages.insert(id) }
            .onDisappear { TabBarFold.shared.pages.remove(id) }
    }
}

extension View {
    /// À poser sur une page de lecture : le défilement replie la barre du bas.
    func folds_tab_bar() -> some View { modifier(FoldsTabBar()) }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return ContentView().environment(model)
}
#endif
