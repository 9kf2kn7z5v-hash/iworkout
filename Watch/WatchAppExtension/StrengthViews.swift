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
    /// « 10 × 50 kg », « 10 rép. » ou « 50 kg » ; nil si rien n'est noté.
    static func target(_ reps: Int?, _ kilos: Double?) -> String? {
        guard let kilos else { return reps.map { tr("\($0) rép.") } }
        return (reps.map { "\($0) × " } ?? "") + self.kilos(kilos) + " kg"
    }
    static func rest(_ seconds: Int) -> String { seconds == 0 ? tr("Sans rappel") : clock(Double(seconds)) }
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
                    shortcut(tr("Haut"), Muscle.upper)
                    shortcut(tr("Bas"), Muscle.lower)
                }
                MuscleGrid(muscles: Muscle.allCases, selected: chosen) { muscle in
                    if let index = chosen.firstIndex(of: muscle) { chosen.remove(at: index) } else { chosen.append(muscle) }
                }
            }
            .padding(.horizontal, 4)
        }
        .safeAreaInset(edge: .bottom, spacing: 4) {
            WideButton(title: tr("Démarrer"), color: WatchTheme.lime) { start(chosen) }
                .padding(.horizontal, 4).background(.black)
                .accessibilityIdentifier("strength-start")
        }
        .navigationTitle(tr("Muscles"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Image(systemName: "chevron.left") }.accessibilityLabel(tr("Retour"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { options = .alerts } label: { Image(systemName: "bell.fill") }.accessibilityLabel(tr("Vibrations et alertes"))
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
    private enum Sheet: String, Identifiable { case muscle, plan, note, rest; var id: String { rawValue } }
    @State private var sheet: Sheet?
    /// Données et dessin choisis sur l'iPhone : la première donnée à côté du muscle, les autres dessous.
    let screen: WatchScreen

    init(screen: WatchScreen) {
        self.screen = screen
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--strength-sheet"), index + 1 < args.count { _sheet = State(initialValue: Sheet(rawValue: args[index + 1])) }
        #endif
    }

    private var log: StrengthLog { engine.strength ?? StrengthLog() }
    private var isPaused: Bool { engine.liveMetrics.isPaused }
    /// Une ligne de données sous le muscle : le chronomètre rétrécit pour lui laisser la place.
    private var hasLine: Bool { screen.metrics.count > 1 }

    var body: some View {
        let log = self.log
        VStack(alignment: .leading, spacing: 4) {
            if let muscle = log.current {
                header(muscle, log.currentStep?.exercise.title ?? muscle.title)
                if hasLine {
                    HStack(spacing: 6) {
                        ForEach(Array(screen.metrics.dropFirst().enumerated()), id: \.element) { index, metric in
                            if index > 0 { Spacer(minLength: 0) }
                            MetricChip(metric: metric)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 22)
                }
                Group {
                    if log.isWorking { working(log, muscle) } else if log.restSince != nil { resting(log) } else { ready(muscle) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                action(log, muscle)
            } else {
                Text(tr("Quel muscle travailles-tu ?")).font(.system(size: 20, weight: .semibold, design: .rounded))
                    .frame(maxHeight: .infinity)
                WideButton(title: tr("Choisir"), color: WatchTheme.lime) { sheet = .muscle }
            }
        }
        .sheet(item: $sheet) { item in
            Group { switch item {
            case .muscle: MuscleChoice { engine.choose_muscle($0); sheet = nil }
            case .plan:
                SetNoteView(title: tr("Série ") + (self.log.current.map { rank(self.log, $0) } ?? "1"), target: engine.setTarget) { engine.plan_set(reps: $0, kilos: $1) }
            case .note:
                if let last = self.log.sets.last {
                    SetNoteView(title: tr("Série \(self.log.doneStep.map(\.number) ?? self.log.count(last.muscle))"), target: StrengthTarget(reps: last.reps, kilos: last.kilos),
                                remove: { engine.remove_set(last.id) }) { engine.note_set(last.id, reps: $0, kilos: $1) }
                }
            case .rest: RestChoice(planned: self.log.programRest, plan: engine.set_program_rest) { sheet = nil }
            } }
            .presentationBackground(.black)
        }
    }

    /// « 2/4 » dans un programme, « 2 » sinon.
    private func rank(_ log: StrengthLog, _ muscle: Muscle) -> String {
        log.step(muscle).map { "\($0.number)/\($0.exercise.sets.count)" } ?? "\(log.count(muscle) + 1)"
    }

    private func header(_ muscle: Muscle, _ title: String) -> some View {
        HStack(spacing: 6) {
            Button { sheet = .muscle } label: {
                // Le nom entier d'abord : il rétrécit sur les petites montres au lieu d'être coupé.
                ViewThatFits(in: .horizontal) {
                    ForEach([20.0, 17, 14, 12], id: \.self) { size in
                        HStack(spacing: 4) {
                            Text(title).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: size * 0.6, weight: .bold))
                        }
                        .font(.system(size: size, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(muscle.color)
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .layoutPriority(1)
            .buttonStyle(.plain).accessibilityHint(tr("Change de muscle")).accessibilityIdentifier("strength-muscle")
            Spacer(minLength: 0)
            if let first = screen.metrics.first { MetricChip(metric: first).fixedSize() }
        }
    }

    /// Avant la première série : ce qu'on va soulever, à régler d'un toucher.
    private func ready(_ muscle: Muscle) -> some View {
        let target = engine.setTarget
        return HStack(spacing: 8) {
            Button { sheet = .plan } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if target.isEmpty { Text(tr("Rép. et poids")).font(.system(size: 18, weight: .medium, design: .rounded)).lineLimit(2) }
                    if let reps = target.reps { Text(tr(grouped: "\(reps) rép.")) }
                    if let kilos = target.kilos { Text(StrengthText.kilos(kilos) + " kg") }
                }
                .font(.system(size: 26, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.leading, 12).padding(.trailing, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) { pencil.padding(8) }
                .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain).accessibilityHint(tr("Règle les répétitions et le poids")).accessibilityIdentifier("strength-plan")
            if screen.shows(.figure) { MuscleCloseUp(muscle: muscle).frame(minWidth: 34, maxWidth: 60) }
        }
    }

    private var pencil: some View { Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.7)) }

    /// Le numéro de la série est sur le bouton : une ligne de plus déborderait sur les petites montres.
    private func working(_ log: StrengthLog, _ muscle: Muscle) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                timer(log.openSince, color: .white)
                Button { sheet = .plan } label: {
                    let target = engine.setTarget
                    HStack(spacing: 5) {
                        Text(StrengthText.target(target.reps, target.kilos) ?? tr("Régler")).lineLimit(1).minimumScaleFactor(0.6)
                        pencil
                    }
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .padding(.horizontal, 10).frame(minHeight: 32).background(WatchTheme.card, in: Capsule())
                }
                .buttonStyle(.plain).padding(.top, 3).accessibilityHint(tr("Règle les répétitions et le poids")).accessibilityIdentifier("strength-plan")
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if screen.shows(.figure) { MuscleCloseUp(muscle: muscle).frame(minWidth: 34) }
        }
    }

    private func resting(_ log: StrengthLog) -> some View {
        HStack(spacing: 8) {
            Button { sheet = .rest } label: { RestClock(since: log.restSince, target: Double(engine.restSeconds)).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityHint(tr("Règle la durée du repos")).accessibilityIdentifier("strength-rest")
            VStack(spacing: 4) {
                if let last = log.sets.last {
                    setCard(tr("En cours"), StrengthText.target(last.reps, last.kilos) ?? tr("Noter")) { sheet = .note }.accessibilityIdentifier("strength-note")
                }
                let next = engine.setTarget
                setCard(log.isProgramDone ? tr("En plus") : tr("Suivante"), StrengthText.target(next.reps, next.kilos) ?? tr("Régler")) { sheet = .plan }.accessibilityIdentifier("strength-plan")
            }
        }
    }

    /// La série finie, à corriger, ou la suivante, à préparer.
    private func setCard(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                    Spacer(minLength: 0)
                    pencil
                }
                Text(value).font(.system(size: 18, weight: .medium, design: .rounded))
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain).accessibilityHint(tr("Règle les répétitions et le poids"))
    }

    @ViewBuilder private func action(_ log: StrengthLog, _ muscle: Muscle) -> some View {
        if isPaused {
            WideButton(title: tr("Reprendre"), color: WatchTheme.time) { engine.resume_session() }
        } else if log.isWorking {
            WideButton(title: tr("Fin de la série \(rank(log, muscle))"), color: muscle.color) { engine.finish_set() }.accessibilityIdentifier("strength-finish")
        } else {
            WideButton(title: tr("Lancer la série \(rank(log, muscle))"), color: WatchTheme.lime) { engine.begin_set() }.accessibilityIdentifier("strength-begin")
        }
    }

    private func timer(_ since: Date?, color: Color) -> some View {
        TimelineView(.periodic(from: since ?? .now, by: 1)) { context in
            Text(StrengthText.clock(max(0, context.date.timeIntervalSince(since ?? context.date))))
                .font(.system(size: hasLine ? 40 : 52, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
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
                    Text(isOver ? tr("fini") : tr("repos")).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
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
                if !planned.isEmpty, !others.isEmpty { Text(tr("Autres")).font(.footnote).foregroundStyle(.secondary).padding(.leading, 4) }
                MuscleGrid(muscles: others, selected: [], toggle: choose)
            }
        }
    }
}

struct RestChoice: View {
    @AppStorage(WorkoutEngine.restKey) private var stored = 120
    /// Repos de l'exercice prévu, à régler à la place du réglage général.
    var planned: Int? = nil
    var plan: (Int) -> Void = { _ in }
    let done: () -> Void
    private var rest: Int { planned ?? stored }

    var body: some View {
        List(WorkoutEngine.restChoices, id: \.self) { value in
            Button { if planned == nil { stored = value } else { plan(value) }; done() } label: {
                HStack {
                    Text(StrengthText.rest(value))
                    Spacer()
                    if value == rest { Image(systemName: "checkmark").foregroundStyle(WatchTheme.lime) }
                }
            }
            .accessibilityAddTraits(value == rest ? .isSelected : [])
        }
        .navigationTitle(tr("Repos"))
    }
}

/// Répétitions et poids d'une série, finie ou à venir. La couronne règle la valeur choisie.
private struct SetNoteView: View {
    @Environment(\.dismiss) private var dismiss
    private enum Field: Hashable { case reps, kilos }
    let title: String
    /// Absent pour une série à venir.
    let remove: (() -> Void)?
    let save: (Int, Double) -> Void
    @State private var reps: Double
    @State private var kilos: Double
    /// Crans de la couronne, sans rapport avec le poids : c'est `CrownDial` qui les convertit.
    @State private var crown = 0.0
    @FocusState private var field: Field?

    init(title: String, target: StrengthTarget, remove: (() -> Void)? = nil, save: @escaping (Int, Double) -> Void) {
        self.title = title; self.remove = remove; self.save = save
        _reps = State(initialValue: Double(target.reps ?? 0))
        _kilos = State(initialValue: target.kilos ?? 0)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                box(reps > 0 ? "\(Int(reps))" : "--", tr("rép."), .reps)
                    .digitalCrownRotation($reps, from: 0, through: 60, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                box(kilos > 0 ? StrengthText.kilos(kilos) : "--", "kg", .kilos)
                    .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            }
            HStack(spacing: 6) {
                step("minus", -1)
                step("plus", 1)
            }
            HStack(spacing: 6) {
                if let remove {
                    Button(role: .destructive) { remove(); dismiss() } label: {
                        Image(systemName: "trash").foregroundStyle(WatchTheme.heart).frame(width: 46, height: 42).background(WatchTheme.heart.opacity(0.2), in: Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Supprimer la série"))
                }
                WideButton(title: "OK", color: WatchTheme.lime) {
                    save(Int(reps.rounded()), (kilos * 2).rounded() / 2)
                    dismiss()
                }
                .accessibilityIdentifier("note-done")
            }
        }
        .padding(.horizontal, 4)
        .navigationTitle(title)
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
        .accessibilityLabel(target == .reps ? tr("Répétitions") : tr("Poids en kilos")).accessibilityValue(value)
        .accessibilityAdjustableAction { change(target, $0 == .increment ? 1 : -1) }
    }

    private func step(_ symbol: String, _ sign: Double) -> some View {
        Button { change(field ?? .reps, sign) } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity, minHeight: 36).background(WatchTheme.card, in: Capsule())
        }
        .buttonRepeatBehavior(.enabled)
        .buttonStyle(.plain).accessibilityLabel(sign > 0 ? tr("Augmenter") : tr("Diminuer"))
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
                Text(tr(grouped: "\(report.sets) série\(report.sets > 1 ? "s" : "")") + (report.volume.map { " · \(Formatters.number_string($0, decimals: 0)) kg" } ?? ""))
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
                .accessibilityLabel(part.sets > 0 ? tr("\(part.muscle.title), \(part.sets) séries") : part.muscle.title)
            }
        }
    }
}
