import SwiftUI
import WatchKit
import iWorkoutShared

/// Écran d'accueil : démarrage de course et récupération d'une séance interrompue.
/// L'historique est accessible depuis l'onglet dédié (RootView).
/// Affichage piloté par l'état du moteur (IW-01-C01) : dès confirmation du
/// démarrage par HealthKit, l'écran live s'affiche automatiquement en plein écran,
/// et réapparaît à la réouverture si la séance est toujours active.
struct HomeView: View {
    @Environment(WorkoutEngine.self) private var engine

    @State private var activeCourse: CoursePlan?
    @State private var departure: WorkoutSport?
    @State private var confirmsDiscard = false

    var body: some View {
        Group {
            if engine.state == .ending {
                ProgressView("Sauvegarde…")
            } else if engine.state.is_active || shows_terminal_screen {
                live_screen
            } else if engine.state == .preparing {
                ProgressView("Démarrage…")
            } else if let departure {
                CountdownView {
                    self.departure = nil
                    Task { await engine.start_session(departure) }
                }
            } else {
                home_screen
            }
        }
        .task { activeCourse = await Task.detached { CourseStorage.active()?.plan }.value }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(ActiveCourse.key))) { _ in
            activeCourse = CourseStorage.active()?.plan
        }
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

    /// Choix de l'exercice, comme dans l'app Exercice : une carte par sport.
    private var home_screen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    if engine.hasPendingSnapshot { recovery_banner }
                    ForEach(WorkoutSport.allCases, id: \.self) { sport in
                        SportCard(sport: sport, detail: detail(sport)) { departure = sport }
                            .accessibilityIdentifier("start-" + sport.rawValue)
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("Exercice")
        }
    }

    private func detail(_ sport: WorkoutSport) -> String {
        guard sport.isRun else { return "Objectif libre" }
        if let program = engine.selectedProgram?.program.name { return program }
        if sport == .run, let activeCourse {
            return activeCourse.title + " · " + Formatters.distance_string(meters: activeCourse.total)
        }
        return "Objectif libre"
    }

    /// Bannière de récupération après crash ou interruption système.
    private var recovery_banner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Séance non terminée", systemImage: "exclamationmark.arrow.circlepath")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchTheme.time)
                .lineLimit(1).minimumScaleFactor(0.8)
            Button("Récupérer") { engine.recover_pending_snapshot() }.tint(WatchTheme.time)
            Button("Ne pas la garder", role: .destructive) { confirmsDiscard = true }
        }
        .font(.system(size: 15, weight: .medium)).buttonStyle(.bordered).controlSize(.small)
        .padding(10).background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog("Supprimer la séance non terminée ?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { engine.discard_pending_snapshot() }
            Button("Annuler", role: .cancel) {}
        }
    }
}

/// Carte d'exercice : toucher la carte démarre, « … » ouvre les séances guidées de course.
private struct SportCard: View {
    let sport: WorkoutSport
    let detail: String
    let start: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: start) {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: sport.symbol).font(.system(size: 34, weight: .medium)).foregroundStyle(WatchTheme.lime)
                        .frame(height: 40)
                    Text(sport.title).font(.system(size: 18, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(detail).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(WatchTheme.lime)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(WatchTheme.lime.opacity(0.16), in: RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            if sport.isRun { NavigationLink { ProgramListView() } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(WatchTheme.lime)
                    .frame(width: 34, height: 34).background(WatchTheme.lime.opacity(0.2), in: Circle())
            }
            .buttonStyle(.plain).padding(9)
            .accessibilityLabel("Séances guidées").accessibilityIdentifier("guided-choice") }
        }
    }
}

/// Compte à rebours 3, 2, 1. Toucher l'écran démarre tout de suite.
private struct CountdownView: View {
    let finished: () -> Void
    @State private var count = 3
    @State private var progress = 1.0
    @State private var done = false

    var body: some View {
        ZStack {
            Circle().stroke(WatchTheme.lime.opacity(0.2), lineWidth: 12)
            Circle().trim(from: 0, to: progress).stroke(WatchTheme.lime, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(count)").font(.system(size: 72, weight: .semibold, design: .rounded)).contentTransition(.numericText())
        }
        .padding(14).contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Départ dans \(count). Touche pour démarrer maintenant.").accessibilityAddTraits(.isButton)
        .task {
            withAnimation(.linear(duration: 3)) { progress = 0 }
            for value in [3, 2, 1] {
                withAnimation { count = value }
                WKInterfaceDevice.current().play(.click)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            finish()
        }
    }

    private func finish() {
        guard !done else { return }
        done = true
        finished()
    }
}

#if CAN_PREVIEW
#Preview {
    let engine = WorkoutEngine(settings: AppSettings())
    return HomeView().environment(engine)
}
#endif
