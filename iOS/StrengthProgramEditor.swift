import SwiftUI
import iWorkoutShared

/// Éditeur adapté à la séance : exercices pour la musculation, étapes pour le reste.
struct ProgramEditor: View {
    let program: TrainingProgram
    let save: (TrainingProgram) -> Bool

    var body: some View {
        if program.activity == .strength { StrengthProgramEditor(program: program, save: save) } else { TrainingProgramEditor(program: program, save: save) }
    }
}

/// Prépare une séance de musculation sur une seule page : son nom, les muscles, puis le détail de chacun, ouvert sur place.
struct StrengthProgramEditor: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let program: TrainingProgram
    let save: (TrainingProgram) -> Bool
    @State private var name: String
    @State private var groups: [StrengthGroup]
    /// Muscles retirés : leurs réglages reviennent s'ils sont remis.
    @State private var removed: [Muscle: [StrengthGroup]] = [:]
    @State private var opened: UUID?
    @State private var isTyping = false
    @State private var discard = false
    @State private var saveFailed = false

    init(program: TrainingProgram, save: @escaping (TrainingProgram) -> Bool) {
        self.program = program
        self.save = save
        _name = State(initialValue: program.name)
        _groups = State(initialValue: StrengthGroup.groups(program.exercises ?? []))
    }

    private var muscles: [Muscle] { groups.map(\.muscle) }
    private var exercises: [StrengthExercise] { groups.flatMap(\.drafts).map(\.exercise) }
    private var hasChanges: Bool { name != program.name || exercises != program.exercises ?? [] }
    /// Sans nom saisi, la séance prend celui de ses muscles.
    private var result: TrainingProgram {
        var copy = program
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? StrengthGroup.name(muscles) : name
        copy.setExercises(exercises)
        return copy
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
                ThemedList {
                    Section(tr("Nom de la séance")) {
                        TextField(muscles.isEmpty ? tr("Par exemple : Haut du corps") : StrengthGroup.name(muscles), text: $name)
                            .font(.title3.weight(.semibold)).submitLabel(.done).accessibilityLabel(tr("Nom de la séance")).accessibilityIdentifier("training-name")
                    }
                    Section(tr("Muscles à travailler")) {
                        VStack(spacing: 10) {
                            MuscleFigure(sets: [:], muscles: muscles, height: 130, select: toggle)
                            FlowLayout(spacing: 8, fills: true) { ForEach(Muscle.allCases) { chip($0) } }
                        }
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    }
                    Section {
                        ForEach($groups) { $group in
                            StrengthGroupCard(group: $group, rank: (groups.firstIndex { $0.id == group.id } ?? 0) + 1, isOpen: opened == group.id,
                                              following: following(group), toggle: { show(opened == group.id ? nil : group.id, page) },
                                              next: { show(following(group)?.id, page) }, exercise: { exercise(group.muscle) })
                                .id(group.id)
                                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                                .moveDisabled(opened != nil)
                                .swipeActions(edge: .trailing) { SwipeButton(tr("Retirer"), "trash", .delete) { remove { $0.id == group.id } } }
                        }
                        .onMove { groups.move(fromOffsets: $0, toOffset: $1) }
                    } header: { Text(tr("Ton programme")) } footer: {
                        if groups.isEmpty { Text(tr("Les muscles que tu touches s’ajoutent ici.")) } else if groups.count > 1, opened == nil {
                            Text(tr("Maintiens un muscle puis glisse-le pour changer l’ordre."))
                        }
                    }
                }
                .listRowSpacing(8).listSectionSpacing(.compact)
            }
            .selects_numbers_on_focus()
            .safeAreaInset(edge: .bottom) { if !isTyping { bar } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
            .navigationTitle(tr("Musculation")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { if hasChanges { discard = true } else { dismiss() } } }
            }
            .confirmationDialog(tr("Abandonner les modifications ?"), isPresented: $discard, titleVisibility: .visible) {
                Button(tr("Abandonner"), role: .destructive) { dismiss() }
            }
            .alert(tr("Enregistrement impossible"), isPresented: $saveFailed) {
                Button(tr("Fermer")) {}
            } message: { Text(tr("La bibliothèque locale est inaccessible. Tes modifications restent ouvertes.")) }
        }
        // Glisser vers le bas range le clavier : la fiche ne doit pas se fermer avec lui.
        .interactiveDismissDisabled()
    }

    private var bar: some View {
        let program = result
        var problem: String?
        if groups.isEmpty { problem = tr("Touche au moins un muscle") } else {
            do { _ = try program.expanded() } catch { problem = error.localizedDescription }
        }
        let count = Set(muscles).count
        return VStack(spacing: 8) {
            Text(problem ?? tr("\(count) muscle\(count > 1 ? "s" : "") · ") + StrengthText.sets(program.setCount) + tr(" · environ \(max(1, Int((program.strengthSeconds / 60).rounded()))) min"))
                .font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary).multilineTextAlignment(.center)
                .accessibilityIdentifier("training-total")
            Button { if save(program) { dismiss() } else { saveFailed = true } } label: {
                Text(tr("Enregistrer")).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .iw_prominent().disabled(problem != nil).accessibilityIdentifier("training-save")
        }
        .padding(.horizontal, IWTheme.marginH).padding(.vertical, 10).background(.bar)
    }

    private func chip(_ muscle: Muscle) -> some View {
        let isOn = muscles.contains(muscle), shape = RoundedRectangle(cornerRadius: IWTheme.buttonCornerRadius, style: .continuous)
        return Button { toggle(muscle) } label: {
            Text(muscle.title).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(isOn ? IWTheme.textPrimary : IWTheme.textSecondary)
                .padding(.horizontal, 11).frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                .background(isOn ? muscle.color.opacity(0.18) : IWTheme.textSecondary.opacity(0.1), in: shape)
                .overlay { shape.strokeBorder(isOn ? muscle.color : .clear, lineWidth: 2) }
                .contentShape(shape)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("chip-" + muscle.rawValue)
    }

    private func following(_ group: StrengthGroup) -> StrengthGroup? {
        groups.firstIndex { $0.id == group.id }.flatMap { groups.indices.contains($0 + 1) ? groups[$0 + 1] : nil }
    }

    private func show(_ id: UUID?, _ page: ScrollViewProxy) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation { opened = id }
        guard let id else { return }
        // La carte ouverte plus haut se referme d'abord : la position de celle-ci change.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation { page.scrollTo(id, anchor: .top) }
        }
    }

    private func toggle(_ muscle: Muscle) {
        withAnimation {
            if muscles.contains(muscle) { remove { $0.muscle == muscle } } else {
                groups += removed.removeValue(forKey: muscle) ?? [StrengthGroup(muscle, [exercise(muscle)])]
            }
        }
    }

    private func remove(_ matches: (StrengthGroup) -> Bool) {
        let gone = groups.filter(matches)
        for (muscle, items) in Dictionary(grouping: gone, by: \.muscle) { removed[muscle] = items }
        if gone.contains(where: { $0.id == opened }) { opened = nil }
        groups.removeAll { group in gone.contains { $0.id == group.id } }
    }

    /// Un nouvel exercice part des dernières valeurs notées pour ce muscle.
    private func exercise(_ muscle: Muscle) -> StrengthExercise {
        let last = model.strength.history.items.reversed().lazy.compactMap { $0.log.last(muscle) }.first { $0.reps != nil || $0.kilos != nil }
        return StrengthExercise(muscle: muscle, reps: last?.reps ?? 10, kilos: last?.kilos)
    }
}

