import SwiftUI
import iWorkoutShared

/// Réglages (IW-UI-01) : Form natif organisé en six groupes — Préférences,
/// Zones cardiaques, Paramètres d'entraînement, Santé et autorisations,
/// Synchronisation et Informations application. Chaque modification est
/// persistée puis poussée immédiatement vers la montre.
struct SettingsView: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        NavigationStack {
            Form {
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
                sync_section
                about_section
            }
            .scrollContentBackground(.hidden)
            .screen_background()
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
            Text("Allure en min/km ou min/mi ; vitesse en km/h ou mph. La conversion est exacte (1 mi = 1,609344 km).")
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
            Text("Utilisés pour l'estimation de la charge cardiovasculaire (Banister). Pas des valeurs médicales ; les séances déjà analysées sont recalculées manuellement.")
        }
    }

    // MARK: - Santé et autorisations

    private var health_section: some View {
        Section {
            DetailRow(title: "HealthKit", value: healthkit_status)
            DetailRow(title: "VO2max (dernière mesure)", value: vo2max_status)
            if let age = model.healthAgeYears {
                DetailRow(title: "Âge déclaré", value: "\(age) ans")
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
            Text("Lecture : FC, distance, énergie, puissance, foulée, VO2max, sommeil, HRV, respiration, SpO2 et date de naissance. Écriture : la séance elle-même (HKWorkout).")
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
            Text("La montre publie un instantané toutes les ~5 s pendant la course ; l'iPhone répond aux demandes d'analyse par séance.")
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

    /// Texte d'état de l'âge utilisé pour le calcul des zones.
    private var age_footer_text: String {
        var text = "Âge indisponible dans l'app Santé."
        if let age = model.healthAgeYears {
            text = "Âge utilisé : \(age) ans (app Santé)."
        }
        return text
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
