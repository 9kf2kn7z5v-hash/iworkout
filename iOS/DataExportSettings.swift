import SwiftUI
import iWorkoutShared

/// Réglages › Mes données : une archive ZIP de tout ce que l'app a enregistré.
struct DataExportSettings: View {
    private struct Archive: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @State private var archive: Archive?
    @State private var working = false
    @State private var failure: String?

    var body: some View {
        Section {
            Button(action: export) {
                HStack {
                    Label(working ? "Préparation de l’archive…" : "Exporter toutes mes données", systemImage: "square.and.arrow.up")
                        .foregroundStyle(IWTheme.accent)
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working)
            .accessibilityIdentifier("export-data")
            .sheet(item: $archive) { ShareSheet(url: $0.url) }
            .alert("Export impossible", isPresented: .init(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK") { failure = nil }
            } message: { Text(failure ?? "") }
        } header: {
            Text("Mes données")
        } footer: {
            Text("Séances iWorkout, journal, corrections, photos, parcours, équipement et réglages, dans un fichier ZIP. Les activités de Santé restent dans Santé. Ces données font aussi partie de la sauvegarde de l’iPhone, si elle est activée.")
        }
    }

    private func export() {
        working = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let preferences = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
                    return try DataExport.archive(preferences: preferences)
                }
            }.value
            working = false
            switch result {
            case .success(let url): archive = Archive(url: url)
            case .failure(let error): failure = "Aucune archive n’a été créée. " + error.localizedDescription
            }
        }
    }
}
