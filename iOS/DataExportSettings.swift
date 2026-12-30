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
                    Text(working ? tr("Préparation de l’archive…") : tr("Exporter toutes mes données"))
                        .foregroundStyle(IWTheme.accent)
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working)
            .accessibilityIdentifier("export-data")
            .sheet(item: $archive) { ShareSheet(url: $0.url) }
            .alert(tr("Export impossible"), isPresented: .init(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK") { failure = nil }
            } message: { Text(failure ?? "") }
        } header: {
            Text(tr("Mes données"))
        } footer: {
            Text(tr("Séances, journal, photos, parcours, équipement et réglages, dans un fichier ZIP. Les activités de Santé restent dans Santé."))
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
            case .failure(let error): failure = tr("Aucune archive n’a été créée. ") + error.localizedDescription
            }
        }
    }
}
