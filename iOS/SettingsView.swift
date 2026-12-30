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
                        Text(tr("Actualisation en arrière-plan désactivée")).foregroundStyle(IWTheme.textPrimary)
                        Text(tr("Active-la dans les réglages de l’iPhone pour que ta nuit soit à jour dans le widget dès le réveil."))
                            .font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }
                } icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            .accessibilityIdentifier("background-refresh-off")
        }
    }
}

/// Réglages, dans l'ordre voulu par l'utilisateur : profil, Santé, zones cardiaques, Strava ; puis les préférences, le matériel et les données.
/// Les lignes n'ont pas d'icône : seul l'avertissement en a une.
/// Chaque modification est enregistrée puis envoyée aussitôt à la montre.
struct SettingsView: View {
    @State private var confirmsLeftovers = false
    @State private var needsBackgroundRefresh = false
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        NavigationStack {
            ThemedForm {
                if needsBackgroundRefresh { BackgroundRefreshNotice() }
                Section {
                    ProfileRow()
                    if HealthKitAuthorization.is_available() { HealthAccessRow() }
                    heart_row
                    NavigationLink { StravaConnectionView() } label: {
                        Text("Strava")
                    }
                } footer: {
                    Text(tr("Santé ouvre iWorkout dans les réglages de l’iPhone. Touche ensuite Santé pour changer les accès."))
                }
                preferences_section
                equipment_section
                health_section
                DataExportSettings()
                Section(tr("Aide")) {
                    NavigationLink { GuideLibrary() } label: { Text(tr("Comprendre mes métriques")) }
                        .accessibilityIdentifier("guide-library")
                }
                about_section
            }
            .navigationTitle(tr("Réglages"))
            .onAppear { needsBackgroundRefresh = BackgroundRefreshNotice.isNeeded }
            .task { await model.find_health_leftovers() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.backgroundRefreshStatusDidChangeNotification)) { _ in
                needsBackgroundRefresh = BackgroundRefreshNotice.isNeeded
            }
        }
    }

    // MARK: - Montre et équipement

    private var equipment_section: some View {
        Section {
            NavigationLink { WatchSettingsView() } label: { Text("Apple Watch") }
                .accessibilityIdentifier("watch-settings")
            NavigationLink { GearListView() } label: { Text(tr("Chaussures, vélos et accessoires")) }
                .accessibilityIdentifier("gear-settings")
        } header: {
            Text(tr("Montre et équipement"))
        } footer: {
            Text(tr("Les écrans affichés pendant tes exercices, et l’usure de ton équipement."))
        }
    }

    // MARK: - Zones cardiaques

    private var heart_row: some View {
        NavigationLink { HeartProfileSettings() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Zones et profil cardiaque"))
                Text(tr(grouped: "Repos \(model.settings.restingHeartRateBpm) · maximum \(model.settings.maxHeartRateBpm) bpm"))
                    .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
        }
        .accessibilityIdentifier("heart-settings")
    }

    // MARK: - Préférences

    private var preferences_section: some View {
        Section {
            Picker(selection: language_binding) {
                Text(tr("Système")).tag(String?.none)
                ForEach(AppLanguage.allCases, id: \.self) { Text($0.name).tag(Optional($0.rawValue)) }
            } label: { Text(tr("Langue")) }
                .pickerStyle(.menu).accessibilityIdentifier("language-choice")
            Picker(selection: unit_system_binding) {
                ForEach(UnitSystem.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: { Text(tr("Unités")) }
                .pickerStyle(.menu).accessibilityIdentifier("units-choice")
            WorkoutLiveRow()
            AppearanceRow()
            MusicAccessRow()
            SpotifyRow()
        } header: {
            Text(tr("Préférences"))
        } footer: {
            Text(tr("Écran verrouillé : ouvre iWorkout au début de la course. App Musique : les titres joués par l’iPhone ou la montre s’ajoutent à tes séances."))
        }
    }

    // MARK: - Santé

    /// Outils rares : la section n'existe que s'il y a quelque chose à faire.
    @ViewBuilder private var health_section: some View {
        let count = model.health_leftovers.count, repairs = AdminAccess.isGranted && HealthKitAuthorization.is_available()
        if count > 0 || repairs {
            Section(tr("Outils Santé")) {
                if count > 0 {
                    Button(role: .destructive) { confirmsLeftovers = true } label: {
                        Text(tr(grouped: "Effacer de Santé \(count) séance\(count > 1 ? "s" : "") déjà supprimée\(count > 1 ? "s" : "")"))
                    }
                    .accessibilityIdentifier("erase-leftovers")
                    .confirmationDialog(tr("Effacer de Santé et de Forme ?"), isPresented: $confirmsLeftovers, titleVisibility: .visible) {
                        Button(tr("Effacer définitivement"), role: .destructive) { Task { await model.erase_health_leftovers() } }
                        Button(tr("Annuler"), role: .cancel) {}
                    } message: { Text(tr("Ce sont les séances que tu as supprimées d’iWorkout et dont la copie est restée dans Santé.")) }
                }
                if repairs {
                    NavigationLink { WorkoutRepairView { await model.reload_sessions() } } label: {
                        Text(tr("Corriger les séances pour les autres apps"))
                    }
                    .accessibilityIdentifier("repair-workouts")
                }
            }
        }
    }

    // MARK: - À propos

    private var about_section: some View {
        Section {
            MetricRow(tr("Version"), value: Self.version).accessibilityIdentifier("app-version")
        } header: {
            Text(tr("À propos"))
        } footer: {
            Text(tr("La montre envoie chaque séance à l’iPhone dès qu’elle se termine, et reçoit tes réglages à chaque changement."))
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?", build = info["CFBundleVersion"] as? String ?? "?"
        let revision = (info["IWorkoutGitRevision"] as? String).flatMap { $0 == "unknown" ? nil : $0 }.map { " · \($0)" } ?? ""
        return "\(version) (\(build))\(revision)"
    }

    // MARK: - Liaisons

    private var language_binding: Binding<String?> {
        Binding(get: { model.settings.language }, set: { value in apply_setting { $0.language = value } })
    }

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
