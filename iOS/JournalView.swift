import SwiftUI
import iWorkoutShared

/// The annotations live beside the workouts and never change their identifiers.
struct JournalView: View {
    private let session: RunningSession?
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var journal: SessionJournal?
    @State private var entry: SessionJournal.Entry?
    @State private var period: SessionJournal.Period = .week
    @State private var date = Date()
    @State private var goalText = ""
    @State private var query = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var confirmReset = false

    init(session: RunningSession? = nil) { self.session = session }

    private var imperial: Bool { model.settings.unitSystem == .imperial }
    private var unit: String { imperial ? "mi" : "km" }
    private var factor: Double { imperial ? 1_609.344 : 1_000 }
    private func distance(_ meters: Double) -> String {
        Formatters.number_string(meters / factor, decimals: 2) + " " + unit
    }

    var body: some View {
        Group {
            if let journal {
                if let session, let fields = Binding($entry) {
                    entryForm(session, fields, journal)
                } else {
                    dashboard(journal)
                }
            } else if errorText != nil {
                ContentUnavailableView(tr("Journal indisponible"), systemImage: "book.closed")
            } else { ProgressView(tr("Ouverture du journal…")) }
        }
        .navigationTitle(session == nil ? tr("Journal de course") : tr("Mes notes"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .disabled(busy)
        .task {
            do {
                let current = try await SessionJournalStore.shared.load()
                guard !Task.isCancelled else { return }
                if let session, entry == nil {
                    entry = current.entries[SessionJournal.key(session)] ?? SessionJournal.Entry(session: session)
                }
                journal = current
                loadGoal()
            } catch { errorText = error.localizedDescription }
            if session == nil { await model.refresh_statistics_catalog() }
        }
        .alert(tr("Journal"), isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button(tr("Fermer"), role: .cancel) { if journal == nil { dismiss() } }
        } message: { Text(errorText ?? "") }
        .confirmationDialog(tr("Retirer les notes et les associations locales de cette activité ?"),
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button(tr("Retirer mes annotations"), role: .destructive) {
                guard let session else { return }
                let key = SessionJournal.key(session)
                update(close: true) { $0.entries.removeValue(forKey: key) }
            }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }

    private func entryForm(_ session: RunningSession, _ fields: Binding<SessionJournal.Entry>, _ journal: SessionJournal) -> some View {
        ThemedForm {
            Section {
                EditionStats(session: session)
                TextField(tr("Nom de la séance"), text: fields.title)
                TextField(tr("Notes"), text: fields.notes, axis: .vertical).lineLimit(3...10)
            } footer: {
                Text(tr("Tes notes restent sur cet appareil. La séance d’origine est inchangée."))
            }
            Section(tr("Entraînement")) {
                Picker(tr("Objectif"), selection: fields.intent) {
                    Text(tr("Non indiqué")).tag(SessionIntent?.none)
                    ForEach(SessionIntent.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                TextField(tr("Mots-clés, séparés par des virgules"), text: fields.tags).accessibilityIdentifier("journal-tags")
                TextField(tr("Ressenti"), text: fields.feeling, axis: .vertical).lineLimit(1...4)
                Picker(tr("Effort perçu"), selection: fields.effort) {
                    Text(tr("Non indiqué")).tag(Int?.none)
                    ForEach(1...10, id: \.self) { Text("\($0)/10").tag(Optional($0)) }
                }
                if let effort = fields.wrappedValue.effort {
                    let load = Double(effort) * session.activeDuration / 60
                    MetricRow(tr("Effort × minutes actives"), value: Formatters.number_string(load, decimals: 0) + tr(" u.a."))
                }
            }
            if SessionGearRows.isUseful(session, model.gear.locker) {
                Section(tr("Équipement")) { SessionGearRows(session: session) }
            }
            Section {
                Button(tr("Enregistrer mes notes")) {
                    let key = SessionJournal.key(session), value = fields.wrappedValue
                    update(close: true) { $0.entries[key] = value }
                }.accessibilityIdentifier("journal-save")
                if journal.entries[SessionJournal.key(session)] != nil {
                    Button(tr("Retirer mes annotations"), role: .destructive) { confirmReset = true }
                }
            }
        }
    }

    private func dashboard(_ journal: SessionJournal) -> some View {
        let sessions = model.statistics_sessions
        let calendar = Calendar.current
        let range = calendar.dateInterval(of: period.component, for: date)
        let current = journal.totals(sessions, period: period, on: date)
        let previous = journal.totals(sessions, period: period, on: range?.start.addingTimeInterval(-1) ?? date)
        let runs = sessions.filter { run in
            guard let range, run.startDate >= range.start && run.startDate < range.end else { return false }
            guard !query.isEmpty else { return true }
            let annotation = journal.entries[SessionJournal.key(run)]
            return [annotation?.title ?? run.name, annotation?.notes ?? run.comment, annotation?.feeling, annotation?.tags,
                    annotation?.intent?.label ?? run.intent?.label].compactMap { $0 }.joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
        return ThemedList {
            Section {
                Picker(tr("Période"), selection: $period) {
                    ForEach(SessionJournal.Period.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Button { page(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(tr("Période précédente"))
                    Spacer()
                    if let range {
                        Text(range.start.text(date: .abbreviated, time: .omitted) + " – " +
                             range.end.addingTimeInterval(-1).text(date: .abbreviated, time: .omitted))
                            .font(.subheadline.bold()).multilineTextAlignment(.center)
                    }
                    Spacer()
                    Button { page(1) } label: { Image(systemName: "chevron.right") }
                        .disabled((range?.end ?? Date()) > Date())
                        .accessibilityLabel(tr("Période suivante"))
                }.buttonStyle(.borderless)
                DatePicker(tr("Date du bilan"), selection: $date, in: ...Date(), displayedComponents: .date)
            }
            summary(current, previous: previous)
            goals(current, journal: journal)
            Section(tr("Courses de la période")) {
                if runs.isEmpty { Text(tr("Aucune course correspondante.")).foregroundStyle(IWTheme.textSecondary) }
                ForEach(runs) { run in
                    NavigationLink { JournalView(session: run) } label: {
                        JournalRow(session: run, entry: journal.entries[SessionJournal.key(run)], distance: distance(run.distanceMeters))
                    }
                }
            }
        }
        .searchable(text: $query, prompt: tr("Course, notes, mots-clés ou ressenti"))
        .onChange(of: period) { loadGoal() }
    }

    private func summary(_ current: SessionJournal.Totals, previous: SessionJournal.Totals) -> some View {
        Section {
            Text(distance(current.meters)).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(.tint)
            MetricRow(tr("Temps actif"), value: Formatters.duration_string(seconds: current.duration))
            MetricRow(tr("Courses"), value: current.races > 0 ? tr("\(current.count) dont \(current.races) en compétition") : "\(current.count)")
            MetricRow(tr("Jours de course"), value: "\(current.days.count)")
            if current.count > 0 {
                MetricRow(tr("Sortie la plus longue"), value: distance(current.longest))
                MetricRow(tr("Allure moyenne"), value: Formatters.pace_string(sec_per_km: current.avgPace, unitSystem: model.settings.unitSystem))
            }
            if previous.count > 0 {
                let change = current.meters - previous.meters
                MetricRow(tr("Période précédente complète"), value: distance(previous.meters))
                MetricRow(tr("Écart"), value: (change > 0 ? "+" : "") + distance(change))
            }
            if current.effortCount > 0 {
                MetricRow(tr("Charge perçue · \(current.effortCount) courses"), value: Formatters.number_string(current.effortLoad, decimals: 0) + tr(" u.a."), guide: .effortLoad)
            }
        } header: { Text(tr("Bilan")) }
          footer: { Text(tr("Bilan de toutes les courses disponibles pour la période. Charge perçue calculée sur les séances renseignées uniquement, en multipliant l’effort par les minutes actives.")) }
    }

    private func goals(_ current: SessionJournal.Totals, journal: SessionJournal) -> some View {
        let key = period.rawValue
        return Section(tr("Objectif de volume · ") + period.label.lowercased()) {
            if let target = journal.distanceGoals[key], target > 0 {
                ProgressView(value: min(current.meters, target), total: target)
                if current.meters >= target {
                    Label(tr("Objectif atteint · ") + distance(target), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else { MetricRow(tr("Distance restante"), value: distance(target - current.meters)) }
            }
            TextField(tr("Objectif en ") + unit, text: $goalText).keyboardType(.decimalPad)
            Button(tr("Enregistrer l’objectif")) {
                guard let value = Double(goalText.replacingOccurrences(of: ",", with: ".")), value.isFinite,
                      value > 0, value * factor < 100_000_000 else { errorText = tr("Saisis une distance positive en ") + unit + "."; return }
                let meters = value * factor
                update { $0.distanceGoals[key] = meters }
            }
            if journal.distanceGoals[key] != nil {
                Button(tr("Désactiver l’objectif")) { update { $0.distanceGoals[key] = nil } }
            }
        }
    }

    private func page(_ delta: Int) {
        let calendar = Calendar.current
        guard let start = calendar.dateInterval(of: period.component, for: date)?.start,
              let next = calendar.date(byAdding: period.component, value: delta, to: start) else { return }
        date = min(Date(), next)
    }

    private func loadGoal() {
        goalText = (journal?.distanceGoals[period.rawValue]).map { Formatters.number_string($0 / factor, decimals: 2) } ?? ""
    }

    private func update(close: Bool = false, change: @escaping @Sendable (inout SessionJournal) -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                journal = try await SessionJournalStore.shared.update(change)
                loadGoal()
                NotificationCenter.default.post(name: Notification.Name("iWorkoutJournalUpdated"), object: nil)
                if close { dismiss() }
            } catch { errorText = error.localizedDescription }
        }
    }
}

private struct JournalRow: View {
    let session: RunningSession
    let entry: SessionJournal.Entry?
    let distance: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(entry?.title.isEmpty == false ? entry?.title ?? "" : tr(stored: session.name ?? session.activityTypeName)).font(.headline)
            Text(session.startDate.text(date: .abbreviated, time: .shortened) + " · " + distance).font(.subheadline)
            if let entry {
                let parts = [entry.intent?.label, entry.feeling, entry.effort.map { tr("Effort \($0)/10") }, entry.tags].compactMap { $0 }.filter { !$0.isEmpty }
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(IWTheme.textSecondary) }
            }
        }
    }
}
