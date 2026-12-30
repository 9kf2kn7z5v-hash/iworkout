import SwiftUI
import iWorkoutShared

/// Rythme de la semaine : un rond par jour, rempli dès la première activité, et les semaines actives d'affilée.
/// Une fête brève salue la première activité de chaque semaine. Rien ne presse ni ne reproche une semaine calme.
struct RhythmStrip: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Lundi de la dernière semaine saluée.
    @AppStorage("celebratedWeek") private var celebrated = 0.0
    @State private var rhythm: ActivityRhythm?
    @State private var filled = 0
    @State private var party = 0
    @State private var isSeen = false

    /// Recalculé quand une activité arrive ou que le jour change, pas à chaque affichage.
    private struct Key: Equatable { let revision: Int, day: Date }

    var body: some View {
        let rhythm = self.rhythm ?? ActivityRhythm([])
        HStack(spacing: 0) {
            ForEach(Array(rhythm.days.enumerated()), id: \.element.id) { rank, day in
                dot(day, isFilled: day.isActive && (rank < filled || reduceMotion))
                Spacer(minLength: 2)
            }
            streak(rhythm.weeks)
        }
        .padding(.vertical, 2)
        .on_sight { isSeen = true; play(rhythm) }
        .task(id: Key(revision: model.volume_revision, day: Calendar.current.startOfDay(for: Date()))) {
            let dates = model.volume_activities.map(\.date)
            let fresh = await Task.detached(priority: .userInitiated) { ActivityRhythm(dates) }.value
            guard !Task.isCancelled, fresh != self.rhythm else { return }
            self.rhythm = fresh
            if isSeen { play(fresh) }
        }
        .sensoryFeedback(.success, trigger: party)
    }

    private func dot(_ day: ActivityRhythm.Day, isFilled: Bool) -> some View {
        VStack(spacing: 5) {
            Text(day.date.formatted(.dateTime.locale(.app).weekday(.narrow)))
                .font(.caption2.weight(day.isToday ? .bold : .medium)).foregroundStyle(day.isToday ? IWTheme.accent : IWTheme.textSecondary)
            ZStack {
                Circle().fill(IWTheme.track)
                Circle().fill(IWTheme.accent).scaleEffect(isFilled ? 1 : 0.01).opacity(isFilled ? 1 : 0)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(IWTheme.onAccent)
                    .scaleEffect(isFilled ? 1 : 0.01).opacity(isFilled ? 1 : 0)
                if day.isToday, !isFilled { Circle().strokeBorder(IWTheme.accent, lineWidth: 2) }
            }
            .frame(width: 26, height: 26)
            .opacity(day.isFuture ? 0.55 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.date.formatted(.dateTime.locale(.app).weekday(.wide)))
        .accessibilityValue(day.isActive ? tr("Actif") : day.isFuture ? tr("À venir") : tr("Repos"))
    }

    /// Toucher la flamme relance la fête.
    private func streak(_ weeks: Int) -> some View {
        Button { party += 1 } label: {
            VStack(spacing: 1) {
                HStack(spacing: 3) {
                    Image(systemName: "flame.fill").font(.footnote).foregroundStyle(weeks > 0 ? IWTheme.metricPace : IWTheme.textFaint)
                        .symbolEffect(.bounce, value: party)
                    Text("\(weeks)").font(IWTheme.cardValue()).foregroundStyle(IWTheme.textPrimary).contentTransition(.numericText(value: Double(weeks)))
                }
                Text(weeks > 1 ? tr("semaines d’affilée") : tr("semaine d’affilée")).font(.caption2).foregroundStyle(IWTheme.textSecondary).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(IWCardPressStyle())
        .disabled(weeks == 0)
        .overlay { Confetti(trigger: party, colors: [IWTheme.accent, IWTheme.metricPace, IWTheme.metricElevation, IWTheme.metricPower]).allowsHitTesting(false).accessibilityHidden(true) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("\(weeks) semaine\(weeks > 1 ? "s" : "") d’activité d’affilée"))
        .accessibilityIdentifier("rhythm-streak")
    }

    /// Les jours actifs se remplissent l'un après l'autre ; la fête ne part qu'une fois par semaine.
    private func play(_ rhythm: ActivityRhythm) {
        guard rhythm.activeDays > 0, let start = rhythm.start?.timeIntervalSinceReferenceDate else { return }
        for rank in 0..<rhythm.days.count where rank >= filled {
            withAnimation(.bouncy(duration: 0.45, extraBounce: 0.15).delay(0.15 + 0.07 * Double(rank))) { filled = rank + 1 }
        }
        guard celebrated != start, !LaunchArguments.is_demo_mode else { return }
        celebrated = start
        Task {
            try? await Task.sleep(for: .milliseconds(750))
            party += 1
        }
    }
}
