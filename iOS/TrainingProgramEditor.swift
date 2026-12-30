import Charts
import SwiftUI
import iWorkoutShared

extension TrainingBlock {
    var tint: Color {
        switch rpe {
        case 0...3: IWTheme.metricCadence
        case 4...6: IWTheme.metricPace
        default: IWTheme.metricHeartRate
        }
    }
}

struct TrainingForecastView: View {
    let program: TrainingProgram
    let zones: HeartRateZones
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        switch Result(catching: { try program.forecast(zones: zones) }) {
        case .success(let forecast):
            VStack(alignment: .leading, spacing: 10) {
                Text(tr(grouped: "\(forecast.steps.count) étapes · \(forecast.unknown == 0 ? tr("Estimation") : tr("Estimation partielle"))"))
                    .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                if forecast.seconds > 0 {
                    let distance = model.settings.unitSystem == .imperial
                        ? Formatters.distance_string_imperial(meters: forecast.meters)
                        : Formatters.distance_string(meters: forecast.meters)
                    Text(Formatters.duration_string(seconds: forecast.seconds) + (program.activity.hasDistance ? " · " + distance : ""))
                        .font(.title2.bold().monospacedDigit())
                }
                Canvas { context, size in
                    let width = size.width / Double(forecast.steps.count)
                    for (i, step) in forecast.steps.enumerated() {
                        let top = size.height * (1 - (Double(step.rpe) + 1) / 11)
                        let bar = CGRect(x: Double(i) * width, y: top, width: max(width * 0.80, width - 3),
                                         height: size.height - top)
                        context.fill(Path(roundedRect: bar, cornerRadius: min(3, width / 4)), with: .color(step.tint))
                    }
                }.frame(height: 60).accessibilityHidden(true)
                if forecast.seconds > 0 {
                    ForEach(0..<3, id: \.self) { i in
                        let titles = [tr("Facile · 0 à 3"), tr("Modéré · 4 à 6"), tr("Soutenu · 7 à 10")]
                        let colors = [IWTheme.metricCadence, IWTheme.metricPace, IWTheme.metricHeartRate]
                        LabeledContent {
                            Text("\(Formatters.number_string(forecast.minutesByIntensity[i], decimals: 1)) min")
                        } label: {
                            Label(titles[i], systemImage: "circle.fill").foregroundStyle(colors[i])
                        }
                    }.font(.caption.monospacedDigit())
                    Text(tr(grouped: "Charge prévue · \(Formatters.number_string(forecast.plannedLoad, decimals: 0)) unités"))
                        .font(.subheadline.bold())
                }
                if forecast.unknown > 0 {
                    Text(tr(grouped: "\(Plural.text(forecast.unknown, "étape")) sans durée connue (manuelle, kcal ou D+), hors totaux.")).font(.footnote)
                }
                Text(tr(grouped: "Une barre par étape. Sa hauteur traduit la difficulté visée sur 10. Charge = somme des minutes × difficulté.\(program.activity.hasDistance ? tr(" Allure au milieu de la plage ou allure de référence.") : "")")).font(.caption).foregroundStyle(IWTheme.textSecondary)
            }.padding(.vertical, 6)
        case .failure(let error):
            Label(error.localizedDescription, systemImage: "info.circle").font(.footnote).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

struct TrainingProgramEditor: View {
    @State var program: TrainingProgram
    let save: (TrainingProgram) -> Bool
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var discard = false
    @State private var saveFailed = false
    @State private var editing: TrainingBlockDraft?

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    TextField(tr("Nom de la séance"), text: $program.name).accessibilityIdentifier("training-name")
                    Picker(tr("Type d’activité"), selection: Binding(get: { program.activity }, set: { program.setActivity($0) })) {
                        ForEach(WorkoutSport.allCases.filter(\.hasDistance), id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("training-sport")
                    Toggle(tr("Favori"), isOn: $program.favorite)
                    if program.activity.hasDistance {
                        TimeControl(label: tr("Référence / km"), value: $program.easyPace, bounds: 60...3600, increment: 5)
                    }
                }
                if !program.suitsActivity {
                    Section {
                        Button(tr("Adapter les étapes")) { withAnimation { program.adaptToActivity() } }.accessibilityIdentifier("training-adapt")
                    } footer: {
                        Text(tr("Les fins d’étape que ce type d’activité ne mesure pas deviennent manuelles, et leurs cibles libres."))
                    }
                }
                TrainingForecastView(program: program, zones: model.settings.heartRateZones)
                TrainingBlockList(blocks: $program.blocks, editing: $editing, sport: program.activity)
                Section("Apple Watch") {
                    TrainingWatchPreview(program: program, zones: model.settings.heartRateZones)
                }
            }
            // Sur la liste, pas sur une section : attachée à des lignes, la fenêtre refermait tout l'éditeur.
            .sheet(item: $editing) { draft in
                TrainingBlockEditor(block: draft.block, sport: program.activity) { edited in
                    withAnimation {
                        program.blocks = draft.isNew ? TrainingOutline.appending(edited, to: draft.group, in: program.blocks)
                            : TrainingOutline.replacing(edited, in: program.blocks)
                    }
                }
            }
            .navigationTitle(tr("Composer")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { discard = true } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Enregistrer")) {
                        if save(program) { dismiss() } else { saveFailed = true }
                    }
                    .disabled((try? program.expanded(zones: model.settings.heartRateZones)) == nil)
                    .accessibilityIdentifier("training-save")
                }
                ToolbarItem(placement: .bottomBar) { EditButton() }
            }
            .confirmationDialog(tr("Abandonner les modifications ?"), isPresented: $discard, titleVisibility: .visible) {
                Button(tr("Abandonner"), role: .destructive) { dismiss() }
            }
            .alert(tr("Enregistrement impossible"), isPresented: $saveFailed) {
                Button(tr("Fermer")) {}
            } message: { Text(tr("La bibliothèque locale est inaccessible. Tes modifications restent ouvertes.")) }
        }.interactiveDismissDisabled()
    }
}

