import SwiftUI
import HealthKit
import WorkoutKit

/// Création d'une séance structurée et envoi natif à l'app Exercice de l'Apple Watch.
struct WorkoutPlannerView: View {
    @State private var name = "Fractionné"
    @State private var warmupMinutes = 15
    @State private var workMinutes = 4
    @State private var recoveryMinutes = 2
    @State private var repeats = 5
    @State private var cooldownMinutes = 10
    @State private var plannedDate = Date().addingTimeInterval(3600)
    @State private var status: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Séance") {
                    TextField("Nom", text: $name)
                    DatePicker("Programmer", selection: $plannedDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
                Section("Structure") {
                    Stepper("Échauffement · \(warmupMinutes) min", value: $warmupMinutes, in: 0...60)
                    Stepper("Effort · \(workMinutes) min", value: $workMinutes, in: 1...60)
                    Stepper("Récupération · \(recoveryMinutes) min", value: $recoveryMinutes, in: 1...30)
                    Stepper("Répétitions · \(repeats)", value: $repeats, in: 1...30)
                    Stepper("Retour au calme · \(cooldownMinutes) min", value: $cooldownMinutes, in: 0...60)
                    LabeledContent("Durée prévue", value: duration_label)
                }
                Section {
                    Button {
                        Task { await schedule_workout() }
                    } label: {
                        HStack {
                            Spacer()
                            if isWorking { ProgressView() }
                            else { Label("Programmer sur l’Apple Watch", systemImage: "applewatch") }
                            Spacer()
                        }
                    }
                    .disabled(isWorking || workMinutes < 1)
                } footer: {
                    Text("La séance sera envoyée à l’app Exercice. WorkoutKit gère les étapes et les alertes de transition.")
                }
                if let status {
                    Section("État") { Text(status).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Entraînement")
        }
    }

    private var duration_label: String {
        let total = warmupMinutes + repeats * workMinutes + max(0, repeats - 1) * recoveryMinutes + cooldownMinutes
        return "\(total) min"
    }

    @MainActor
    private func schedule_workout() async {
        isWorking = true
        defer { isWorking = false }
        guard WorkoutScheduler.isSupported else {
            status = "La programmation Apple Watch n’est pas disponible sur cet appareil."
            return
        }
        let scheduler = WorkoutScheduler.shared
        let authorization = await scheduler.requestAuthorization()
        guard authorization == .authorized else {
            status = "Autorisation WorkoutKit refusée ou indisponible."
            return
        }
        let warmup = warmupMinutes > 0 ? WorkoutStep(goal: .time(Double(warmupMinutes * 60), .seconds)) : nil
        let work = IntervalStep(.work, step: WorkoutStep(goal: .time(Double(workMinutes * 60), .seconds)))
        let recovery = IntervalStep(.recovery, step: WorkoutStep(goal: .time(Double(recoveryMinutes * 60), .seconds)))
        let block = IntervalBlock(steps: [work, recovery], iterations: repeats - 1)
        let finalWork = IntervalBlock(steps: [work], iterations: 1)
        let cooldown = cooldownMinutes > 0 ? WorkoutStep(goal: .time(Double(cooldownMinutes * 60), .seconds)) : nil
        let workout = CustomWorkout(activity: .running, location: .outdoor, displayName: name,
                                    warmup: warmup, blocks: [block, finalWork], cooldown: cooldown)
        let plan = WorkoutPlan(.custom(workout))
        var components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: plannedDate)
        components.calendar = Calendar.current
        await scheduler.schedule(plan, at: components)
        status = "« \(name) » programmé dans Exercice pour \(plannedDate.formatted(date: .abbreviated, time: .shortened))."
    }
}
