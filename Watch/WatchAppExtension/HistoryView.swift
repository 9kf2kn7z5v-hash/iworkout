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
                        .accessibilityLabel(tr("Actualiser"))
                        .disabled(history.isRefreshing)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(tr("Historique"))
            .navigationDestination(for: HistoryEntry.self) { entry in
                destination(for: entry)
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView(tr("Aucune séance"), systemImage: "figure.run")
                }
            }
        }
    }

    /// Date de la dernière actualisation réussie (« Copie » si la lecture récente a échoué).
    private var last_updated_text: String {
        var result = tr("Jamais actualisé")
        if let updated = history.lastUpdated {
            result = (history.isFromCache ? tr("Copie · ") : "") + Formatters.session_date(updated)
        }
        return result
    }

    /// Détail unifié (IW-01-C03) : même fiche complète pour les séances iWorkout
    /// et les activités importées.
    private func destination(for entry: HistoryEntry) -> some View {
        SessionDetailView(entry: entry)
    }

    /// Ligne de liste : date, distance ou nom de la séance, durée active, puis allure ou nombre de séries.
    /// L'app d'origine est dans la fiche.
    private func history_row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol(entry)).foregroundStyle(WatchTheme.lime).accessibilityHidden(true)
                Text(Formatters.session_date(entry.startDate)).foregroundStyle(.secondary)
            }
            .font(.caption)
            Text(entry.distanceMeters.map { Formatters.distance_string(meters: $0) } ?? entry.title)
                .font(.system(.title3, design: .rounded, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                Text(Formatters.duration_string(seconds: entry.activeSeconds))
                Spacer(minLength: 4)
                if let detail = detail_text(entry) { Text(detail) }
            }
            .font(.system(.footnote, design: .rounded))
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ entry: HistoryEntry) -> String {
        guard case .session(let session) = entry else { return WorkoutSport.run.symbol }
        if session.isStrength { return WorkoutSport.strength.symbol }
        return session.activityTypeName == WorkoutSport.walk.activityName ? WorkoutSport.walk.symbol : WorkoutSport.run.symbol
    }

    private func detail_text(_ entry: HistoryEntry) -> String? {
        if case .session(let session) = entry, session.isStrength {
            guard let sets = session.strength?.sets.count, sets > 0 else { return nil }
            return tr("\(sets) série\(sets > 1 ? "s" : "")")
        }
        return entry.paceSecPerKm.flatMap { $0 > 0 ? Formatters.pace_string(sec_per_km: $0) : nil }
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
