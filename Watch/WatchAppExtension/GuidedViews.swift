import SwiftUI
import iWorkoutShared

/// Choix de la séance guidée avant le départ : calendrier puis bibliothèque reçus de l'iPhone.
struct ProgramListView: View {
    let sport: WorkoutSport
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var items: [WatchPrograms.Item]?

    var body: some View {
        List {
            if engine.selectedProgram != nil {
                Button(tr("Sans programme"), systemImage: "xmark.circle") { engine.selectedProgram = nil; dismiss() }
            }
            if let items = items?.filter({ $0.program.fits(sport) }) {
                let planned = items.filter { $0.date != nil }, library = items.filter { $0.date == nil }
                if items.isEmpty {
                    Text(tr(grouped: "Aucune séance de ce type. Sur l’iPhone, choisis « \(sport.title) » dans une séance, puis touche « Envoyer à iWorkout sur la montre »."))
                        .font(.footnote)
                }
                if !planned.isEmpty { Section(tr("Prévu")) { ForEach(planned) { row($0) } } }
                if !library.isEmpty { Section(tr("Bibliothèque")) { ForEach(library) { row($0) } } }
            } else { ProgressView() }
        }
        .navigationTitle(tr("Séances"))
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: WatchProgramStorage.changed)) { _ in Task { await reload() } }
    }

    private func reload() async {
        items = await Task.detached { WatchProgramStorage.load()?.items ?? [] }.value
    }

    private func row(_ item: WatchPrograms.Item) -> some View {
        Button {
            engine.selectedProgram = item
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.program.name).font(.headline).lineLimit(2)
                if let date = item.date {
                    Text(date.formatted(.dateTime.locale(.app).weekday(.abbreviated).day().month(.abbreviated).hour().minute())).font(.caption2)
                }
                if let exercises = item.program.exercises {
                    Text("\(Plural.text(exercises.count, "exercice")) · \(Plural.text(item.program.setCount, "série"))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                } else if let forecast = try? item.program.forecast(zones: item.zones) {
                    Text("\(Plural.text(forecast.steps.count, "étape")) · \(Formatters.duration_string(seconds: forecast.seconds))\(forecast.unknown > 0 ? " +" : "")")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Étape en cours : ce qu'il reste, la cible, la mesure et la suite.
struct GuidedPanel: View {
    @Environment(WorkoutEngine.self) private var engine
    let run: GuidedRun

    var body: some View {
        let now = engine.guided_reading
        VStack(alignment: .leading, spacing: 4) {
            if let step = run.current {
                HStack {
                    Text(step.title).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(step.place ?? "\(run.index + 1)/\(run.steps.count)").foregroundStyle(.secondary)
                }.font(.system(size: 14, weight: .semibold))
                Text(remaining(step, now))
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.yellow).lineLimit(1).minimumScaleFactor(0.6)
                if let progress = run.progress(now) { ProgressView(value: progress).tint(.green) }
                if step.target != .none { target(step, now) }
                if let next = run.next {
                    Text(tr(grouped: "Puis \(next.title.lowercased()) · \(next.goalText)"))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text(tr("Dernière étape")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Button { engine.skip_guided_step() } label: {
                    Label(run.next == nil ? tr("Terminer l’étape") : tr("Suivant"), systemImage: "forward.end.fill")
                        .font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).tint(step.goal == .open ? .green : .gray).controlSize(.small)
                .accessibilityIdentifier("guided-next")
            } else {
                Label(tr("Programme terminé"), systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
                Text(tr("La séance continue d’être enregistrée. Balaye vers la droite pour l’arrêter.")).font(.footnote)
            }
        }
        .padding(.horizontal, 8)
    }

    private func remaining(_ step: TrainingBlock, _ now: GuidedRun.Reading) -> String {
        let value = run.remaining(now)
        switch step.goal {
        case .time: return Formatters.duration_string(seconds: value.rounded(.up))
        case .open: return Formatters.duration_string(seconds: value)
        case .meters: return value >= 1_000 ? Formatters.distance_string(meters: value) : "\(Int(value.rounded(.up))) m"
        case .calories: return "\(Int(value.rounded(.up))) kcal"
        case .ascent: return tr("\(Int(value.rounded(.up))) m D+")
        }
    }

    private func target(_ step: TrainingBlock, _ now: GuidedRun.Reading) -> some View {
        let range = run.range(now), value = now.value(for: step.target)
        let inside = value.flatMap { value in range.map { $0.contains(value) } }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: inside == nil ? "circle.dotted" : inside == true ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                Text(value.map(step.target.formatted) ?? "—").monospacedDigit()
            }
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .foregroundStyle(inside == nil ? Color.gray : inside == true ? .green : .orange)
            if let gap = run.gap {
                Text(GuidedWords.advice(gap, step.target)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
            } else if let range {
                Text(tr(grouped: "Cible \(step.target.formatted(range.lowerBound)) à \(step.target.formatted(range.upperBound))"))
                    .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
