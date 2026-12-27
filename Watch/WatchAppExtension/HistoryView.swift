import SwiftUI
import iWorkoutShared

/// Historique de la montre (IW-01-C01) : les 20 courses à pied les plus récentes,
/// toutes applications confondues (HealthKit + séances locales fusionnées et
/// dédoublonnées), triées par date décroissante. Cache persistant consultable
/// hors ligne ; la date de dernière actualisation est affichée.
struct HistoryView: View {
    @Environment(WatchHistoryProvider.self) private var history

    var body: some View {
        let entries = history.entries
        return NavigationStack {
            List {
                Section {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry) {
                            history_row(entry)
                        }
                    }
                } header: {
                    // Date de dernière actualisation (+ mention « Copie ») et bouton
                    // d'actualisation manuelle (pas de toolbar disponible sur watchOS).
                    HStack(spacing: 6) {
                        Text(last_updated_text)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            Task {
                                await history.refresh()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body)
                                .frame(minWidth: 40, minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Actualiser")
                        .disabled(history.isRefreshing)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Historique")
            .navigationDestination(for: HistoryEntry.self) { entry in
                destination(for: entry)
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("Aucune séance", systemImage: "figure.run")
                }
            }
        }
    }

    /// Date de la dernière actualisation réussie (« Copie » si la lecture récente a échoué).
    private var last_updated_text: String {
        var result = "Jamais actualisé"
        if let updated = history.lastUpdated {
            result = (history.isFromCache ? "Copie · " : "") + Formatters.session_date(updated)
        }
        return result
    }

    /// Détail unifié (IW-01-C03) : même fiche complète pour les séances iWorkout
    /// et les activités importées.
    private func destination(for entry: HistoryEntry) -> some View {
        SessionDetailView(entry: entry)
    }

    /// Ligne de liste : date, distance, durée, allure moyenne. L'app d'origine est dans la fiche.
    private func history_row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Formatters.session_date(entry.startDate))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(distance_text(entry))
                .font(.system(.title3, design: .rounded, weight: .semibold))
            HStack(spacing: 8) {
                Text(duration_text(entry))
                Spacer(minLength: 4)
                Text(pace_text(entry))
            }
            .font(.system(.footnote, design: .rounded))
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.vertical, 2)
    }

    private func distance_text(_ entry: HistoryEntry) -> String {
        var result = "—"
        switch entry {
        case .session(let session):
            result = Formatters.distance_string(meters: session.distanceMeters)
        case .healthWorkout(let workout):
            if let meters = workout.distanceMeters {
                result = Formatters.distance_string(meters: meters)
            }
        }
        return result
    }

    private func duration_text(_ entry: HistoryEntry) -> String {
        var seconds: TimeInterval?
        switch entry {
        case .session(let session):
            seconds = session.totalDuration
        case .healthWorkout(let workout):
            seconds = workout.duration
        }
        var result = "—"
        if let seconds {
            result = Formatters.duration_string(seconds: seconds)
        }
        return result
    }

    private func pace_text(_ entry: HistoryEntry) -> String {
        var pace: Double?
        switch entry {
        case .session(let session):
            pace = session.avgPaceSecPerKm
        case .healthWorkout(let workout):
            pace = workout.avgPaceSecPerKm
        }
        var result = "—"
        if let pace, pace > 0 {
            result = Formatters.pace_string(sec_per_km: pace)
        }
        return result
    }
}

#if CAN_PREVIEW
#Preview {
    let engine = WorkoutEngine(settings: AppSettings())
    let provider = WatchHistoryProvider(store: SessionStore())
    return NavigationStack {
        HistoryView().environment(engine).environment(provider)
    }
}
#endif
