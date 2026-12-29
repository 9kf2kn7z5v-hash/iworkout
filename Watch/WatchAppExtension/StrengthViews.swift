import SwiftUI
import iWorkoutShared

extension Muscle {
    /// La montre est toujours sur fond noir.
    var color: Color {
        let value = tint.dark
        return Color(.displayP3, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

enum StrengthText {
    static func kilos(_ value: Double) -> String { Formatters.number_string(value, decimals: value.rounded() == value ? 0 : 1) }
    static func clock(_ seconds: Double) -> String { WorkoutClock.text(seconds, precise: false) }
    static func rest(_ seconds: Int) -> String { seconds == 0 ? "Sans rappel" : clock(Double(seconds)) }
}

/// Avant le départ : les muscles du jour, puis « Démarrer ».
struct MusclePickerView: View {
    let close: () -> Void
    let start: ([Muscle]) -> Void
    @State private var chosen: [Muscle] = []
    @State private var options: WorkoutOptionsSheet?

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    shortcut("Haut", Muscle.upper)
                    shortcut("Bas", Muscle.lower)
                }
                MuscleGrid(muscles: Muscle.allCases, selected: chosen) { muscle in
                    if let index = chosen.firstIndex(of: muscle) { chosen.remove(at: index) } else { chosen.append(muscle) }
                }
            }
            .padding(.horizontal, 4)
        }
        .safeAreaInset(edge: .bottom, spacing: 4) {
            WideButton(title: "Démarrer", color: WatchTheme.lime) { start(chosen) }
                .padding(.horizontal, 4).background(.black)
                .accessibilityIdentifier("strength-start")
        }
        .navigationTitle("Muscles")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Image(systemName: "chevron.left") }.accessibilityLabel("Retour")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { options = .alerts } label: { Image(systemName: "bell.fill") }.accessibilityLabel("Vibrations et alertes")
            }
        }
        .sheet(item: $options) { WorkoutOptionsView(sheet: $0, sport: .strength) }
    }

    private func shortcut(_ title: String, _ group: [Muscle]) -> some View {
        let isOn = Set(chosen) == Set(group)
        return Button { chosen = isOn ? [] : group } label: {
            Text(title).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(isOn ? .black : WatchTheme.lime)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(isOn ? WatchTheme.lime : WatchTheme.lime.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct MuscleGrid: View {
    let muscles: [Muscle]
    let selected: [Muscle]
    let toggle: (Muscle) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
            ForEach(muscles) { muscle in
                let isOn = selected.contains(muscle)
                Button { toggle(muscle) } label: {
                    VStack(spacing: 2) {
                        MuscleCloseUp(muscle: muscle).frame(height: 40)
                        Text(muscle.title).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(isOn ? muscle.color : .white).padding(.horizontal, 6)
                    }
                    .padding(.vertical, 4).frame(maxWidth: .infinity)
                    .background(isOn ? muscle.color.opacity(0.25) : WatchTheme.card, in: RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? muscle.color : .clear, lineWidth: 2) }
                    .overlay(alignment: .topTrailing) {
                        if isOn { Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(.black, muscle.color).padding(5) }
                    }
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("muscle-" + muscle.rawValue)
            }
        }
    }
}

private struct WideButton: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(.black)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 46).background(color, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Écran principal de la musculation. Il ne montre que l'étape en cours : la série, ou le repos.
struct StrengthSetsPage: View {
    @Environment(WorkoutEngine.self) private var engine
    private enum Sheet: String, Identifiable { case muscle, note, rest; var id: String { rawValue } }
    @State private var sheet: Sheet?

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--strength-sheet"), index + 1 < args.count { _sheet = State(initialValue: Sheet(rawValue: args[index + 1])) }
        #endif
    }

    private var log: StrengthLog { engine.strength ?? StrengthLog() }
    private var isPaused: Bool { engine.liveMetrics.isPaused }

    var body: some View {
        let log = self.log
        VStack(alignment: .leading, spacing: 4) {
            if let muscle = log.current {
                header(muscle)
                Group {
                    if log.isWorking { working(log, muscle) } else if log.restSince != nil { resting(log) } else { ready(muscle) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                action(log, muscle)
            } else {
                Text("Quel muscle travailles-tu ?").font(.system(size: 20, weight: .semibold, design: .rounded))
                    .frame(maxHeight: .infinity)
                WideButton(title: "Choisir", color: WatchTheme.lime) { sheet = .muscle }
            }
        }
        .sheet(item: $sheet) { item in
            Group { switch item {
            case .muscle: MuscleChoice { engine.choose_muscle($0); sheet = nil }
            case .note: if let last = self.log.sets.last { SetNoteView(entry: last, rank: self.log.count(last.muscle)) }
            case .rest: RestChoice { sheet = nil }
            } }
            .presentationBackground(.black)
        }
    }

    private func header(_ muscle: Muscle) -> some View {
        HStack(spacing: 6) {
            Button { sheet = .muscle } label: {
                // Le nom entier d'abord : il rétrécit sur les petites montres au lieu d'être coupé.
                ViewThatFits(in: .horizontal) {
                    ForEach([20.0, 17, 14, 12], id: \.self) { size in
                        HStack(spacing: 4) {
                            Text(muscle.title).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: size * 0.6, weight: .bold))
                        }
                        .font(.system(size: size, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(muscle.color)
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .layoutPriority(1)
            .buttonStyle(.plain).accessibilityHint("Change de muscle").accessibilityIdentifier("strength-muscle")
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Text(WatchTheme.number(engine.liveMetrics.heartRateBpm)).monospacedDigit()
                BeatingHeart(size: 12)
            }
            .font(.system(size: 18, weight: .medium, design: .rounded))
            .accessibilityElement(children: .ignore).accessibilityLabel("Fréquence cardiaque \(WatchTheme.number(engine.liveMetrics.heartRateBpm))")
            .fixedSize()
        }
    }

    private func ready(_ muscle: Muscle) -> some View {
        HStack {
            Text("Prêt ?").font(.system(size: 34, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                .layoutPriority(1)
            Spacer(minLength: 4)
            MuscleCloseUp(muscle: muscle).frame(minWidth: 34)
        }
    }

    private func working(_ log: StrengthLog, _ muscle: Muscle) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                timer(log.openSince, color: .white)
                caption("Série \(log.count(muscle) + 1)")
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            MuscleCloseUp(muscle: muscle).frame(minWidth: 34)
        }
    }

    private func resting(_ log: StrengthLog) -> some View {
        HStack(spacing: 8) {
            Button { sheet = .rest } label: { RestClock(since: log.restSince, target: Double(engine.restSeconds)).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityHint("Règle la durée du repos").accessibilityIdentifier("strength-rest")
            if let last = log.sets.last {
                Button { sheet = .note } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        if last.reps == nil, last.kilos == nil { Text("Noter la série").font(.system(size: 16, weight: .medium, design: .rounded)).lineLimit(2) }
                        if let reps = last.reps { Text("\(reps) rép.") }
                        if let kilos = last.kilos { Text(StrengthText.kilos(kilos) + " kg") }
                    }
                    .font(.system(size: 20, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.leading, 10).padding(.trailing, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.7)).padding(8)
                    }
                    .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain).accessibilityIdentifier("strength-note")
            }
        }
    }

    @ViewBuilder private func action(_ log: StrengthLog, _ muscle: Muscle) -> some View {
        if isPaused {
            WideButton(title: "Reprendre", color: WatchTheme.time) { engine.resume_session() }
        } else if log.isWorking {
            WideButton(title: "Fin de série", color: muscle.color) { engine.finish_set() }.accessibilityIdentifier("strength-finish")
        } else {
            WideButton(title: "Lancer la série \(log.count(muscle) + 1)", color: WatchTheme.lime) { engine.begin_set() }.accessibilityIdentifier("strength-begin")
        }
    }

    private func timer(_ since: Date?, color: Color) -> some View {
        TimelineView(.periodic(from: since ?? .now, by: 1)) { context in
            Text(StrengthText.clock(max(0, context.date.timeIntervalSince(since ?? context.date))))
                .font(.system(size: 52, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 16, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
    }
}

/// Repos restant. Une fois écoulé, le compteur continue avec un « + », sans rien imposer.
private struct RestClock: View {
    let since: Date?
    let target: Double

    var body: some View {
        TimelineView(.periodic(from: since ?? .now, by: 1)) { context in
            let done = max(0, context.date.timeIntervalSince(since ?? context.date)), left = target - done
            let isOver = target > 0 && left <= 0, color = isOver ? WatchTheme.lime : WatchTheme.time
            ZStack {
                Circle().stroke(color.opacity(0.22), lineWidth: 7)
                // L'anneau se vide avec le repos, puis se referme en vert.
                Circle().trim(from: 0, to: target == 0 || isOver ? 1 : left / target).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: -2) {
                    Text(target == 0 ? StrengthText.clock(done) : left > 0 ? StrengthText.clock(left.rounded(.up)) : "+" + StrengthText.clock(-left))
                        .font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
                    Text(isOver ? "fini" : "repos").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                }
                .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 8)
            }
            .padding(4).aspectRatio(1, contentMode: .fit)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Changer de muscle : ceux du jour d'abord.
private struct MuscleChoice: View {
    @Environment(WorkoutEngine.self) private var engine
    let choose: (Muscle) -> Void

    var body: some View {
        let planned = engine.strength?.muscles ?? [], others = Muscle.allCases.filter { !planned.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                MuscleGrid(muscles: planned, selected: [engine.strength?.current].compactMap { $0 }, toggle: choose)
                if !planned.isEmpty, !others.isEmpty { Text("Autres").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4) }
                MuscleGrid(muscles: others, selected: [], toggle: choose)
            }
        }
    }
}

struct RestChoice: View {
    @AppStorage(WorkoutEngine.restKey) private var rest = 120
    let done: () -> Void

    var body: some View {
        List(WorkoutEngine.restChoices, id: \.self) { value in
            Button { rest = value; done() } label: {
                HStack {
                    Text(StrengthText.rest(value))
                    Spacer()
                    if value == rest { Image(systemName: "checkmark").foregroundStyle(WatchTheme.lime) }
                }
            }
            .accessibilityAddTraits(value == rest ? .isSelected : [])
        }
        .navigationTitle("Repos")
    }
}

/// Répétitions et poids de la dernière série. La couronne règle la valeur choisie.
private struct SetNoteView: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    private enum Field: Hashable { case reps, kilos }
    let entry: StrengthSet
    let rank: Int
    @State private var reps: Double
    @State private var kilos: Double
    /// Crans de la couronne, sans rapport avec le poids : c'est `CrownDial` qui les convertit.
    @State private var crown = 0.0
    @FocusState private var field: Field?

    init(entry: StrengthSet, rank: Int) {
        self.entry = entry; self.rank = rank
        _reps = State(initialValue: Double(entry.reps ?? 0))
        _kilos = State(initialValue: entry.kilos ?? 0)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                box(reps > 0 ? "\(Int(reps))" : "--", "rép.", .reps)
                    .digitalCrownRotation($reps, from: 0, through: 60, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                box(kilos > 0 ? StrengthText.kilos(kilos) : "--", "kg", .kilos)
                    .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            }
            HStack(spacing: 6) {
                step("minus", -1)
                step("plus", 1)
            }
            HStack(spacing: 6) {
                Button(role: .destructive) { engine.remove_set(entry.id); dismiss() } label: {
                    Image(systemName: "trash").foregroundStyle(WatchTheme.heart).frame(width: 46, height: 42).background(WatchTheme.heart.opacity(0.2), in: Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel("Supprimer la série")
                WideButton(title: "OK", color: WatchTheme.lime) {
                    engine.note_set(entry.id, reps: Int(reps.rounded()), kilos: (kilos * 2).rounded() / 2)
                    dismiss()
                }
                .accessibilityIdentifier("note-done")
            }
        }
        .padding(.horizontal, 4)
        .navigationTitle("Série \(rank)")
        .onAppear { field = .reps }
        .onChange(of: Int(crown.rounded())) { old, new in kilos = CrownDial.turn(kilos, steps: new - old) }
    }

    private func box(_ value: String, _ unit: String, _ target: Field) -> some View {
        let isOn = field == target
        return VStack(spacing: -2) {
            Text(value).font(.system(size: 32, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? WatchTheme.lime : .clear, lineWidth: 2) }
        .contentShape(Rectangle())
        .focusable().focused($field, equals: target)
        .focusEffectDisabled()
        .onTapGesture { field = target }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(target == .reps ? "Répétitions" : "Poids en kilos").accessibilityValue(value)
        .accessibilityAdjustableAction { change(target, $0 == .increment ? 1 : -1) }
    }

    private func step(_ symbol: String, _ sign: Double) -> some View {
        Button { change(field ?? .reps, sign) } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity, minHeight: 36).background(WatchTheme.card, in: Capsule())
        }
        .buttonRepeatBehavior(.enabled)
        .buttonStyle(.plain).accessibilityLabel(sign > 0 ? "Augmenter" : "Diminuer")
    }

    /// Un toucher ajoute une répétition, ou 1 kg. Maintenu, le bouton se répète.
    private func change(_ target: Field, _ sign: Double) {
        if target == .reps { reps = min(60, max(0, reps.rounded() + sign)) } else { kilos = CrownDial.turn(kilos, steps: Int(sign)) }
    }
}

/// Muscles et séries dans le résumé et l'historique.
struct StrengthSummary: View {
    let log: StrengthLog

    var body: some View {
        let report = StrengthReport(log)
        VStack(alignment: .leading, spacing: 5) {
            let worked = report.parts.map(\.muscle)
            if !worked.isEmpty {
                HStack(spacing: 20) {
                    WatchFigure(muscles: worked)
                    WatchFigure(muscles: worked, back: true)
                }
                .frame(height: 120).frame(maxWidth: .infinity)
            }
            if report.sets > 0 {
                Text("\(report.sets) série\(report.sets > 1 ? "s" : "")" + (report.volume.map { " · \(Formatters.number_string($0, decimals: 0)) kg" } ?? ""))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
            }
            ForEach(report.parts) { part in
                HStack(spacing: 6) {
                    Circle().fill(part.muscle.color).frame(width: 8, height: 8)
                    Text(part.muscle.title).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if part.sets > 0 { Text("\(part.sets)").monospacedDigit().foregroundStyle(.secondary) }
                }
                .font(.system(size: 15))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(part.sets > 0 ? "\(part.muscle.title), \(part.sets) séries" : part.muscle.title)
            }
        }
    }
}