/// Bloc ouvert dans l'éditeur, avec la série qui recevra un nouveau bloc.
private struct TrainingBlockDraft: Identifiable {
    let block: TrainingBlock
    var group: UUID?
    var isNew = false
    var id: UUID { block.id }
}

/// Déroulé complet de la séance dans une seule liste : une étape se glisse d'une série à l'autre,
/// ou en dehors. Une série se déplace avec tout son contenu.
private struct TrainingBlockList: View {
    @Binding var blocks: [TrainingBlock]
    @Binding var editing: TrainingBlockDraft?
    let sport: WorkoutSport
    /// Change l'identité des lignes après un déplacement refusé : la liste a déjà bougé la ligne à l'écran.
    @State private var refusals = 0

    var body: some View {
        let rows = TrainingOutline.rows(blocks)
        Section {
            ForEach(rows) { row in
                line(row)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    // Une fin de série reste « déplaçable » : la figer interdirait aussi de déposer dessus.
                    // `TrainingOutline.moving` ignore son propre déplacement.
                    .deleteDisabled(row.isEnd)
            }
            .onMove { source, target in
                guard let from = source.first else { return }
                let moved = TrainingOutline.moving(blocks, from: from, to: target)
                if moved == blocks { refusals += 1 } else { withAnimation { blocks = moved } }
            }
            .onDelete { offsets in
                let ids = offsets.map { rows[$0].block.id }
                withAnimation { for id in ids { blocks = TrainingOutline.removing(id, from: blocks) } }
            }
            .id(refusals)
            add(tr("Ajouter une étape ou une série"), to: nil, depth: 0).accessibilityIdentifier("training-add-block")
        } header: {
            Text(tr("Déroulé"))
        } footer: {
            Text(tr("Touche un bloc pour le modifier. Maintiens-le puis glisse-le pour le déplacer, y compris dans une série ou en dehors. Balaye vers la droite pour le dupliquer, vers la gauche pour le retirer."))
        }
    }

