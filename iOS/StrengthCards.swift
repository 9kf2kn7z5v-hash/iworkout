import Charts
import SwiftUI
import iWorkoutShared

/// En-tête commun aux cartes de musculation.
struct StrengthPanel<Content: View>: View {
    let card: SessionCard
    let icon: String
    var edit: (() -> Void)? = nil
    @ViewBuilder let content: Content

    var body: some View {
        OverviewPanel {
            HStack {
                CardTitle(card.title, icon)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("overview-" + card.rawValue)
                Spacer(minLength: 0)
                if let edit {
                    Button(tr("Modifier"), action: edit).font(.subheadline).frame(minHeight: 32).accessibilityIdentifier("strength-edit")
                }
            }
            content
        }
    }
}

/// Cartes de la page d'une séance de musculation.
struct StrengthSessionCards: View {
    @Environment(PhoneAppModel.self) private var model
    let card: SessionCard
    let detail: SessionDetailModel
    @State private var edits = false
    @State private var opensProgress = false

    private var session: RunningSession { detail.session }

    var body: some View {
        let log = model.strength.log(session)
        Group {
            if let log {
                let report = StrengthReport(log, heart: session.heartRateSamples, pauses: session.pauses)
                switch card {
                case .muscles: muscles(log, report)
                case .strengthFlow: if report.hasTimes { StrengthPanel(card: card, icon: "waveform.path.ecg") { StrengthFlow(session: session, report: report) } }
                case .strengthEffort: if report.hasTimes { effort(report) }
                case .strengthSets: StrengthPanel(card: card, icon: "list.number", edit: { edits = true }) { StrengthSetList(report: report) }
                case .strengthProgress: progress(report)
                case .strengthWeek: week
                default: EmptyView()
                }
            } else if card == .muscles {
                StrengthPanel(card: card, icon: "figure.strengthtraining.traditional") {
                    Text(tr("Quels muscles as-tu travaillés ?")).font(.headline)
                    PlainHint(tr("Indique-les pour suivre ta semaine et ta progression."))
                    Button { edits = true } label: { Text(tr("Choisir les muscles")).frame(maxWidth: .infinity, minHeight: 32) }
                        .buttonStyle(.borderedProminent).foregroundStyle(IWTheme.onAccent).accessibilityIdentifier("strength-add")
                }
            }
        }
        .sheet(isPresented: $edits) { StrengthEditor(session: session) }
    }

