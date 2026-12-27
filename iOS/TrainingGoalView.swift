import SwiftUI
import iWorkoutShared

struct TrainingGoalsView: View {
    @State private var library = TrainingLibrary.shared
    private var goals: [TrainingRaceGoal] {
        (library.archive.goals ?? []).sorted { $0.date < $1.date }
    }
    var body: some View {
        ThemedList {
            NavigationLink {
                RacePreparationView(goal: TrainingRaceGoal(name: "Mon 10 km", meters: 10_000, seconds: 3000,
                    date: Calendar.current.date(byAdding: .weekOfYear, value: 8, to: Date()) ?? Date()))
            } label: { Label("Nouvel objectif", systemImage: "plus.circle.fill") }
            Section("Mes compétitions") {
                if goals.isEmpty { Text("Ajoute une course et choisis ton chrono cible.").foregroundStyle(IWTheme.textSecondary) }
                ForEach(goals) { goal in
                    NavigationLink {
                        RacePreparationView(goal: goal)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(goal.name).font(.headline)
                            Text(goal.date.formatted(date: .abbreviated, time: .shortened))
                            Text("\(Formatters.distance_string(meters: goal.meters)) · \(Formatters.duration_string(seconds: goal.seconds))")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                        }
                    }
                }
            }
        }.navigationTitle("Objectifs")
    }
}

private struct RacePreparationView: View {
    @State var goal: TrainingRaceGoal
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var library = TrainingLibrary.shared
    @State private var confirming = false
    @State private var removing = false
    @State private var now = Date()
    private var isSaved: Bool { library.archive.goals?.contains { $0.id == goal.id } == true }
    private var locked: Bool {
        library.events.contains { $0.raceGoalID == goal.id && $0.date > now && $0.watchScheduled }
    }
    private func replaceable(_ event: TrainingEvent) -> Bool {
        event.raceGoalID == goal.id && event.date > now && !event.watchScheduled && event.sessionID == nil
    }

    private var proposal: TrainingPreparation.Proposal? {
        TrainingPreparation.propose(goal: goal, runs: model.statistics_sessions,
            otherEvents: library.events.filter { !replaceable($0) },
            zones: model.settings.heartRateZones, now: now)
    }

    var body: some View {
        ThemedList {
            Section("Compétition") {
                TextField("Nom de l’objectif", text: $goal.name)
                DatePicker("Départ", selection: $goal.date)
                Picker("Distance", selection: $goal.meters) {
                    Text("5 km").tag(5000.0)
                    Text("10 km").tag(10000.0)
                    Text("15 km").tag(15000.0)
                    Text("Semi").tag(21097.5)
                    Text("Marathon").tag(42195.0)
                }
                TimeControl(label: "Chrono", value: $goal.seconds, bounds: 300...86400, increment: 60)
                LabeledContent("Chrono en secondes") {
                    TextField("Secondes", value: $goal.seconds, format: .number.grouping(.never))
                        .multilineTextAlignment(.trailing).keyboardType(.numberPad)
                }
                LabeledContent("Allure visée", value: Formatters.pace_string(sec_per_km: goal.pace))
                Stepper("\(Plural.text(goal.daysPerWeek, "sortie")) par semaine au plus", value: $goal.daysPerWeek, in: 1...3)
            }
            if locked {
                Text("Certaines séances futures sont synchronisées. Retire-les d’abord dans l’agenda pour réviser ce programme.").font(.footnote)
            } else if let proposal {
                Section("Proposition à partir des 28 derniers jours") {
                    LabeledContent("Sorties retenues", value: "\(proposal.recentCount)")
                    LabeledContent("Référence hebdomadaire", value: Formatters.duration_string(seconds: proposal.weeklySeconds))
                    Text(proposal.notice)
                    Button(isSaved ? "Actualiser mon calendrier" : "Ajouter à mon calendrier") { confirming = true }
                        .disabled(library.syncing)
                }
                Section("Aperçu · \(Plural.text(proposal.events.count, "séance"))") {
                    ForEach(proposal.events) { event in
                        VStack(alignment: .leading) {
                            Text(event.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            Text(event.program.name).font(.headline)
                            if let forecast = try? event.program.forecast(zones: event.zones) {
                                Text("\(Plural.text(forecast.steps.count, "étape")) · \(Formatters.duration_string(seconds: forecast.seconds))")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                    }
                }
            } else {
                Text("Choisis une date future, un nom et un chrono compatible avec la distance.")
            }
            Section("Comment la proposition s’adapte") {
                Text("À chaque actualisation, iWorkout utilise le plus petit volume entre les 7 derniers jours et la médiane des quatre semaines. La durée d’une sortie est plafonnée par la médiane récente et 90 minutes. L’allure de référence est la médiane des sorties.")
                Text("La proposition couvre les 12 dernières semaines avant la course. Elle laisse au moins un jour entre deux sorties, saute les créneaux occupés et réduit la durée de 40 % la dernière semaine. La compétition est exclue de ces plafonds.")
                Text("Ces choix de calendrier sont des règles de l’application. Le chrono est ton objectif personnel, sans garantie de faisabilité. L’envoi à la montre est optionnel depuis l’agenda.")
                Link("Repères du NHS sur la récupération entre sorties", destination: URL(string: "https://www.nhs.uk/better-health/get-active/get-running-with-couch-to-5k/couch-to-5k-running-plan/")!)
            }.font(.footnote).foregroundStyle(IWTheme.textSecondary)
            if isSaved {
                Button("Retirer cet objectif", role: .destructive) { removing = true }.disabled(locked || library.syncing)
            }
        }
        .navigationTitle("Préparation").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Enregistrer cet objectif et remplacer ses seules séances futures locales non associées ?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Appliquer au calendrier") { store(delete: false) }
        }
        .confirmationDialog("Retirer cet objectif et ses séances futures locales non associées ?",
                            isPresented: $removing, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) { store(delete: true) }
        }
        .alert("Calendrier", isPresented: .init(get: { library.error != nil }, set: { _ in library.error = nil })) {
            Button("Fermer") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    private func store(delete: Bool) {
        now = Date()
        let proposed = proposal
        guard !locked, delete || proposed != nil else { return }
        if library.update({ archive in
            var goals = archive.goals ?? []
            goals.removeAll { $0.id == goal.id }
            archive.events.removeAll(where: replaceable)
            if !delete, let proposed {
                goals.append(goal)
                archive.events += proposed.events
            }
            archive.goals = goals
        }) { dismiss() }
    }
}
