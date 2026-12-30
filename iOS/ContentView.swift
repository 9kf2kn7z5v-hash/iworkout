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
        if screen == .stats || screen == .trends {
            return 2
        }
        if screen == .detail || screen == .activities {
            return 1
        }
        if screen == .settings {
            return 3
        }
        return 0
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label(tr("Accueil"), systemImage: "house.fill")
                }
                .tag(0)
            ActivitiesView(autoOpenFirstSession: demoScreen == .detail)
                .tabItem {
                    Label(tr("Activités"), systemImage: "figure.run")
                }
                .tag(1)
            // Au centre de la barre : les outils se voient depuis tous les onglets.
            NavigationStack { WorkoutTools(session: nil) }
                .tabItem {
                    Label(tr("Outils"), systemImage: "square.grid.2x2.fill")
                }
                .tag(4)
            StatsDashboardView(theme: demoScreen == .trends ? .form : .summary)
                .tabItem {
                    Label(tr("Statistiques"), systemImage: "chart.bar.xaxis")
                }
                .tag(2)
            SettingsView()
                .tabItem {
                    Label(tr("Réglages"), systemImage: "gearshape")
                }
                .tag(3)
        }
        // Une carte demandée par un widget se trouve sur l'accueil.
        .onChange(of: HomeRouter.shared.target, initial: true) { _, card in if card != nil { selectedTab = 0 } }
        .tint(IWTheme.accent)
        .sensoryFeedback(.selection, trigger: selectedTab)
        .modifier(FoldingTabBar())
        .background(KeyboardDrag().allowsHitTesting(false).accessibilityHidden(true))
    }
}

/// Glisser vers le bas range le clavier, sur toutes les pages. Le défilement des listes n'y suffit pas : une fiche déjà
/// en haut se déplace tout entière, sans que sa liste défile. Le geste observe la fenêtre et ne retient aucun toucher.
private struct KeyboardDrag: UIViewRepresentable {
    func makeUIView(context: Context) -> Observer { Observer() }
    func updateUIView(_ view: Observer, context: Context) {}

    final class Observer: UIView, UIGestureRecognizerDelegate {
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.cancelsTouchesInView = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            return pan
        }()

        override func willMove(toWindow window: UIWindow?) {
            super.willMove(toWindow: window)
            pan.view?.removeGestureRecognizer(pan)
            window?.addGestureRecognizer(pan)
        }

        @objc private func moved() {
            guard pan.state == .changed else { return }
            let move = pan.translation(in: pan.view)
            guard move.y > 24, move.y > 2 * abs(move.x) else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// Dans une longue note, glisser sert à lire ou à sélectionner le texte.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if let text = current as? UITextView, text.isFirstResponder { return false }
                view = current.superview
            }
            return true
        }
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