    private func muscles(_ log: StrengthLog, _ report: StrengthReport) -> some View {
        StrengthPanel(card: card, icon: "figure.strengthtraining.traditional", edit: { edits = true }) {
            MuscleFigure(sets: Dictionary(uniqueKeysWithValues: report.parts.filter { $0.sets > 0 }.map { ($0.muscle, $0.sets) }), muscles: log.muscles)
            VStack(spacing: 10) {
                ForEach(report.parts) { part in
                    HStack(spacing: 8) {
                        Circle().fill(part.muscle.color).frame(width: 10, height: 10)
                        Text(part.muscle.title).foregroundStyle(IWTheme.textPrimary)
                        Spacer(minLength: 8)
                        Text([part.sets > 0 ? StrengthText.sets(part.sets) : nil, part.volume.map(StrengthText.volume)].compactMap { $0 }.joined(separator: " · "))
                            .fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                    }
                    .font(.subheadline).accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func effort(_ report: StrengthReport) -> some View {
        let work = report.work ?? 0, rest = report.lines.compactMap(\.rest).reduce(0, +)
        return StrengthPanel(card: card, icon: "timer") {
            if rest > 0 {
                GeometryReader { proxy in
                    HStack(spacing: 3) {
                        Capsule().fill(IWTheme.accent).frame(width: max(8, (proxy.size.width - 3) * work / (work + rest)))
                        Capsule().fill(IWTheme.textSecondary.opacity(0.3))
                    }
                }
                .frame(height: 10).accessibilityHidden(true)
            }
            OverviewRow(title: tr("Temps sous effort"), value: Formatters.duration_string(seconds: work))
            OverviewRow(title: tr("Durée moyenne d’une série"), value: Formatters.duration_string(seconds: work / Double(max(1, report.lines.filter { $0.work != nil }.count))))
            if let mean = report.meanRest { OverviewRow(title: tr("Repos moyen"), value: Formatters.duration_string(seconds: mean)) }
            if let longest = report.lines.compactMap(\.rest).max(), report.lines.count > 2 { OverviewRow(title: tr("Repos le plus long"), value: Formatters.duration_string(seconds: longest)) }
            if let drop = report.meanDrop {
                OverviewRow(title: tr("Baisse du cœur au repos"), value: tr("−\(Formatters.number_string(drop, decimals: 0)) bpm"))
                PlainHint(tr("De combien ton cœur ralentit en moyenne entre deux séries."))
            }
        }
    }

    @ViewBuilder private func progress(_ report: StrengthReport) -> some View {
        let key = SessionJournal.key(session), history = model.strength.history
        let rows = report.parts.compactMap { part in history.previous(part.muscle, before: session.startDate, excluding: key).map { (part, $0) } }
        if !rows.isEmpty {
            StrengthPanel(card: card, icon: "chart.line.uptrend.xyaxis") {
                ForEach(rows, id: \.0.id) { part, before in
                    let record = history.record(part.muscle, before: session.startDate, excluding: key)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(part.muscle.color).frame(width: 10, height: 10)
                            Text(part.muscle.title).fontWeight(.semibold).foregroundStyle(IWTheme.textPrimary)
                            if let best = part.heaviest, let record, best > record {
                                Label(tr("Plus lourd"), systemImage: "trophy.fill").font(.caption.weight(.semibold)).foregroundStyle(IWTheme.metricElevation)
                            }
                            Spacer(minLength: 4)
                            Text(tr("comparé au ") + before.date.formatted(.dateTime.locale(.app).day().month(.abbreviated)))
                                .font(.caption).foregroundStyle(IWTheme.textSecondary)
                        }
                        FlowLayout(spacing: 14) {
                            figure(tr("Séries"), "\(part.sets)", StrengthText.change(Double(part.sets - before.part.sets)))
                            if let volume = part.volume {
                                figure(tr("Total"), StrengthText.volume(volume), before.part.volume.flatMap { StrengthText.change((volume - $0).rounded(), " kg") })
                            }
                            if let best = part.heaviest { figure(tr("Maximum"), StrengthText.kilos(best), before.part.heaviest.flatMap { StrengthText.change(best - $0, " kg") }) }
                        }
                    }
                    .font(.subheadline).accessibilityElement(children: .combine)
                    if part.id != rows.last?.0.id { Divider() }
                }
                PlainHint(tr("Tous les exercices d’un même muscle sont comparés ensemble."))
                Button { opensProgress = true } label: { Label(tr("Toute ma progression"), systemImage: "chart.xyaxis.line").font(.subheadline.weight(.semibold)).frame(minHeight: IWTheme.touchTarget) }
            }
            .opens_card { opensProgress = true }
            .navigationDestination(isPresented: $opensProgress) { StrengthPage(muscle: rows.first?.0.muscle) }
        }
    }

    private func figure(_ title: String, _ value: String, _ change: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                if let change { Text(change).font(.footnote).monospacedDigit().foregroundStyle(change.hasPrefix("+") ? IWTheme.metricElevation : IWTheme.textSecondary) }
            }
            Text(title).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }

    @ViewBuilder private var week: some View {
        if let interval = Calendar.current.dateInterval(of: .weekOfYear, for: session.startDate) {
            StrengthPanel(card: card, icon: "calendar") {
                StrengthWeek(interval: interval, now: min(Date(), interval.end.addingTimeInterval(-1)))
            }
        }
    }
}

/// Séries par muscle pendant une semaine, puis muscles laissés de côté.
struct StrengthWeek: View {
    @Environment(PhoneAppModel.self) private var model
    let interval: DateInterval
    let now: Date

