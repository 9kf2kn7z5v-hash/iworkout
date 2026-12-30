import SwiftUI
import iWorkoutShared

/// Réglages > Santé : corriger les séances que d'autres apps n'arrivent pas à ouvrir.
struct WorkoutRepairView: View {
    @State private var repair = WorkoutRepair()
    @State private var erasing: WorkoutRepair.Item?
    let onChange: () async -> Void

    var body: some View {
        List {
            Section {
                if repair.items.isEmpty {
                    if repair.hasFailed && !repair.isWorking {
                        Button { Task { await repair.search() } } label: { Label(tr("Réessayer"), systemImage: "arrow.clockwise") }
                    } else if repair.hasSearched && !repair.isWorking {
                        Label(tr("Aucune séance à corriger"), systemImage: "checkmark.circle").accessibilityIdentifier("repair-none")
                    } else {
                        HStack(spacing: 10) { ProgressView(); Text(tr("Recherche dans Santé…")) }
                    }
                }
                ForEach(repair.items) { row($0) }
            } header: {
                if repair.hasSearched { Text(tr(grouped: "\(repair.checked) séance\(repair.checked > 1 ? "s" : "") iWorkout vérifiée\(repair.checked > 1 ? "s" : "")")) }
            } footer: {
                Text(tr("Une mesure de course commence avant le départ de ces séances, ce qui peut gêner d’autres apps comme HealthFit. iWorkout ajoute dans Santé une copie corrigée. Ouvre-la dans l’autre app, puis choisis laquelle garder : en attendant, la séance apparaît deux fois."))
            }
        }
        .navigationTitle(tr("Corriger les séances"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            #if DEBUG && targetEnvironment(simulator)
            await WorkoutRepair.seed()
            #endif
            await repair.search()
        }
        .alert(tr("Correction impossible"), isPresented: Binding(get: { repair.message != nil }, set: { if !$0 { repair.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(repair.message ?? "") }
        .confirmationDialog(tr("Effacer l’originale de Santé ?"), isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } }),
                            titleVisibility: .visible, presenting: erasing) { item in
            Button(tr("Effacer l’originale"), role: .destructive) { Task { await repair.keep_copy(item); await onChange() } }
            Button(tr("Annuler"), role: .cancel) {}
        } message: { _ in Text(tr("La copie corrigée la remplace dans Santé et dans Forme. Ce choix est définitif.")) }
    }

    private func row(_ item: WorkoutRepair.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.start.text(date: .long, time: .shortened)).font(.headline)
                Text([tr(stored: item.activity), item.meters.map { "\(Formatters.number_string($0 / 1_000, decimals: 2)) km" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
            if item.copy == nil {
                Button(tr("Créer la copie corrigée")) { Task { await repair.make_copy(item) } }
                    .buttonStyle(.borderedProminent)
            } else {
                Label(tr("Copie corrigée ajoutée"), systemImage: "checkmark.circle.fill").font(.subheadline)
                HStack {
                    Button(tr("Garder la copie")) { erasing = item }.buttonStyle(.borderedProminent)
                    Button(tr("Effacer la copie"), role: .destructive) { Task { await repair.remove_copy(item) } }.buttonStyle(.bordered)
                }
            }
        }
        .disabled(repair.isWorking)
        .padding(.vertical, 4)
    }
}
