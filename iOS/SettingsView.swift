import SwiftUI
import iWorkoutShared

/// Sans « Actualiser en arrière-plan », Santé ne peut pas réveiller l'app quand la nuit arrive de la montre.
private struct BackgroundRefreshNotice: View {
    @Environment(\.openURL) private var openURL

    static var isNeeded: Bool { !LaunchArguments.is_demo_mode && UIApplication.shared.backgroundRefreshStatus == .denied }

    var body: some View {
        Section {
            Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Actualisation en arrière-plan désactivée").foregroundStyle(IWTheme.textPrimary)
                        Text("Active-la dans les réglages de l’iPhone pour que ta nuit soit à jour dans le widget dès le réveil.")
                            .font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }
                } icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            .accessibilityIdentifier("background-refresh-off")
        }
    }
}

/// Réglages : le matériel, l'entraînement, l'apparence, puis la santé, les services et les données.
/// Chaque modification est enregistrée puis envoyée aussitôt à la montre.
struct SettingsView: View {
    @State private var confirmsLeftovers = false
    @State private var needsBackgroundRefresh = false
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        NavigationStack {
            ThemedForm {
                if needsBackgroundRefresh { BackgroundRefreshNotice() }
                equipment_section
                training_section
                WorkoutLiveSettings()
                MediaSettings()
                AppearanceSettings()
                health_section
                Section("Services connectés") {
                    NavigationLink {
                        StravaConnectionView()
                    } label: {
                        Label { Text("Strava") } icon: { StravaMark().frame(width: 20, height: 20) }
                    }
                }
                DataExportSettings()
                Section("Aide") {
                    NavigationLink { GuideLibrary() } label: { Label("Comprendre mes métriques", systemImage: "text.book.closed") }
                        .accessibilityIdentifier("guide-library")
                }
                about_section
            }
            .navigationTitle("Réglages")
            .onAppear { needsBackgroundRefresh = BackgroundRefreshNotice.isNeeded }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.backgroundRefreshStatusDidChangeNotification)) { _ in
                needsBackgroundRefresh = BackgroundRefreshNotice.isNeeded
            }
        }
    }

    // MARK: - Montre et équipement

    private var equipment_section: some View {
        Section {
            NavigationLink { WatchSettingsView() } label: { Label("Apple Watch", systemImage: "applewatch") }
                .accessibilityIdentifier("watch-settings")
            NavigationLink { GearListView() } label: { Label("Chaussures, vélos et accessoires", systemImage: "shoe.2") }
                .accessibilityIdentifier("gear-settings")
        } header: {
            Text("Montre et équipement")
        } footer: {
            Text("Les écrans affichés pendant tes exercices, et l’usure de ton équipement.")
        }
    }

    // MARK: - Entraînement

    private var training_section: some View {
        Section {
            NavigationLink { HeartProfileSettings() } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zones et profil cardiaque")
                        Text("Repos \(model.settings.restingHeartRateBpm) · maximum \(model.settings.maxHeartRateBpm) bpm")
                            .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                    }
                } icon: { Image(systemName: "heart.circle") }
            }
            .accessibilityIdentifier("heart-settings")
            Picker("Unités", selection: unit_system_binding) {
                ForEach(UnitSystem.allCases, id: \.self) { system in
                    Text(system.label).tag(system)
                }
            }
            .pickerStyle(.segmented)
            MannequinPicker()
        } header: {
            Text("Entraînement")
        } footer: {
            Text("Kilomètres et min/km, ou miles et min/mi. Le mannequin montre les muscles travaillés en musculation.")
        }
    }

    // MARK: - Santé et autorisations

    private var health_section: some View {
        Section {
            if !HealthKitAuthorization.is_available() { Text("Santé n’est pas disponible sur cet appareil.") }
            MetricRow("Dernière VO₂max", value: vo2max_status).monospacedDigit()
                .task { await model.find_health_leftovers() }
            if let age = model.healthAgeYears {
                MetricRow("Âge déclaré", value: "\(age) ans")
            }
            Toggle(isOn: Binding(get: { model.hides_removed }, set: { model.hides_removed = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Masquer les séances supprimées de Santé")
                    Text(model.removed.isEmpty ? "Aucune pour le moment." : "\(model.removed.count) concernée\(model.removed.count > 1 ? "s" : "") · les fichiers sont conservés.")
                        .font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .accessibilityIdentifier("hide-removed")
            if !model.health_leftovers.isEmpty {
                let count = model.health_leftovers.count
                Button(role: .destructive) { confirmsLeftovers = true } label: {
                    Label("Effacer de Santé \(count) séance\(count > 1 ? "s" : "") déjà supprimée\(count > 1 ? "s" : "")", systemImage: "trash")
                }
                .accessibilityIdentifier("erase-leftovers")
                .confirmationDialog("Effacer de Santé et de Forme ?", isPresented: $confirmsLeftovers, titleVisibility: .visible) {
                    Button("Effacer définitivement", role: .destructive) { Task { await model.erase_health_leftovers() } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("Ce sont les séances que tu as supprimées d’iWorkout et dont la copie est restée dans Santé.") }
            }
            if HealthKitAuthorization.is_available() {
                NavigationLink { WorkoutRepairView { await model.reload_sessions() } } label: {
                    Label("Corriger les séances pour les autres apps", systemImage: "wrench.and.screwdriver")
                }
                .accessibilityIdentifier("repair-workouts")
            }
            Button {
                request_health_access_task()
            } label: {
                Label("Demander les autorisations Santé", systemImage: "heart.text.square")
                    .foregroundStyle(IWTheme.accent)
            }
        } header: {
            Text("Santé")
        } footer: {
            Text("iWorkout lit tes mesures de sport et de sommeil, et ta date de naissance. L’app écrit tes séances et leur parcours, et réécrit les mesures d’une séance que tu corriges.")
        }
    }

    private var vo2max_status: String {
        if let value = model.vo2maxMlPerKgMin {
            return "\(Formatters.number_string(value, decimals: 1)) mL/min/kg"
        }
        return "Aucune"
    }

    /// Relance la demande d'autorisations HealthKit (sans effet si déjà accordées).
    private func request_health_access_task() {
        Task {
            do {
                try await HealthKitAuthorization.request_access()
            } catch {
                // Refus ou indisponible : l'état reste affiché tel quel.
            }
        }
    }

    // MARK: - À propos

    private var about_section: some View {
        Section {
            MetricRow("Version", value: Self.version).accessibilityIdentifier("app-version")
        } header: {
            Text("À propos")
        } footer: {
            Text("La montre envoie chaque séance à l’iPhone dès qu’elle se termine, et reçoit tes réglages à chaque changement.")
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?", build = info["CFBundleVersion"] as? String ?? "?"
        let revision = (info["IWorkoutGitRevision"] as? String).flatMap { $0 == "unknown" ? nil : $0 }.map { " · \($0)" } ?? ""
        return "\(version) (\(build))\(revision)"
    }

    // MARK: - Liaisons

    private var unit_system_binding: Binding<UnitSystem> {
        Binding(
            get: { self.model.settings.unitSystem },
            set: { newValue in
                self.apply_setting { $0.unitSystem = newValue }
            }
        )
    }

    /// Applique une modification aux paramètres puis persiste et pousse vers la montre.
    private func apply_setting(_ mutation: (inout AppSettings) -> Void) {
        var newSettings = model.settings
        mutation(&newSettings)
        model.save_settings(newSettings)
    }
}
