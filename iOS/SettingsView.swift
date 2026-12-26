import SwiftUI
import iWorkoutShared

/// Réglages (IW-UI-01) : Form natif organisé en six groupes — Préférences,
/// Zones cardiaques, Paramètres d'entraînement, Santé et autorisations,
/// Synchronisation et Informations application. Chaque modification est
/// persistée puis poussée immédiatement vers la montre.
struct SettingsView: View {
    @State private var confirmsLeftovers = false
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        NavigationStack {
            ThemedForm {
                AppearanceSettings()
                Section {
                    NavigationLink { WatchSettingsView() } label: { Label("Apple Watch", systemImage: "applewatch") }
                        .accessibilityIdentifier("watch-settings")
                } header: {
                    Text("Montre")
                } footer: {
                    Text("Choisis les écrans et les données affichés pendant tes exercices.")
                }
                Section {
                    NavigationLink { GearListView() } label: { Label("Chaussures, vélos et accessoires", systemImage: "shoe.2") }
                        .accessibilityIdentifier("gear-settings")
                } header: {
                    Text("Équipement")
                } footer: {
                    Text("Suis l’usure de tes chaussures et de tes vélos, et reçois une notification à la limite choisie.")
                }
                preferences_section
                heart_zones_section
                training_section
                health_section
                Section {
                    NavigationLink {
                        StravaConnectionView()
                    } label: {
                        Label { Text("Connexion Strava") } icon: { StravaMark().frame(width: 20, height: 20) }
                    }
                } header: {
                    Text("Services connectés")
                }
                WorkoutLiveSettings()
                MediaSettings()
                Section("Aide") {
                    NavigationLink { GuideLibrary() } label: { Label("Comprendre mes métriques", systemImage: "text.book.closed") }
                        .accessibilityIdentifier("guide-library")
                }
                sync_section
                DataExportSettings()
                about_section
            }
            .navigationTitle("Réglages")
        }
    }

    // MARK: - Préférences

    /// Système d'unités d'affichage (métrique : min/km + km/h ; impérial : min/mi + mph).
    private var preferences_section: some View {
        Section {
            Picker("Unités", selection: unit_system_binding) {
                ForEach(UnitSystem.allCases, id: \.self) { system in
                    Text(system.label).tag(system)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Préférences")
        } footer: {
            Text("Allure en min/km ou min/mi ; vitesse en km/h ou mph.")
        }
    }

    // MARK: - Zones cardiaques

    private var heart_zones_section: some View {
        Section {
            Button {
                recalculate_zones_task()
            } label: {
                Label("Recalculer avec les zones Apple", systemImage: "arrow.clockwise")
                    .foregroundStyle(IWTheme.accent)
            }
            // Position du tableau (0-based) : zone.index est 1-based et ne sert qu'à l'affichage.
            ForEach(Array(model.settings.heartRateZones.zones.enumerated()), id: \.element.index) { position, zone in
                zone_row(zone, position: position)
            }
        } header: {
            Text("Zones cardiaques")
        } footer: {
            Text((model.zoneRecalculationMessage ?? "Les zones Apple sont lues depuis Santé lorsqu’elles sont disponibles.") + " Les changements sont envoyés à la montre.")
        }
    }

    private func zone_row(_ zone: HeartRateZone, position: Int) -> some View {
        Stepper(value: zone_binding(position), in: 50...250, step: 1) {
            HStack {
                Circle()
                    .fill(zone_tint(zone.index))
                    .frame(width: 8, height: 8)
                Text(zone.name)
                Spacer()
                Text("\(Int(zone.upperBoundBpm)) bpm")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    /// Teinte de la zone dans la palette de la charte (Z1→Z5).
    private func zone_tint(_ index: Int) -> Color {
        var color = IWTheme.zoneColors[0]
        if index >= 1 && index <= IWTheme.zoneColors.count {
            color = IWTheme.zoneColors[index - 1]
        }
        return color
    }

    // MARK: - Paramètres d'entraînement

    /// Paramètres de l'estimation TRIMP (Banister) : FC de repos, FC maximale et sexe.
    private var training_section: some View {
        Section {
            Stepper(value: resting_hr_binding, in: 40...120, step: 1) {
                HStack {
                    Text("FC de repos")
                    Spacer()
                    Text("\(model.settings.restingHeartRateBpm) bpm")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Stepper(value: max_hr_binding, in: 120...220, step: 1) {
                HStack {
                    Text("FC maximale")
                    Spacer()
                    Text("\(model.settings.maxHeartRateBpm) bpm")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Picker("Sexe (constante Banister)", selection: trimp_gender_binding) {
                Text("Homme").tag(TrimpCalculator.Gender.male)
                Text("Femme").tag(TrimpCalculator.Gender.female)
            }
        } header: {
            Text("Paramètres d'entraînement")
        } footer: {
            Text("Servent à estimer la charge de tes séances. Les séances déjà analysées gardent leur valeur jusqu’à un nouveau calcul.")
        }
    }

    // MARK: - Santé et autorisations

    private var health_section: some View {
        Section {
            DetailRow(title: "HealthKit", value: healthkit_status)
                .task { await model.find_health_leftovers() }
            DetailRow(title: "VO2max (dernière mesure)", value: vo2max_status)
            if let age = model.healthAgeYears {
                DetailRow(title: "Âge déclaré", value: "\(age) ans")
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
            Button {
                request_health_access_task()
            } label: {
                Label("Demander les autorisations Santé", systemImage: "heart.text.square")
                    .foregroundStyle(IWTheme.accent)
            }
        } header: {
            Text("Santé et autorisations")
        } footer: {
            Text("iWorkout lit tes mesures de sport et de sommeil, et ta date de naissance. L’app n’écrit que tes séances et leur parcours.")
        }
    }

    private var healthkit_status: String {
        if HealthKitAuthorization.is_available() {
            return "Disponible"
        }
        return "Indisponible sur cet appareil"
    }

    private var vo2max_status: String {
        if let value = model.vo2maxMlPerKgMin {
            return "\(Formatters.number_string(value, decimals: 1)) mL/min/kg"
        }
        return "Non disponible"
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

    // MARK: - Synchronisation

    private var sync_section: some View {
        Section {
            DetailRow(title: "Mécanisme", value: "WatchConnectivity (automatique)")
            DetailRow(title: "Séances", value: "Transférées à la fin de chaque course")
            DetailRow(title: "Réglages", value: "Poussés à la montre à chaque changement")
        } header: {
            Text("Synchronisation")
        } footer: {
            Text("Pendant une séance, la montre envoie ses mesures à l’iPhone toutes les cinq secondes.")
        }
    }

    // MARK: - Informations application

    private var about_section: some View {
        Section {
            DetailRow(title: "Version", value: app_version)
            DetailRow(title: "Build", value: app_build)
            DetailRow(title: "Schéma de séance", value: "\(RunningSession.currentSchemaVersion)")
            LabeledContent("iWorkout") {
                Text("Course & récupération, Apple Watch")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Informations application")
        }
    }

    private var app_version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        if let version {
            return version
        }
        return "--"
    }

    private var app_build: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        if let build {
            return build
        }
        return "--"
    }

    // MARK: - Liaisons

    private var resting_hr_binding: Binding<Int> {
        Binding(
            get: { self.model.settings.restingHeartRateBpm },
            set: { newValue in
                self.apply_setting { $0.restingHeartRateBpm = newValue }
            }
        )
    }

    private var max_hr_binding: Binding<Int> {
        Binding(
            get: { self.model.settings.maxHeartRateBpm },
            set: { newValue in
                self.apply_setting { $0.maxHeartRateBpm = newValue }
            }
        )
    }

    private var trimp_gender_binding: Binding<TrimpCalculator.Gender> {
        Binding(
            get: { self.model.settings.trimpGender },
            set: { newValue in
                self.apply_setting { $0.trimpGender = newValue }
            }
        )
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

    /// Relance le calcul des zones depuis l'âge déclaré dans l'app Santé.
    private func recalculate_zones_task() {
        Task {
            await model.recalculate_zones_from_health()
        }
    }

    /// Liaison à la borne d'une zone, avec écrêtage pour garder l'ordre croissant.
    private func zone_binding(_ position: Int) -> Binding<Double> {
        Binding(
            get: { self.model.settings.heartRateZones.zones[position].upperBoundBpm },
            set: { newValue in
                self.apply_zone_bound(position: position, value: newValue)
            }
        )
    }

    private func apply_zone_bound(position: Int, value: Double) {
        var newSettings = model.settings
        var zones = newSettings.heartRateZones.zones
        var target = value
        if position > 0 {
            target = max(target, zones[position - 1].upperBoundBpm + 1)
        }
        if position < zones.count - 1 {
            target = min(target, zones[position + 1].upperBoundBpm - 1)
        }
        zones[position].upperBoundBpm = target
        newSettings.heartRateZones = HeartRateZones(zones: zones)
        model.save_settings(newSettings)
    }
}
