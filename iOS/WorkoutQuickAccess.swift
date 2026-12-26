import ActivityKit
import AppIntents
import SwiftUI
import iWorkoutShared

enum WorkoutDestination: String, AppEnum, Identifiable, Sendable {
    case training, routes, journal, live, gear
    var id: String { rawValue }
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Outil" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.training: "Entraînements", .routes: "Parcours", .journal: "Journal", .live: "Suivi live", .gear: "Chaussures et vélos"]
    }
}

@Observable @MainActor private final class WorkoutAccess {
    static let shared = WorkoutAccess()
    var destination: WorkoutDestination?
    /// Le widget ne reçoit pas les anneaux : seul Santé peut rendre cet accès.
    var asksForRings = false
}

extension WorkoutDestination {
    /// Ouvre l'outil par-dessus l'écran affiché.
    @MainActor func open() { WorkoutAccess.shared.destination = self }
}

struct ShowWorkoutTool: AppIntent {
    static var title: LocalizedStringResource { "Ouvrir un outil iWorkout" }
    static var openAppWhenRun: Bool { true }
    @available(iOS 26, *)
    static var supportedModes: IntentModes { .foreground }
    @Parameter(title: "Outil") var tool: WorkoutDestination

    @MainActor func perform() async throws -> some IntentResult {
        WorkoutAccess.shared.destination = tool
        return .result()
    }
}

struct CalculateWorkoutPace: AppIntent {
    static var title: LocalizedStringResource { "Calculer mon allure cible" }
    @Parameter(title: "Distance en kilomètres", inclusiveRange: (0.1, 1000.0)) var kilometers: Double
    @Parameter(title: "Durée en minutes", inclusiveRange: (0.1, 14400.0)) var minutes: Double
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        guard (0.1...1000).contains(kilometers), (0.1...14400).contains(minutes) else {
            throw $kilometers.needsValueError("Indique une distance et une durée positives.")
        }
        let value = Formatters.pace_string(sec_per_km: minutes * 60 / kilometers)
        return .result(value: value, dialog: "Allure moyenne à tenir · \(value)")
    }
}

struct WorkoutShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowWorkoutTool(), phrases: [
            "Ouvre \(\.$tool) dans \(.applicationName)",
            "Ouvre un outil dans \(.applicationName)"
        ], shortTitle: "Mes outils", systemImageName: "figure.run")
        AppShortcut(intent: CalculateWorkoutPace(), phrases: [
            "Calcule mon allure avec \(.applicationName)"
        ], shortTitle: "Allure cible", systemImageName: "stopwatch")
    }
}

private struct WorkoutEntryModifier: ViewModifier {
    @State private var access = WorkoutAccess.shared
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("showRunOnLockScreen") private var liveEnabled = false

    func body(content: Content) -> some View {
        @Bindable var router = access
        content
            .onOpenURL { url in
                if url.scheme == "iworkout-action", url.host == "rings" { access.asksForRings = true; return }
                if url.scheme == "iworkout-action", url.host == "sleep" {
                    access.destination = nil
                    HomeRouter.shared.target = .sleep
                    return
                }
                guard url.scheme == "iworkout-action", let name = url.host,
                      let tool = WorkoutDestination(rawValue: name) else { return }
                access.destination = tool
            }
            .alert("Autoriser les anneaux", isPresented: $router.asksForRings) {
                Button("Ouvrir Santé") { if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) } }
                Button("Plus tard", role: .cancel) {}
            } message: {
                Text("Dans Santé, touche ta photo de profil, puis Apps, puis iWorkout, et active « Activité ». Le widget se remplit ensuite tout seul.")
            }
            .sheet(item: $router.destination) { destination in
                NavigationStack {
                    Group {
                        switch destination {
                        case .training: TrainingPlannerView()
                        case .routes: RouteWorkshop(session: nil)
                        case .journal: JournalView(session: nil)
                        case .live: LiveSessionView()
                        case .gear: GearListView()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fermer") { access.destination = nil }
                        }
                    }
                }
            }
            .onChange(of: model.liveSnapshot) { reconcile() }
            .onChange(of: liveEnabled) { reconcile() }
            .onChange(of: scenePhase, initial: true) { reconcile() }
    }

    private func reconcile() {
        let snapshot = model.liveSnapshot
        let units = model.settings.unitSystem
        let enabled = liveEnabled
        let foreground = scenePhase == .active
        Task {
            await RunLiveManager.shared.refresh(snapshot, enabled: enabled, foreground: foreground, units: units)
        }
    }
}

