import MapKit
import SwiftUI
import iWorkoutShared

/// Aperçu d'une fusion avant enregistrement. Les originales sont masquées, jamais effacées.
struct MergeActivitiesView: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let entries: [HistoryEntry]
    let onSave: () -> Void
    @State private var keepsGaps = true
    @State private var edit: ActivityEdit?
    @State private var problem: String?
    @State private var saving = false
    @State private var attempt = 0

    private struct Request: Hashable { let keepsGaps: Bool, attempt: Int }

    var body: some View {
        NavigationStack {
            ThemedList {
                Section(tr("Activités réunies")) {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.startDate.text(date: .abbreviated, time: .shortened)).font(.subheadline.weight(.semibold))
                            Text([entry.distanceMeters.map { Formatters.distance_string(meters: $0, unitSystem: model.settings.unitSystem) },
                                  Formatters.duration_string(seconds: entry.activeSeconds)].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Section {
                    Toggle(tr("Compter l’intervalle comme une pause"), isOn: $keepsGaps).disabled(saving)
                } footer: {
                    Text(keepsGaps ? tr("Les horaires réels sont conservés.") : tr("Les activités s’enchaînent sans pause : les horaires après la première sont décalés."))
                }
                Section(tr("Résultat")) {
                    if let edit {
                        EditionStats(session: edit.session)
                        if !edit.tracks.isEmpty { map(edit.tracks) }
                        ForEach(edit.notes, id: \.self) { Text(tr(stored: $0)).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
                    } else if let problem {
                        Text(problem)
                        Button(tr("Réessayer")) { attempt += 1 }
                    } else {
                        HStack(spacing: 10) { ProgressView(); Text(tr("Lecture des mesures…")).foregroundStyle(IWTheme.textSecondary) }
                    }
                }
                Section {} footer: {
                    Text(tr("Les activités d’origine sont masquées, pas supprimées, et Santé n’est pas modifiée. Pour revenir en arrière : ouvre l’activité réunie, puis Options › Séparer."))
                }
            }
            .navigationTitle(tr("Fusionner")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button(tr("Fusionner")) { save() }.disabled(edit == nil).accessibilityIdentifier("merge-save") }
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: Request(keepsGaps: keepsGaps, attempt: attempt)) {
                (edit, problem) = (nil, nil)
                do {
                    let result = try await model.prepare_merge(entries, preserveGaps: keepsGaps)
                    if !Task.isCancelled { edit = result }
                } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            }
        }
    }

    private func map(_ tracks: [[GPSSample]]) -> some View {
        Map(interactionModes: []) {
            ForEach(tracks.indices, id: \.self) { index in
                MapPolyline(coordinates: tracks[index].map(\.coordinate)).stroke(IWTheme.accent, lineWidth: 4)
            }
        }
        .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 12)).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        .accessibilityLabel(tr("Parcours réuni"))
    }

    private func save() {
        guard let edit else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.save_merge(edit, entries: entries)
                onSave()
                dismiss()
            } catch { problem = tr("La fusion n’a pas pu être enregistrée. Les activités d’origine sont intactes."); self.edit = nil }
        }
    }
}
