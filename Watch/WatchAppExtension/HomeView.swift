import SwiftUI
import iWorkoutShared

/// Écran d'accueil : démarrage de course et récupération d'une séance interrompue.
/// L'historique est accessible depuis l'onglet dédié (RootView).
/// Affichage piloté par l'état du moteur (IW-01-C01) : dès confirmation du
/// démarrage par HealthKit, l'écran live s'affiche automatiquement en plein écran,
/// et réapparaît à la réouverture si la séance est toujours active.
struct HomeView: View {
    @Environment(WorkoutEngine.self) private var engine

    var body: some View {
        Group {
            if engine.state == .ending {
                ProgressView("Sauvegarde…")
            } else if engine.state.is_active || shows_terminal_screen {
                live_screen
            } else {
                home_screen
            }
        }
        .preferredColorScheme(.light)
    }

    /// États terminaux conservés à l'écran (résumé ou erreur) tant que
    /// l'utilisateur n'a pas appuyé sur « Retour » (engine.reset()).
    private var shows_terminal_screen: Bool {
        var result = false
        if engine.state == .completed || engine.state == .interrupted {
            result = true
        }
        if case .error = engine.state {
            result = true
        }
        return result
    }

    /// Écran live plein écran (aucune action utilisateur requise pour y accéder).
    private var live_screen: some View {
        NavigationStack {
            LiveWorkoutView()
        }
    }

    private var home_screen: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if engine.hasPendingSnapshot && engine.state == .idle {
                    recovery_banner
                }
                Spacer()
                Text("iWorkout")
                    .font(.title3.bold())
                start_button
                Spacer()
            }
            .padding()
            .navigationTitle("Course")
        }
    }

    /// Bouton principal : démarrer (idle) ; indicateur pendant le démarrage.
    private var start_button: some View {
        Group {
            if engine.state == .idle {
                Button {
                    Task {
                        await engine.start_session()
                    }
                } label: {
                    Label("Démarrer", systemImage: "figure.run")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else if engine.state == .preparing {
                ProgressView("Démarrage…")
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// Bannière de récupération après crash ou interruption système.
    /// Titre sur une ligne (échelle minimale au lieu de la troncature) et boutons
    /// de largeur égale répartis sur toute la largeur : aucun chevauchement ni
    /// texte tronqué sur les écrans Series 7 (IW-01-C01).
    private var recovery_banner: some View {
        VStack(spacing: 6) {
            Text("Séance non terminée détectée")
                .font(.caption.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button {
                    engine.recover_pending_snapshot()
                } label: {
                    Text("Récupérer")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    engine.discard_pending_snapshot()
                } label: {
                    Text("Abandonner")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .font(.caption2)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(Color.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }
}

#if CAN_PREVIEW
#Preview {
    let engine = WorkoutEngine(settings: AppSettings())
    return HomeView().environment(engine)
}
#endif