/// Un muscle du programme : son résumé, puis ses séries une fois touché.
private struct StrengthGroupCard: View {
    @Binding var group: StrengthGroup
    let rank: Int
    let isOpen: Bool
    let following: StrengthGroup?
    let toggle: () -> Void
    let next: () -> Void
    let exercise: () -> StrengthExercise

    var body: some View {
        VStack(spacing: 14) {
            Button(action: toggle) { header }
                .buttonStyle(.plain).accessibilityIdentifier("exercise-" + group.muscle.rawValue).accessibilityHint(isOpen ? tr("Referme le détail") : tr("Ouvre le détail des séries"))
            if isOpen {
                ForEach(Array($group.drafts.enumerated()), id: \.element.id) { index, $draft in
                    Divider()
                    StrengthDraftFields(draft: $draft, key: group.muscle.rawValue + (index == 0 ? "" : "-x\(index + 1)"),
                                        isLast: following == nil && index == group.drafts.count - 1,
                                        remove: group.drafts.count > 1 ? { withAnimation { group.drafts.removeAll { $0.id == draft.id } } } : nil)
                }
                Divider()
                VStack(spacing: 4) {
                    Button { withAnimation { group.drafts.append(.init(exercise())) } } label: {
                        Text(tr("Ajouter un autre exercice")).font(.subheadline).frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("exercise-add")
                    Button(action: next) {
                        Text(following.map { tr("Suivant : ") + $0.muscle.title } ?? tr("Terminé")).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                            .background(IWTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: IWTheme.buttonCornerRadius, style: .continuous))
                    }
                    .accessibilityIdentifier("exercise-next")
                }
                .buttonStyle(.plain).foregroundStyle(IWTheme.accent).padding(.bottom, 12)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("\(rank)").font(.subheadline.weight(.bold)).fontDesign(IWTheme.numbers).foregroundStyle(IWTheme.textPrimary)
                .frame(width: 30, height: 30).background(group.muscle.color.opacity(0.18), in: Circle())
                .overlay { Circle().strokeBorder(group.muscle.color, lineWidth: 2) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.muscle.title).font(.headline).foregroundStyle(IWTheme.textPrimary)
                Group {
                    if isOpen {
                        Text((group.drafts.count > 1 ? tr("\(group.drafts.count) exercices · ") : "") + StrengthText.sets(group.setCount))
                    } else {
                        ForEach(group.drafts) { draft in
                            if draft.exercise.title != group.muscle.title { Text(draft.exercise.title).foregroundStyle(IWTheme.textPrimary) }
                            Text(draft.exercise.lines.joined(separator: "\n")).monospacedDigit()
                        }
                    }
                }
                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
        }
        .frame(minHeight: 64).contentShape(Rectangle())
    }
}

/// Nom facultatif, puis une ligne par charge : « (répétitions × kilos) × séries », et le repos entre ces séries.
private struct StrengthDraftFields: View {
    @Environment(\.dynamicTypeSize) private var size
    @Binding var draft: StrengthDraft
    let key: String
    /// Dernier exercice de la séance : aucun repos après sa dernière série.
    let isLast: Bool
    let remove: (() -> Void)?

