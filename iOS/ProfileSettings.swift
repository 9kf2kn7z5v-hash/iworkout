import SwiftUI
import iWorkoutShared

/// Ligne « Profil » des réglages, avec le sexe et l'âge en résumé.
struct ProfileRow: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        NavigationLink { ProfileSettings() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Profil"))
                Text([model.settings.trimpGender.title, model.ageYears.map { tr("\($0) ans") }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .accessibilityIdentifier("profile-settings")
    }
}

/// Sexe et âge, lus dans Santé. Ils se règlent ici seulement quand Santé ne les donne pas.
struct ProfileSettings: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedForm {
            Section {
                if let sex = model.healthSex {
                    MetricRow(tr("Sexe"), value: sex.title).accessibilityIdentifier("profile-sex")
                } else {
                    Picker(tr("Sexe"), selection: Binding(get: { model.settings.trimpGender }, set: { value in change { $0.trimpGender = value } })) {
                        ForEach(TrimpCalculator.Gender.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("profile-sex")
                }
                if let age = model.healthAgeYears {
                    MetricRow(tr("Âge"), value: tr("\(age) ans")).accessibilityIdentifier("profile-age")
                } else {
                    Picker(tr("Année de naissance"), selection: Binding(get: { model.settings.birthYear }, set: { value in change { $0.birthYear = value } })) {
                        Text(tr("Non renseignée")).tag(Int?.none)
                        ForEach(Self.years, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
                    }
                    .accessibilityIdentifier("profile-age")
                }
            } footer: {
                Text(source + tr(" Le sexe compte dans la charge de tes séances, l’âge dans l’estimation de ta FC maximale."))
            }
            Section {
                MannequinPicker()
            } footer: {
                Text(tr("Le mannequin montre les muscles travaillés en musculation, sur l’iPhone et sur la montre."))
            }
        }
        .navigationTitle(tr("Profil")).navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh_profile(asking: true) }
    }

    private static let years: [Int] = {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        return Array((year - 100...year - 10).reversed())
    }()

    private var source: String {
        switch (model.healthSex, model.healthAgeYears) {
        case (.some, .some): tr("Lus dans Santé. Pour les corriger : app Santé, ta photo, puis Détails de santé.")
        case (.some, nil): tr("Le sexe est lu dans Santé, qui ne donne pas ta date de naissance.")
        case (nil, .some): tr("L’âge est lu dans Santé, qui ne donne pas ton sexe.")
        case (nil, nil): tr("Santé ne donne ni ton sexe ni ta date de naissance : choisis-les ici.")
        }
    }

    private func change(_ mutation: (inout AppSettings) -> Void) {
        var settings = model.settings
        mutation(&settings)
        if settings != model.settings { model.save_settings(settings) }
    }
}

extension TrimpCalculator.Gender {
    var title: String { self == .male ? tr("Homme") : tr("Femme") }
}