extension View {
    func workoutQuickAccess() -> some View { modifier(WorkoutEntryModifier()) }
}

struct WorkoutLiveSettings: View {
    @AppStorage("showRunOnLockScreen") private var enabled = false
    @State private var manager = RunLiveManager.shared

    var body: some View {
        Section {
            Toggle("Suivi sur l’écran verrouillé", isOn: $enabled)
            if let message = manager.issue, enabled {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Activités en direct")
        } footer: {
            Text("Ouvre iWorkout au début de la course. La durée, la distance et l’allure de la montre peuvent être visibles sur l’écran verrouillé et la Dynamic Island. Le dernier relevé est signalé comme ancien après 45 secondes sans mise à jour. Aucun tracé ni relevé cardiaque n’est transmis au widget.")
        }
    }
}

@Observable @MainActor private final class RunLiveManager {
    static let shared = RunLiveManager()
    private var generation = 0
    private var started: UUID?
    private(set) var issue: String?

    func refresh(_ snapshot: LiveSessionSnapshot?, enabled: Bool, foreground: Bool, units: UnitSystem) async {
        generation += 1
        let request = generation
        let running = Activity<RunLiveAttributes>.activities
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            issue = enabled ? "Les activités en direct sont désactivées dans les réglages système." : nil
            started = nil
            for activity in running { await Self.end(activity.id) }
            return
        }
        issue = nil
        let now = Date()
        for activity in running {
            let replaced = snapshot.map { $0.sessionID != activity.attributes.runID && $0.state != "ended" } ?? false
            let ended = snapshot?.state == "ended" && snapshot?.sessionID == activity.attributes.runID
            let obsolete = now.timeIntervalSince(activity.content.state.sampleDate) >= 300
                && (snapshot == nil || now.timeIntervalSince(snapshot?.timestamp ?? .distantPast) >= 300)
            if replaced || ended || obsolete {
                if activity.attributes.runID == started { started = nil }
                await Self.end(activity.id)
            }
        }
        guard request == generation, let snapshot, snapshot.state == "running" || snapshot.state == "paused",
              (-5...45).contains(now.timeIntervalSince(snapshot.timestamp)) else { return }

        let distance = units == .imperial ? Formatters.distance_string_imperial(meters: snapshot.distanceMeters)
                                           : Formatters.distance_string(meters: snapshot.distanceMeters)
        let state = RunLiveAttributes.ContentState(sampleDate: snapshot.timestamp,
            elapsed: Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds), distance: distance,
            pace: snapshot.currentPaceSecPerKm.map { Formatters.pace_string(sec_per_km: $0, unitSystem: units) },
            paused: snapshot.isPaused)
        let content = ActivityContent(state: state, staleDate: snapshot.timestamp.addingTimeInterval(45))
        if let activity = running.first(where: { $0.attributes.runID == snapshot.sessionID }) {
            started = snapshot.sessionID
            guard activity.content.state.sampleDate < snapshot.timestamp else { return }
            await Self.update(activity.id, with: content)
        } else if foreground && started != snapshot.sessionID {
            // Si la carte a été balayée, ne pas la recréer à chaque point reçu.
            do {
                _ = try Activity<RunLiveAttributes>.request(attributes: .init(runID: snapshot.sessionID), content: content)
                started = snapshot.sessionID
            } catch {
                issue = "Impossible d’afficher le suivi. \(error.localizedDescription)"
            }
        }
    }

    // `Activity` n'est pas Sendable : l'instance est relue par son identifiant
    // dans le contexte non isolé qui l'utilise, au lieu d'y être transférée
    // depuis le MainActor (Swift 6 strict).

    nonisolated private static func end(_ id: Activity<RunLiveAttributes>.ID) async {
        guard let activity = Activity<RunLiveAttributes>.activities.first(where: { $0.id == id }) else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    nonisolated private static func update(_ id: Activity<RunLiveAttributes>.ID,
                                           with content: ActivityContent<RunLiveAttributes.ContentState>) async {
        guard let activity = Activity<RunLiveAttributes>.activities.first(where: { $0.id == id }) else { return }
        await activity.update(content)
    }
}