    private struct Held: Equatable { let index: Int, offset: CGFloat }
    /// Ligne tenue par sa poignée. Remis à nil tout seul si le geste est interrompu.
    @GestureState private var held: Held?
    /// Milieu de chaque ligne, pour savoir où celle-ci est posée.
    @State private var middles: [Int: CGFloat] = [:]
    @State private var chosen: Int?

    var body: some View {
        let lines = draft.lines, target = held.map { place($0.index, $0.offset) }
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                TextField(tr("Nom de l’exercice (facultatif)"), text: $draft.name).submitLabel(.done)
                    .padding(.horizontal, 12).frame(minHeight: IWTheme.touchTarget).background(Self.fill, in: Self.shape)
                    .accessibilityIdentifier("exercise-name-" + key)
                if let remove {
                    Button(tr("Retirer cet exercice"), systemImage: "trash", role: .destructive, action: remove)
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(IWTheme.metricHeartRate).frame(width: IWTheme.touchTarget, height: IWTheme.touchTarget)
                }
            }
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, item in
                block(index, item, isHeld: held?.index == index, isTarget: target == index && held?.index != index)
                if index < lines.count - 1 { insertion(index) }
            }
            Button { change { draft.insertLine(after: lines.count - 1) } } label: {
                Text(tr("Ajouter une ligne")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent).frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                    .overlay { Self.shape.strokeBorder(IWTheme.separator) }.contentShape(Self.shape)
            }
            .buttonStyle(.plain).disabled(draft.isFull).opacity(draft.isFull ? 0.45 : 1).accessibilityIdentifier("set-add-" + key)
            if lines.count > 1 {
                Text(tr("Glisse la poignée pour déplacer une ligne, touche-la pour la supprimer. Le + ajoute une ligne à cet endroit."))
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .coordinateSpace(.named("lines-" + key))
        .sensoryFeedback(.selection, trigger: target) { $0 != nil && $1 != nil }
    }