    @ViewBuilder private func line(_ row: TrainingOutline.Row) -> some View {
        if row.isEnd {
            HStack(spacing: 10) {
                guides(row.depth + 1)
                VStack(alignment: .leading, spacing: 4) {
                    if row.block.children.isEmpty {
                        Text(tr("Série vide. Glisse une étape ici ou ajoutes-en une.")).font(.footnote).foregroundStyle(IWTheme.textSecondary)
                    }
                    add(tr("Ajouter à \(row.block.iterations) × \(row.block.title)"), to: row.block.id, depth: row.depth + 1).font(.subheadline)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("training-group-end")
        } else {
            Button { editing = TrainingBlockDraft(block: row.block) } label: {
                HStack(spacing: 10) {
                    guides(row.depth)
                    TrainingBlockRow(block: row.block, sport: sport, listsChildren: false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(row.depth == 0 ? "" : tr("Dans une série, niveau \(row.depth)"))
            .accessibilityIdentifier("training-block")
            // Pas de menu contextuel : son appui long empêcherait de glisser la ligne.
            .accessibilityAction(named: tr("Monter")) { step(row, down: false) }
            .accessibilityAction(named: tr("Descendre")) { step(row, down: true) }
            .swipeActions(edge: .leading) {
                SwipeButton(tr("Dupliquer"), "plus.square.on.square", .duplicate) { duplicate(row) }
            }
        }
    }

    /// Un trait par série qui contient la ligne.
    @ViewBuilder private func guides(_ depth: Int) -> some View {
        if depth > 0 {
            HStack(spacing: 8) {
                ForEach(0..<depth, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5).fill(IWTheme.metricPower.opacity(0.55)).frame(width: 3)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func add(_ title: String, to group: UUID?, depth: Int) -> some View {
        Menu {
            ForEach(TrainingBlock.Role.allCases, id: \.self) { role in
                if role != .group || depth < 4 {
                    Button(role.title(for: sport)) {
                        editing = TrainingBlockDraft(block: role == .group
                                        ? TrainingBlock(.group, children: [firstStep], iterations: 3, recoverySeconds: 60)
                                        : TrainingBlock(role, role == .free ? .open : .time), group: group, isNew: true)
                    }
                }
            }
        } label: { Label(title, systemImage: "plus.circle.fill").multilineTextAlignment(.leading) }
    }

    /// Première étape d'une série neuve : 400 m quand la distance se mesure, sinon une série à valider soi-même.
    private var firstStep: TrainingBlock { sport.hasDistance ? .init(.work, .meters, 400) : .init(.work, .open) }

    private func step(_ row: TrainingOutline.Row, down: Bool) {
        withAnimation { blocks = TrainingOutline.stepping(blocks, row.block.id, down: down) }
    }

    private func duplicate(_ row: TrainingOutline.Row) {
        withAnimation { blocks = TrainingOutline.duplicating(row.block.id, in: blocks) }
    }
}

struct TrainingBlockRow: View {
    let block: TrainingBlock
    var sport = WorkoutSport.run
    /// Faux quand le contenu d'une série est déjà affiché dessous.
    var listsChildren = true

    var body: some View {
        HStack {
            RoundedRectangle(cornerRadius: 2)
                .fill(block.role == .group ? IWTheme.metricPower : block.tint).frame(width: 5)
            VStack(alignment: .leading, spacing: 4) {
                if block.role == .group {
                    Text("\(block.iterations) × \(block.title)").font(.headline)
                    if listsChildren {
                        Text(block.children.map { child in
                            child.role == .group ? "\(child.iterations) × \(child.title)" : "\(child.title(for: sport)) · \(child.goalText)"
                        }.joined(separator: " + ")).font(.subheadline)
                    }
                    if block.recoverySeconds > 0, block.iterations > 1 {
                        Text(tr(grouped: "\(Formatters.duration_string(seconds: block.recoverySeconds)) entre les répétitions"))
                            .font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }
                } else {
                    Text("\(block.title(for: sport)) · \(block.goalText)").font(.headline)
                    Text("\(block.targetText) · \(block.rpe)/10").font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle()).padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

struct TimeControl: View {
    let label: String
    @Binding var value: Double
    var bounds: ClosedRange<Double> = 1...86400
    var increment: Double = 1

    var body: some View {
        Stepper(value: $value, in: bounds, step: increment) {
            LabeledContent(label, value: Formatters.duration_string(seconds: value)).monospacedDigit()
        }
    }
}

private struct TrainingBlockEditor: View {
    @State var block: TrainingBlock
    let sport: WorkoutSport
    let save: (TrainingBlock) -> Void
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var validation: String? {
        // Le contenu d'une série se règle dans le déroulé : seuls ses propres réglages comptent ici.
        var checked = block
        if block.role == .group { checked.children = [.init(.work)] }
        do {
            _ = try TrainingProgram(name: tr("Bloc"), blocks: [checked], activity: sport).expanded(zones: model.settings.heartRateZones)
            return nil
        } catch { return error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    TextField(tr("Consigne facultative"), text: $block.name)
                    if block.role != .group {
                        Picker(tr("Type"), selection: $block.role) {
                            ForEach(TrainingBlock.Role.allCases.filter { $0 != .group }, id: \.self) { Text($0.title(for: sport)).tag($0) }
                        }
                        Stepper(tr(grouped: "Difficulté visée · \(block.rpe)/10"), value: $block.rpe, in: 0...10)
                    }
                }
                if block.role == .group {
                    Section {
                        Stepper(tr(grouped: "Répéter \(block.iterations) fois"), value: $block.iterations, in: 1...50)
                        if block.iterations > 1 {
                            TimeControl(label: tr("Récupération"), value: $block.recoverySeconds, bounds: 0...86400, increment: 5)
                            if block.recoverySeconds > 0 { Toggle(tr("Récupération passive"), isOn: $block.passiveRecovery) }
                        }
                    } footer: {
                        Text(tr("La récupération s’insère uniquement entre les répétitions. Pour des récupérations personnalisées, règle ce délai sur zéro puis ajoute tes propres blocs dans le déroulé."))
                    }
                } else {
                    goalSection
                    targetSection
                }
                if let validation { Text(validation).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
            }
            .navigationTitle(block.role.title(for: sport)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Valider")) { save(block); dismiss() }.disabled(validation != nil)
                }
            }
        }.interactiveDismissDisabled()
    }

    private var goalSection: some View {
        Section(tr("Fin de l’étape")) {
            Picker(tr("Objectif"), selection: $block.goal) {
                ForEach(TrainingBlock.Goal.allCases.filter { $0.isAvailable(for: sport) || $0 == block.goal }, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) }
            }.onChange(of: block.goal) { _, goal in
                switch goal {
                case .meters: block.value = 400
                case .calories: block.value = 100
                case .ascent: block.value = 30
                default: block.value = 300
                }
            }
            switch block.goal {
            case .time:
                TimeControl(label: tr("Durée"), value: $block.value, increment: 60)
                number(tr("Durée exacte en secondes"), $block.value)
            case .meters: number(tr("Mètres"), $block.value)
            case .calories: number(tr("Kilocalories"), $block.value)
            case .ascent: number(tr("Dénivelé positif en m"), $block.value)
            case .open: Text(tr("Passe à la suite quand tu le souhaites.")).font(.footnote)
            }
        }
    }

    private func number(_ label: String, _ value: Binding<Double>) -> some View {
        LabeledContent(label) {
            TextField(label, value: value, format: .number.locale(.app).grouping(.never)).keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).frame(maxWidth: 105).monospacedDigit()
        }
    }

    private var targetSection: some View {
        Section(tr("Intensité et alertes")) {
            Picker(tr("Cible"), selection: $block.target) {
                ForEach(TrainingBlock.Target.allCases.filter { $0.isAvailable(for: sport) || $0 == block.target }, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) }
            }.onChange(of: block.target) { _, target in
                block.setProgressive(false)
                switch target {
                case .pace: (block.lower, block.upper) = sport == .walk ? (640, 680) : (295, 305)
                case .speed: (block.lower, block.upper) = sport == .walk ? (5, 6) : (11, 12)
                case .heart: (block.lower, block.upper) = (130, 145)
                case .watts, .powerZone: (block.lower, block.upper) = (200, 230)
                case .cadence: (block.lower, block.upper) = (165, 175)
                case .heartZone: block.zone = 2
                case .none: break
                }
            }
            if block.target == .heartZone || block.target == .powerZone {
                Stepper(tr(grouped: "Zone \(block.zone)"), value: $block.zone, in: 1...(block.target == .heartZone ? 5 : 7))
            }
            if block.target == .pace {
                bounds(block.isProgressive ? tr("Au début") : nil, $block.lower, $block.upper)
            } else if block.target == .heartZone {
                if let zone = block.range(model.settings.heartRateZones) {
                    Text(tr(grouped: "Selon tes réglages · \(Int(zone.lowerBound)) à \(Int(zone.upperBound)) bpm"))
                        .font(.footnote).foregroundStyle(IWTheme.textSecondary)
                }
            } else if block.target != .none {
                if block.target == .powerZone {
                    Text(tr("Renseigne les bornes personnelles de cette zone en watts.")).font(.footnote)
                }
                bounds(block.isProgressive ? tr("Au début") : nil, $block.lower, $block.upper)
                let limits = block.target.allowed
                Text(tr(grouped: "Plage admise · \(limits.lowerBound.formatted()) à \(limits.upperBound.formatted()) \(block.target.unit)"))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
            if block.target.canProgress { progression }
        }
    }

    @ViewBuilder private func bounds(_ title: String?, _ lower: Binding<Double>, _ upper: Binding<Double>) -> some View {
        if let title { Text(title).font(.subheadline.bold()).foregroundStyle(IWTheme.textSecondary) }
        if block.target == .pace {
            TimeControl(label: tr("Rapide / km"), value: lower, bounds: 60...3600)
            TimeControl(label: tr("Lente / km"), value: upper, bounds: 60...3600)
        } else {
            number(tr("Minimum · \(block.target.unit)"), lower)
            number(tr("Maximum · \(block.target.unit)"), upper)
        }
    }

    @ViewBuilder private var progression: some View {
        if block.canProgress {
            Toggle(tr("Cible progressive"), isOn: Binding(get: { block.isProgressive }, set: { on in withAnimation { block.setProgressive(on) } }))
                .accessibilityIdentifier("training-progressive")
            if block.isProgressive {
                bounds(tr("À la fin"), Binding(get: { block.endLower ?? block.lower }, set: { block.endLower = $0 }),
                       Binding(get: { block.endUpper ?? block.upper }, set: { block.endUpper = $0 }))
                TargetRamp(block: block, zones: model.settings.heartRateZones)
                Text(tr("La plage visée glisse du début à la fin de l’étape, sur la montre comme sur l’iPhone. L’app Exercice d’Apple ne connaît pas ce réglage : elle alerte sur toute la plage, du départ à l’arrivée."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        } else {
            Text(tr("Une cible progressive demande une fin mesurable : durée, distance, calories ou dénivelé."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

/// Plage visée du début à la fin de l'étape, telle que la montre la suivra.
private struct TargetRamp: View {
    let block: TrainingBlock
    let zones: HeartRateZones

    var body: some View {
        let points = (0...20).compactMap { step in
            block.range(zones, at: Double(step) / 20).map { (x: Double(step) / 20, range: $0) }
        }
        if points.count == 21, let envelope = block.envelope(zones) {
            // Plus haut = plus soutenu : l'axe de l'allure est inversé.
            let margin = (envelope.upperBound - envelope.lowerBound) * 0.12
            let low = envelope.lowerBound - margin, high = envelope.upperBound + margin
            Chart(points, id: \.x) { point in
                AreaMark(x: .value(tr("Avancement"), point.x), yStart: .value(tr("Minimum"), point.range.lowerBound),
                         yEnd: .value(tr("Maximum"), point.range.upperBound))
                    .foregroundStyle(block.tint.opacity(0.25))
                LineMark(x: .value(tr("Avancement"), point.x), y: .value(tr("Milieu"), (point.range.lowerBound + point.range.upperBound) / 2))
                    .foregroundStyle(block.tint).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: block.target == .pace, dataType: Double.self) { $0 = [low, high] })
            .chartXScale(domain: 0...1)
            .chartXAxis {
                AxisMarks(values: [0, 0.5, 1]) { mark in
                    AxisGridLine()
                    AxisValueLabel(anchor: mark.index == 0 ? .topLeading : mark.index == 2 ? .topTrailing : .top) {
                        Text([tr("Début"), tr("Moitié"), tr("Fin")][mark.index])
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { mark in
                    AxisGridLine()
                    AxisValueLabel { if let value = mark.as(Double.self) { Text(block.target.formatted(value)) } }
                }
            }
            .frame(height: 130).padding(.vertical, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr(grouped: "Cible progressive : \(block.targetText)"))
        }
    }
}