    var body: some View {
        let history = model.strength.history, sets = history.sets(in: interval), most = max(1, sets.values.max() ?? 1)
        let late = Muscle.allCases.compactMap { muscle in history.days_since(muscle, now: now).flatMap { $0 >= 7 ? (muscle, $0) : nil } }.sorted { $0.1 > $1.1 }
        VStack(alignment: .leading, spacing: 10) {
            Text(tr(grouped: "Semaine du \(interval.start.formatted(.dateTime.locale(.app).day().month(.wide))) · \(StrengthText.sets(sets.values.reduce(0, +)))"))
                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            ForEach(Muscle.allCases.filter { sets[$0] != nil }.sorted { sets[$0]! > sets[$1]! }) { muscle in
                HStack(spacing: 8) {
                    Text(muscle.title).foregroundStyle(IWTheme.textPrimary).frame(width: 96, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                    GeometryReader { proxy in Capsule().fill(muscle.color).frame(width: max(8, proxy.size.width * Double(sets[muscle]!) / Double(most))) }.frame(height: 10)
                    Text("\(sets[muscle]!)").fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary).frame(minWidth: 24, alignment: .trailing)
                }
                .font(.subheadline)
                .accessibilityElement(children: .ignore).accessibilityLabel("\(muscle.title), \(StrengthText.sets(sets[muscle]!))")
            }
            if sets.isEmpty { PlainHint(tr("Aucune série notée cette semaine.")) }
            if !late.isEmpty {
                Divider()
                Text(tr("À ne pas oublier")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                ForEach(late, id: \.0) { muscle, days in
                    HStack(spacing: 8) {
                        Circle().fill(muscle.color).frame(width: 10, height: 10)
                        Text(muscle.title).foregroundStyle(IWTheme.textPrimary)
                        Spacer()
                        Text(tr(grouped: "rien depuis \(days) jours")).foregroundStyle(IWTheme.textSecondary).monospacedDigit()
                    }
                    .font(.subheadline).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Séries posées sur la fréquence cardiaque. Un toucher donne le détail de la série la plus proche.
private struct StrengthFlow: View {
    private struct Beat: Identifiable { let id: Int, minute: Double, bpm: Double }
    let session: RunningSession
    let report: StrengthReport
    @State private var picked: StrengthReport.Line?

    private func minute(_ date: Date) -> Double { date.timeIntervalSince(session.startDate) / 60 }

    private var beats: [Beat] {
        let samples = session.heartRateSamples, step = max(1, samples.count / 300)
        return stride(from: 0, to: samples.count, by: step).map { Beat(id: $0, minute: minute(samples[$0].timestamp), bpm: samples[$0].value) }
    }

    var body: some View {
        let beats = self.beats, values = beats.map(\.bpm)
        let low = ((values.min() ?? 60) / 10).rounded(.down) * 10 - 10, high = ((values.max() ?? 160) / 10).rounded(.up) * 10
        VStack(alignment: .leading, spacing: 8) {
            Text(picked.map(text) ?? tr("Touche une série pour la détailler.")).font(.footnote).monospacedDigit()
                .foregroundStyle(picked == nil ? IWTheme.textSecondary : IWTheme.textPrimary).frame(minHeight: 18)
            Chart {
                ForEach(report.lines.filter { $0.entry.start != nil && $0.entry.end != nil }) { line in
                    RectangleMark(xStart: .value(tr("Début"), minute(line.entry.start!)), xEnd: .value(tr("Fin"), minute(line.entry.end!)),
                                  yStart: .value(tr("Bas"), low), yEnd: .value(tr("Haut"), high))
                        .foregroundStyle(line.entry.muscle.color.opacity(picked == nil || picked?.id == line.id ? 0.55 : 0.2))
                        .cornerRadius(3)
                }
                ForEach(beats) { beat in
                    LineMark(x: .value(tr("Minute"), beat.minute), y: .value("bpm", beat.bpm)).foregroundStyle(IWTheme.metricHeartRate)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            .chartXScale(domain: 0...max(1, minute(session.endDate))).chartYScale(domain: low...high)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel { if let minutes = value.as(Double.self) { Text("\(Int(minutes)) min").font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
            } }
            .chartYAxis(beats.isEmpty ? .hidden : .automatic)
            .chartOverlay { proxy in
                GeometryReader { area in
                    if let frame = proxy.plotFrame.map({ area[$0] }) {
                        ChartTouchSurface(release: { picked = nil }) { x in
                            guard let minutes: Double = proxy.value(atX: x - frame.minX) else { return }
                            picked = report.lines.filter { $0.entry.start != nil }.min { distance($0, minutes) < distance($1, minutes) }
                        }
                    }
                }
            }
            .frame(height: beats.isEmpty ? 60 : 180)
            .accessibilityElement(children: .ignore).accessibilityLabel(tr("Séries et fréquence cardiaque"))
            .accessibilityValue(report.lines.map(text).joined(separator: ". "))
            FlowLayout(spacing: 12) {
                ForEach(report.parts.filter { $0.sets > 0 }) { part in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(part.muscle.color.opacity(0.7)).frame(width: 12, height: 10)
                        Text(part.muscle.title).foregroundStyle(IWTheme.textSecondary)
                    }
                }
                if !beats.isEmpty {
                    HStack(spacing: 5) {
                        Capsule().fill(IWTheme.metricHeartRate).frame(width: 14, height: 2)
                        Text(tr("Cœur")).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            .font(.caption)
        }
    }

    private func distance(_ line: StrengthReport.Line, _ minutes: Double) -> Double {
        guard let start = line.entry.start, let end = line.entry.end else { return .infinity }
        return abs((minute(start) + minute(end)) / 2 - minutes)
    }

    private func text(_ line: StrengthReport.Line) -> String {
        [tr("\(line.entry.muscle.title), série \(line.rank)"), line.work.map { Formatters.duration_string(seconds: $0) }, StrengthSetList.load(line.entry),
         line.peak.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct StrengthSetList: View {
    let report: StrengthReport
    @State private var showsAll = false

    static func load(_ entry: StrengthSet) -> String? {
        let parts = [entry.reps.map { tr("\($0) rép.") }, entry.kilos.map(StrengthText.kilos)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " × ")
    }

    var body: some View {
        if report.lines.isEmpty {
            PlainHint(tr("Aucune série notée. Touche « Modifier » pour en ajouter."))
        }
        let lines = showsAll || report.lines.count <= 8 ? report.lines : Array(report.lines.prefix(6))
        ForEach(lines) { line in
            HStack(alignment: .center, spacing: 10) {
                Text("\(line.rank)").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(line.entry.muscle.color)
                    .frame(width: 26, height: 26).background(line.entry.muscle.color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.entry.muscle.title).foregroundStyle(IWTheme.textPrimary)
                    let times = [line.work.map(StrengthText.clock), line.rest.map { tr("repos ") + StrengthText.clock($0) },
                                 line.peak.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }
                    if !times.isEmpty { Text(times.joined(separator: " · ")).font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary).lineLimit(1).minimumScaleFactor(0.8) }
                }
                Spacer(minLength: 4)
                Text(Self.load(line.entry) ?? "—").fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .font(.subheadline).accessibilityElement(children: .combine)
        }
        if report.lines.count > 8 {
            Button(showsAll ? tr("Réduire") : tr("Voir les \(report.lines.count) séries")) { showsAll.toggle() }.font(.subheadline.weight(.semibold)).frame(minHeight: 36)
        }
    }
}

// MARK: - Modifier

/// Muscles, répétitions et poids d'une séance, corrigés ou saisis après coup.
struct StrengthEditor: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let session: RunningSession
    @State private var log = StrengthLog()
    @State private var original = StrengthLog()
    @State private var failure: String?
    @State private var dropped: Muscle?
    @State private var confirmsCancel = false

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    MuscleFigure(sets: [:], muscles: log.muscles, height: 300, select: toggle)
                    FlowLayout(spacing: 8) { ForEach(Muscle.allCases) { chip($0) } }.padding(.vertical, 4)
                } header: { Text(tr("Muscles travaillés")) } footer: { Text(tr("Touche un muscle sur le mannequin, ou son nom.")) }
                ForEach(log.muscles) { muscle in
                    Section {
                        ForEach(Array(log.sets.filter { $0.muscle == muscle }.enumerated()), id: \.element.id) { index, entry in
                            SetFields(rank: index + 1, entry: entry) { log.note(entry.id, reps: $0, kilos: $1) }
                        }
                        .onDelete { offsets in
                            let own = log.sets.filter { $0.muscle == muscle }
                            for index in offsets { log.remove(own[index].id) }
                        }
                        Button { add(muscle) } label: { Label(tr("Ajouter une série"), systemImage: "plus") }.accessibilityIdentifier("add-set-" + muscle.rawValue)
                    } header: { Text(muscle.title) }
                }
                if model.strength.is_corrected(session) {
                    Section {
                        Button(session.strength == nil ? tr("Effacer ma saisie") : tr("Revenir aux séries de la montre"), role: .destructive) { save(nil) }
                    }
                }
                if let failure { Section { Text(failure).foregroundStyle(IWTheme.metricHeartRate) } }
            }
            .selects_numbers_on_focus()
            .navigationTitle(tr("Musculation")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { if log == original { dismiss() } else { confirmsCancel = true } } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Enregistrer")) { save(log) }.disabled(log == original).accessibilityIdentifier("strength-save") }
            }
            .interactiveDismissDisabled(log != original)
            .confirmationDialog(tr("Abandonner tes changements ?"), isPresented: $confirmsCancel, titleVisibility: .visible) {
                Button(tr("Abandonner"), role: .destructive) { dismiss() }
                Button(tr("Continuer"), role: .cancel) {}
            }
            .confirmationDialog(tr("Retirer ce muscle et ses séries ?"), isPresented: Binding(get: { dropped != nil }, set: { if !$0 { dropped = nil } }), titleVisibility: .visible, presenting: dropped) { muscle in
                Button(tr(grouped: "Retirer « \(muscle.title) »"), role: .destructive) { log.drop(muscle) }
                Button(tr("Annuler"), role: .cancel) {}
            }
        }
        .onAppear {
            guard original.isEmpty, log.isEmpty else { return }
            original = model.strength.log(session) ?? StrengthLog()
            log = original
        }
    }

    private func chip(_ muscle: Muscle) -> some View {
        let isOn = log.muscles.contains(muscle)
        return Button {
            toggle(muscle)
        } label: {
            HStack(spacing: 6) {
                Circle().fill(muscle.color).frame(width: 9, height: 9)
                Text(muscle.title).font(.subheadline.weight(isOn ? .semibold : .regular)).foregroundStyle(IWTheme.textPrimary)
            }
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(muscle.color.opacity(isOn ? 0.24 : 0.05), in: Capsule())
            .overlay { Capsule().strokeBorder(isOn ? muscle.color : IWTheme.separator, lineWidth: isOn ? 1.5 : 1) }
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("chip-" + muscle.rawValue)
    }

    private func toggle(_ muscle: Muscle) {
        if !log.muscles.contains(muscle) { log.choose(muscle) } else if log.count(muscle) > 0 { dropped = muscle } else { log.drop(muscle) }
    }

    /// Une série ajoutée reprend les valeurs de la précédente.
    private func add(_ muscle: Muscle) {
        let last = log.last(muscle)
        log.add(StrengthSet(muscle: muscle, reps: last?.reps, kilos: last?.kilos))
    }

    private func save(_ value: StrengthLog?) {
        Task {
            do { try await model.strength.save(value, for: session); dismiss() } catch { failure = tr("L’enregistrement a échoué. Déverrouille l’iPhone puis réessaie.") }
        }
    }
}

struct SetFields: View {
    let rank: Int
    let entry: StrengthSet
    var title: String? = nil
    let change: (Int?, Double?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title ?? tr("Série \(rank)")).foregroundStyle(IWTheme.textPrimary)
            Spacer(minLength: 0)
            field(tr("rép."), value: Binding(get: { entry.reps }, set: { change($0.map { min(999, $0) }, entry.kilos) }), format: .number, keyboard: .numberPad, name: tr("Répétitions"))
                .accessibilityIdentifier("reps-\(entry.muscle.rawValue)-\(rank)")
            field("kg", value: Binding(get: { entry.kilos }, set: { change(entry.reps, $0.map { min(999, $0) }) }), format: .number.locale(.app).precision(.fractionLength(0...2)), keyboard: .decimalPad, name: tr("Poids en kilos"))
                .accessibilityIdentifier("kilos-\(entry.muscle.rawValue)-\(rank)")
        }
    }

    private func field<Format: ParseableFormatStyle>(_ unit: String, value: Binding<Format.FormatInput?>, format: Format, keyboard: UIKeyboardType, name: String) -> some View where Format.FormatOutput == String {
        HStack(spacing: 4) {
            TextField("–", value: value, format: format).keyboardType(keyboard).multilineTextAlignment(.trailing).monospacedDigit()
                .frame(width: 52, height: 36).padding(.horizontal, 6)
                .background(IWTheme.textSecondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(name + tr(", série \(rank)"))
            Text(unit).font(.footnote).foregroundStyle(IWTheme.textSecondary)
        }
    }
}

extension View {
    /// Toucher une case de chiffres sélectionne sa valeur : le nombre tapé la remplace au lieu de s'y ajouter.
    func selects_numbers_on_focus() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, [.numberPad, .decimalPad].contains(field.keyboardType) else { return }
            Task { @MainActor in field.selectAll(nil) }
        }
    }
}

// MARK: - Progression

/// Musculation dans le temps : semaine choisie, courbe d'un muscle et dernières séances.
struct StrengthPage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var muscle: Muscle?
    @State private var weeksAgo = 0
    @State private var measure = Measure.heaviest

    private enum Measure: String, CaseIterable { case heaviest = "Poids max", volume = "Kilos", sets = "Séries" }

    init(muscle: Muscle? = nil) { _muscle = State(initialValue: muscle) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                if model.strength.history.isEmpty {
                    UnavailableNote(message: tr("Aucun muscle noté pour l’instant."), systemImage: "dumbbell",
                                    unlock: tr("lancer une séance « Musculation » sur la montre, ou ouvrir une ancienne séance et choisir ses muscles."))
                } else {
                    week_card
                    muscle_card
                }
                if let issue = model.strength.issue { UnavailableNote(message: issue, systemImage: "exclamationmark.triangle") }
                recent_card
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background().navigationTitle(tr("Musculation"))
    }

    @ViewBuilder private var week_card: some View {
        let calendar = Calendar.current, day = calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: Date()) ?? Date()
        if let interval = calendar.dateInterval(of: .weekOfYear, for: day) {
            SectionCard(title: weeksAgo == 0 ? tr("Cette semaine") : tr("Semaine passée"), systemImage: "calendar") {
                HStack {
                    Button { weeksAgo += 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel(tr("Semaine précédente"))
                        .disabled((model.strength.history.items.first?.date ?? Date()) >= interval.start)
                    Spacer()
                    MuscleFigure(sets: model.strength.history.sets(in: interval), height: 170)
                    Spacer()
                    Button { weeksAgo -= 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel(tr("Semaine suivante")).disabled(weeksAgo == 0)
                }
                StrengthWeek(interval: interval, now: min(Date(), interval.end.addingTimeInterval(-1)))
            }
        }
    }

    private var known: [Muscle] { Muscle.allCases.filter { muscle in model.strength.history.items.contains { $0.log.muscles.contains(muscle) } } }

    @ViewBuilder private var muscle_card: some View {
        if let chosen = muscle.flatMap({ known.contains($0) ? $0 : nil }) ?? known.first {
            let steps = model.strength.history.steps(chosen).filter { $0.part.sets > 0 }
            let values = steps.compactMap { step in value(step.part).map { DatedValue(id: step.id, date: step.date, value: $0) } }
            SectionCard(title: tr("Progression"), systemImage: "chart.line.uptrend.xyaxis") {
                Picker(tr("Muscle"), selection: Binding(get: { chosen }, set: { muscle = $0 })) { ForEach(known) { Text($0.title).tag($0) } }
                    .pickerStyle(.menu).labelsHidden().accessibilityIdentifier("strength-muscle")
                Picker(tr("Mesure"), selection: $measure) { ForEach(Measure.allCases, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) } }.pickerStyle(.segmented)
                if values.count >= 2 {
                    Chart(values, id: \.id) { item in
                        LineMark(x: .value(tr("Date"), item.date), y: .value(measure.rawValue, item.value)).foregroundStyle(chosen.color)
                        PointMark(x: .value(tr("Date"), item.date), y: .value(measure.rawValue, item.value)).foregroundStyle(chosen.color)
                    }
                    .chartYScale(domain: .automatic(includesZero: measure != .heaviest))
                    .frame(height: 170)
                    .accessibilityLabel(tr(grouped: "Progression, \(chosen.title)"))
                } else {
                    PlainHint(measure == .sets || !steps.isEmpty && values.count == 1 ? tr("La courbe apparaîtra à la deuxième séance de ce muscle.")
                              : tr("Note le poids et les répétitions de tes séries pour voir cette courbe."))
                }
                if let last = steps.last {
                    OverviewRow(title: tr("Dernière fois"), value: last.date.formatted(.dateTime.locale(.app).day().month(.wide)))
                    OverviewRow(title: tr("Séries"), value: "\(last.part.sets)")
                    if let best = steps.compactMap(\.part.heaviest).max() { OverviewRow(title: tr("Poids le plus lourd"), value: StrengthText.kilos(best)) }
                }
                PlainHint(tr("Tous les exercices d’un même muscle sont comparés ensemble."))
            }
        }
    }

    private func value(_ part: StrengthReport.Part) -> Double? {
        switch measure {
        case .heaviest: part.heaviest
        case .volume: part.volume
        case .sets: Double(part.sets)
        }
    }

    @ViewBuilder private var recent_card: some View {
        if !model.strength.sessions.isEmpty {
            SectionCard(title: tr("Dernières séances"), systemImage: "clock.arrow.circlepath") {
                ForEach(model.strength.sessions.prefix(12)) { session in
                    NavigationLink { SessionDetailIOSView(session: session) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.startDate.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide))).foregroundStyle(IWTheme.textPrimary)
                                Text(model.strength.log(session).map { $0.muscles.map(\.title).joined(separator: ", ") } ?? tr("Muscles à préciser"))
                                    .font(.caption).foregroundStyle(IWTheme.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Text(Formatters.duration_string(seconds: session.activeDuration)).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                            DisclosureChevron()
                        }
                        .font(.subheadline).frame(minHeight: IWTheme.touchTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Muscle et série en cours pendant le suivi en direct.
struct StrengthLiveCard: View {
    let live: StrengthLive
    let isPaused: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(live.muscle?.title ?? tr("Muscle à choisir")).font(.title3.weight(.semibold)).foregroundStyle(live.muscle?.color ?? IWTheme.textPrimary)
                Text(live.isWorking ? tr("Série en cours") : live.since == nil ? tr("Prêt") : tr("Repos")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let since = live.since, !isPaused {
                    Text(timerInterval: since...since.addingTimeInterval(86_400), countsDown: false).font(.title2.weight(.semibold)).monospacedDigit()
                        .multilineTextAlignment(.trailing).foregroundStyle(IWTheme.textPrimary)
                }
                Text(tr(grouped: "\(StrengthText.sets(live.sets)) terminée\(live.sets > 1 ? "s" : "")")).font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(IWTheme.cardPadding).iw_card().accessibilityElement(children: .combine).accessibilityIdentifier("live-strength")
    }
}
