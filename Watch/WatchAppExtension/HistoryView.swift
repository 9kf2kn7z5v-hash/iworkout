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
                    // Date de dernière actualisation (+ mention cache) et bouton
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
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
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

    /// Date de la dernière actualisation réussie (+ mention « cache » si repli hors ligne).
    private var last_updated_text: String {
        var result = "Jamais actualisé"
        if let updated = history.lastUpdated {
            result = "Actualisé le \(updated.formatted(date: .abbreviated, time: .shortened))"
        }
        if history.isFromCache {
            result += " · cache"
        }
        return result
    }

    /// Détail unifié (IW-01-C03) : même fiche complète pour les séances iWorkout
    /// et les activités importées.
    private func destination(for entry: HistoryEntry) -> some View {
        SessionDetailView(entry: entry)
    }

    /// Ligne de liste : date, source, distance, durée, allure moyenne.
    private func history_row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(entry.startDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                source_badge(entry)
            }
            HStack(spacing: 8) {
                Text(distance_text(entry))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Spacer()
                Text(duration_text(entry))
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(pace_text(entry))
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    /// Application d'origine de l'activité (« iWorkout » pour les séances locales).
    private func source_badge(_ entry: HistoryEntry) -> some View {
        var label = "iWorkout"
        if case .healthWorkout(let workout) = entry {
            label = workout.sourceName
        }
        return Text(label)
            .font(.system(size: 9))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.gray.opacity(0.25), in: Capsule())
            .foregroundStyle(.secondary)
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
