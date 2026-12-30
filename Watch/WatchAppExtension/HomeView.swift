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
    /// Choix des muscles ouvert avant une séance de musculation.
    @State private var picksMuscles = false
    /// Sport prêt à partir : GPS et cœur sont recherchés.
    @State private var ready: WorkoutSport?
    @State private var confirmsDiscard = false
    /// Sport dont les options sont ouvertes.
    @State private var options: WorkoutSport?

    var body: some View {
        Group {
            if engine.state == .ending {
                ProgressView(tr("Sauvegarde…"))
            } else if engine.state.is_active || shows_terminal_screen {
                live_screen
            } else if engine.state == .preparing {
                ProgressView(tr("Démarrage…"))
            } else if let departure {
                CountdownView {
                    self.departure = nil
                    ready = nil
                    Task { await engine.start_session(departure) }
                }
            } else if let ready {
                // Hors de la pile de l'accueil : rien à dépiler au départ. watchOS 26 plante si une pile liée
                // à une liste (`path:`) retire une page ouverte autrement que par cette liste.
                NavigationStack {
                    ReadyView(sport: ready, detail: detail(ready), close: { self.ready = nil }) { departure = ready }
                        .onDisappear { if departure == nil, engine.state == .idle { engine.cool_down() } }
                }
            } else if picksMuscles {
                NavigationStack {
                    // Pas de compte à rebours : la première série se lance d'elle-même.
                    MusclePickerView(close: { picksMuscles = false }) { muscles in
                        picksMuscles = false
                        Task { await engine.start_session(.strength, muscles: muscles) }
                    }
                }
            } else {
                home_screen
            }
        }
        .task { activeCourse = await Task.detached { CourseStorage.active()?.plan }.value }
        .task(id: engine.mannequin) {
            // Peint d'avance : le choix des muscles s'ouvre sans attendre.
            let kind = Mannequin(rawValue: engine.mannequin) ?? .male
            await Task.detached(priority: .utility) { MannequinArt.prepare(kind, muscles: Muscle.allCases) }.value
        }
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
                        SportCard(sport: sport, detail: detail(sport), start: { begin(sport) }, showOptions: { options = sport })
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle(tr("Exercice"))
            .navigationDestination(item: $options) { sport in
                SportOptionsView(sport: sport, detail: detail(sport)) {
                    options = nil
                    begin(sport)
                }
            }
        }
    }

    private func begin(_ sport: WorkoutSport) {
        guard sport == .strength else { ready = sport; return }
        // Les muscles d'une séance préparée sont déjà choisis.
        if engine.strengthPlan == nil { picksMuscles = true } else { Task { await engine.start_session(.strength) } }
    }

    private func detail(_ sport: WorkoutSport) -> String {
        if let program = engine.selectedProgram?.program, program.fits(sport) { return program.name }
        if sport == .strength { return tr("Séries et repos") }
        if sport == .run, let activeCourse {
            return activeCourse.title + " · " + Formatters.distance_string(meters: activeCourse.total)
        }
        return tr("Objectif libre")
    }

    /// Bannière de récupération après crash ou interruption système.
    private var recovery_banner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(tr("Séance non terminée"), systemImage: "exclamationmark.arrow.circlepath")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchTheme.time)
                .lineLimit(1).minimumScaleFactor(0.8)
            Button(tr("Récupérer")) { engine.recover_pending_snapshot() }.tint(WatchTheme.time)
            Button(tr("Ne pas la garder"), role: .destructive) { confirmsDiscard = true }
        }
        .font(.system(size: 15, weight: .medium)).buttonStyle(.bordered).controlSize(.small)
        .padding(10).background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog(tr("Supprimer la séance non terminée ?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button(tr("Supprimer"), role: .destructive) { engine.discard_pending_snapshot() }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }
}

/// Carte d'exercice : toucher la carte démarre, « … » ouvre ses options.
private struct SportCard: View {
    let sport: WorkoutSport
    let detail: String
    let start: () -> Void
    let showOptions: () -> Void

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
            .buttonStyle(.plain).accessibilityIdentifier("start-" + sport.rawValue)
            Button(action: showOptions) {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(WatchTheme.lime)
                    .frame(width: 34, height: 34).background(WatchTheme.lime.opacity(0.2), in: Circle())
                    // Toute la zone autour du rond répond : à côté, un toucher démarrerait la séance.
                    .padding(9).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Options, ") + sport.title).accessibilityIdentifier("options-" + sport.rawValue)
        }
    }
}

/// Options d'un exercice : séance guidée, puis les écrans qui seront affichés.
private struct SportOptionsView: View {
    @Environment(WorkoutEngine.self) private var engine
    let sport: WorkoutSport
    let detail: String
    let start: () -> Void

    var body: some View {
        List {
            Button(action: start) {
                Label {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(tr("Démarrer")).font(.headline)
                        Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                } icon: { Image(systemName: "play.fill").foregroundStyle(WatchTheme.lime) }
            }
            .accessibilityIdentifier("options-start")
            NavigationLink { ProgramListView(sport: sport) } label: {
                Label { Text(tr("Séances guidées")) } icon: { Image(systemName: "list.bullet.rectangle").foregroundStyle(WatchTheme.lime) }
            }
            .accessibilityIdentifier("guided-choice")
            if sport == .strength {
                NavigationLink { RestChoiceScreen() } label: { RestRow() }.accessibilityIdentifier("rest-choice")
            }
            Section {
                ForEach(engine.screens(for: sport)) { screen in
                    Label {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(screen.title)
                            if !screen.metrics.isEmpty {
                                Text(screen.metrics.map(\.title).joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    } icon: { Image(systemName: screen.kind.symbol).foregroundStyle(WatchTheme.lime) }
                }
            } header: {
                Text(tr("Écrans"))
            } footer: {
                Text(tr("À modifier sur l’iPhone : Réglages, puis Apple Watch."))
            }
        }
        .navigationTitle(tr("Options"))
    }
}

private struct RestRow: View {
    @AppStorage(WorkoutEngine.restKey) private var rest = 120
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Repos entre les séries"))
                Text(StrengthText.rest(rest)).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: "timer").foregroundStyle(WatchTheme.lime) }
    }
}

private struct RestChoiceScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { RestChoice { dismiss() } }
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
        .accessibilityLabel(tr(grouped: "Départ dans \(count). Touche pour démarrer maintenant.")).accessibilityAddTraits(.isButton)
        .task {
            withAnimation(.linear(duration: 3)) { progress = 0 }
            for value in [3, 2, 1] {
                withAnimation { count = value }
                StrongHaptic.tap.play()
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