    /// En grands caractères, une valeur par rangée.
    private var isStacked: Bool { size >= .xxLarge }
    private static var fill: Color { IWTheme.textSecondary.opacity(0.1) }
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: IWTheme.buttonCornerRadius, style: .continuous) }

    /// Parenthèse ou signe « × ». Vide, il garde la place.
    private func sign(_ text: String = "", width: CGFloat = 12) -> some View {
        Text(text).font(isStacked ? .title2 : .title3).foregroundStyle(IWTheme.textSecondary).fixedSize().frame(width: width).accessibilityHidden(true)
    }

    private func place(_ index: Int, _ offset: CGFloat) -> Int {
        guard let start = middles[index] else { return index }
        return draft.lines.indices.min { abs((middles[$0] ?? .infinity) - start - offset) < abs((middles[$1] ?? .infinity) - start - offset) } ?? index
    }

    /// La saisie en cours est validée d'abord : l'action porte sur la valeur tapée.
    private func change(_ action: () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.snappy) { action() }
    }

    private func block(_ index: Int, _ item: StrengthDraft.Line, isHeld: Bool, isTarget: Bool) -> some View {
        line(index, item)
            .background { if isHeld { Self.shape.fill(IWTheme.surface).padding(-6).shadow(color: .black.opacity(0.25), radius: 8, y: 3) } }
            .overlay { if isTarget { Self.shape.strokeBorder(IWTheme.accent, lineWidth: 2).padding(-4) } }
            .offset(y: isHeld ? held?.offset ?? 0 : 0)
            .onGeometryChange(for: CGFloat.self) { [key] in $0.frame(in: .named("lines-" + key)).midY } action: { middles[index] = $0 }
            .zIndex(isHeld ? 1 : 0)
    }

    /// « (50 × 20) × 3 » sur une rangée ; dessous, la poignée et le repos entre ces séries.
    private func line(_ index: Int, _ item: StrengthDraft.Line) -> some View {
        let rank = index + 1
        let reps = cell(tr("Répétitions, ligne \(rank)"), "reps-", rank, unit: tr("rép."), (tr("Une répétition de moins"), tr("Une répétition de plus")), step: { draft.stepReps($0, at: index) }) {
            TextField("–", value: Binding(get: { item.reps }, set: { draft.setReps($0, at: index) }), format: .number).keyboardType(.numberPad)
        }
        let kilos = cell(tr("Poids en kilos, ligne \(rank)"), "kilos-", rank, unit: "kg", (tr("2,5 kilos de moins"), tr("2,5 kilos de plus")), step: { draft.stepKilos($0, at: index) }) {
            TextField("–", value: Binding(get: { item.kilos }, set: { draft.setKilos($0, at: index) }),
                      format: .number.locale(.app).precision(.fractionLength(0...2))).keyboardType(.decimalPad)
        }
        let times = cell(tr("Nombre de séries, ligne \(rank)"), "times-", rank, unit: item.times > 1 ? tr("séries") : tr("série"), (tr("Une série de moins"), tr("Une série de plus")), step: { draft.stepTimes($0, at: index) }) {
            TextField("1", value: Binding(get: { item.times }, set: { draft.setTimes($0, at: index) }), format: .number).keyboardType(.numberPad)
        }
        // Une série seule à la toute fin de la séance n'est suivie d'aucun repos.
        let rests = item.times > 1 || index < draft.lines.count - 1 || !isLast
        let moves = draft.lines.count > 1
        return VStack(spacing: isStacked ? 6 : 0) {
            if isStacked {
                HStack(spacing: 4) { sign("("); reps; sign() }
                HStack(spacing: 4) { sign("×"); kilos; sign(")") }
                HStack(spacing: 4) { sign("×"); times; sign() }
            } else {
                HStack(spacing: 2) {
                    sign("(", width: 8)
                    reps.frame(maxWidth: 94)
                    sign("×")
                    kilos
                    sign(")", width: 8)
                    sign("×")
                    times.frame(maxWidth: 94)
                }
            }
            if rests || moves {
                HStack(spacing: 0) {
                    if moves { handle(index) }
                    Group { if rests { rest(index, item) } else { Color.clear.frame(height: 1) } }.frame(maxWidth: .infinity)
                    // Même largeur que la poignée : le repos reste au milieu.
                    if moves { Color.clear.frame(width: IWTheme.touchTarget, height: 1) }
                }
            }
        }
    }

    /// Une valeur et son unité, entre ses deux boutons.
    private func cell(_ label: String, _ prefix: String, _ rank: Int, unit: String, _ names: (String, String), step: @escaping (Int) -> Void, @ViewBuilder field: () -> some View) -> some View {
        let suffix = "\(key)-\(rank)", width: CGFloat = isStacked ? 56 : 28
        return HStack(spacing: 0) {
            button("minus", names.0 + tr(", ligne \(rank)"), prefix + "less-" + suffix) { step(-1) }.frame(width: width)
            VStack(spacing: 0) {
                field().multilineTextAlignment(.center).font((isStacked ? Font.title3 : .headline).weight(.semibold)).fontDesign(IWTheme.numbers).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                    .minimumScaleFactor(0.7).accessibilityLabel(label).accessibilityIdentifier(prefix + suffix)
                Text(unit).font(.caption).lineLimit(1).fixedSize().foregroundStyle(IWTheme.textSecondary).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            button("plus", names.1 + tr(", ligne \(rank)"), prefix + "more-" + suffix) { step(1) }.frame(width: width)
        }
        .frame(maxWidth: .infinity, minHeight: 54).padding(.vertical, isStacked ? 6 : 0).fixedSize(horizontal: false, vertical: true).background(Self.fill, in: Self.shape)
    }

    private func button(_ symbol: String, _ label: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            action()
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(IWTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 54).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(label).accessibilityIdentifier(identifier)
    }

    /// Glissée, la poignée déplace la ligne ; touchée, elle propose les mêmes gestes en boutons.
    private func handle(_ index: Int) -> some View {
        let rank = index + 1, last = draft.lines.count - 1
        return Image(systemName: "line.3.horizontal").font(.body.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
            .frame(width: IWTheme.touchTarget, height: IWTheme.touchTarget).contentShape(Rectangle())
            .onTapGesture { chosen = index }
            .highPriorityGesture(DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .updating($held) { value, state, _ in state = Held(index: index, offset: value.translation.height) }
                .onEnded { value in
                    let target = place(index, value.translation.height)
                    change { draft.moveLine(index, to: target) }
                })
            .confirmationDialog(tr(grouped: "Ligne \(rank)"), isPresented: Binding(get: { chosen == index }, set: { if !$0 { chosen = nil } }), titleVisibility: .visible) {
                if index > 0 { Button(tr("Monter")) { change { draft.moveLine(index, to: index - 1) } } }
                if index < last { Button(tr("Descendre")) { change { draft.moveLine(index, to: index + 1) } } }
                Button(tr("Supprimer cette ligne"), role: .destructive) { change { draft.removeLine(index) } }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(tr(grouped: "Ligne \(rank)")).accessibilityAddTraits(.isButton)
            .accessibilityHint(tr("Déplacer ou supprimer")).accessibilityIdentifier("set-handle-\(key)-\(rank)")
    }

    /// Trait entre deux lignes : son « + » en ajoute une à cet endroit.
    private func insertion(_ index: Int) -> some View {
        HStack(spacing: 8) {
            VStack { Divider() }
            Button { change { draft.insertLine(after: index) } } label: {
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(IWTheme.accent).frame(width: IWTheme.touchTarget, height: IWTheme.touchTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(draft.isFull).opacity(draft.isFull ? 0.45 : 1)
            .accessibilityLabel(tr(grouped: "Ajouter une ligne après la ligne \(index + 1)")).accessibilityIdentifier("set-insert-\(key)-\(index + 1)")
            VStack { Divider() }
        }
        .padding(.vertical, isStacked ? 0 : -8)
    }

    private func rest(_ index: Int, _ item: StrengthDraft.Line) -> some View {
        let value = item.rest == 0 ? tr("aucun") : StrengthText.clock(Double(item.rest)), title = item.times > 1 ? tr("Repos entre les séries") : tr("Repos ensuite")
        return Menu {
            Picker(title, selection: Binding(get: { item.rest }, set: { draft.setRest($0, at: index) })) {
                ForEach(StrengthExercise.restChoices, id: \.self) { Text($0 == 0 ? tr("Aucun repos") : StrengthText.clock(Double($0))).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "timer").imageScale(.small)
                Text(title + " : " + value).monospacedDigit().lineLimit(isStacked ? 2 : 1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent).frame(minHeight: IWTheme.touchTarget).contentShape(Rectangle())
        }
        .accessibilityLabel(title + tr(", ligne \(index + 1)")).accessibilityValue(value).accessibilityIdentifier("rest-\(key)-\(index + 1)")
    }
}

struct StrengthExerciseRow: View {
    let exercise: StrengthExercise

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(exercise.muscle.color).frame(width: 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.title).font(.headline)
                Text(exercise.lines.joined(separator: "\n")).font(.subheadline).monospacedDigit()
                Text((exercise.title == exercise.muscle.title ? "" : exercise.muscle.title + " · ") + StrengthText.rest(exercise))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3).accessibilityElement(children: .combine)
    }
}

/// Nombre d'exercices et de séries, volume et durée prévus.
struct StrengthProgramSummary: View {
    @Environment(\.dynamicTypeSize) private var size
    let program: TrainingProgram

    static func sets(_ exercises: [StrengthExercise]) -> [Muscle: Int] {
        exercises.reduce(into: [:]) { $0[$1.muscle, default: 0] += $1.sets.count }
    }

    var body: some View {
        let figures = [(tr("Exercices"), "\(program.exercises?.count ?? 0)"), (tr("Séries"), "\(program.setCount)"),
                       program.plannedKilos.map { (tr("Kilos soulevés"), StrengthText.volume($0)) },
                       (tr("Durée estimée"), "\(max(1, Int((program.strengthSeconds / 60).rounded()))) min")].compactMap { $0 }
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(figures, id: \.0) { title, value in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(value).font(.title2.weight(.semibold)).fontDesign(IWTheme.numbers).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(title).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(IWTheme.textSecondary.opacity(0.1), in: RoundedRectangle(cornerRadius: IWTheme.buttonCornerRadius, style: .continuous))
                    .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value)
                }
            }
            Text(tr("Durée : 40 secondes par série, plus les repos.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
        .padding(.vertical, 4).accessibilityElement(children: .contain).accessibilityIdentifier("strength-figures")
    }
}

/// Séries prévues et séries faites, exercice par exercice.
struct StrengthPlanReview: View {
    let exercises: [StrengthExercise]
    let log: StrengthLog?

    var body: some View {
        if let log {
            let result = StrengthPlan.compare(exercises, with: log)
            Section(tr("Par exercice")) {
                ForEach(result.rows, id: \.exercise.id) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.exercise.title).font(.headline)
                        Text(tr("Prévu : ") + row.exercise.summary).font(.subheadline)
                        Text(tr("Fait : ") + (row.sets.isEmpty ? tr("aucune série") : "\(row.sets.count)/\(row.exercise.sets.count) · " + Self.text(row.sets)))
                            .font(.subheadline).foregroundStyle(row.sets.count == row.exercise.sets.count ? IWTheme.metricElevation : IWTheme.metricPace)
                    }
                    .padding(.vertical, 3).accessibilityElement(children: .combine)
                }
            }
            if !result.extra.isEmpty {
                Section(tr("En plus du programme")) {
                    ForEach(result.extra) { set in LabeledContent(set.muscle.title, value: Self.text([set])) }
                }
            }
        } else { Text(tr("Aucune série notée dans cette séance.")).foregroundStyle(IWTheme.textSecondary) }
    }

    private static func text(_ sets: [StrengthSet]) -> String {
        StrengthTarget.lines(sets.map { StrengthTarget(reps: $0.reps, kilos: $0.kilos) }).joined(separator: ", ")
    }
}
