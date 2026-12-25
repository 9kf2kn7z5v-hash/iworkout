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
    @State private var gear: SessionJournal.Equipment?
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
                ContentUnavailableView("Journal indisponible", systemImage: "book.closed")
            } else { ProgressView("Ouverture du journal…") }
        }
        .navigationTitle(session == nil ? "Journal de course" : "Mes notes")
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
        .sheet(item: $gear) { current in
            EquipmentForm(initial: current, factor: factor, unit: unit) { updated in
                self.journal = updated
                if self.session != nil { self.entry?.equipment = current.id }
            }
        }
        .alert("Journal", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("Fermer", role: .cancel) { if journal == nil { dismiss() } }
        } message: { Text(errorText ?? "") }
        .confirmationDialog("Retirer les notes et les associations locales de cette activité ?",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Retirer mes annotations", role: .destructive) {
                guard let session else { return }
                let key = SessionJournal.key(session)
                update(close: true) { $0.entries.removeValue(forKey: key) }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func entryForm(_ session: RunningSession, _ fields: Binding<SessionJournal.Entry>, _ journal: SessionJournal) -> some View {
        ThemedForm {
            Section {
                EditionStats(session: session)
                TextField("Nom de la séance", text: fields.title)
                TextField("Notes", text: fields.notes, axis: .vertical).lineLimit(3...10)
            } footer: {
                Text("Tes notes restent sur cet appareil. La séance d’origine est inchangée.")
            }
            Section("Entraînement") {
                Picker("Objectif", selection: fields.intent) {
                    Text("Non indiqué").tag(SessionIntent?.none)
                    ForEach(SessionIntent.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                TextField("Mots-clés, séparés par des virgules", text: fields.tags).accessibilityIdentifier("journal-tags")
                TextField("Ressenti", text: fields.feeling, axis: .vertical).lineLimit(1...4)
                Picker("Effort perçu", selection: fields.effort) {
                    Text("Non indiqué").tag(Int?.none)
                    ForEach(1...10, id: \.self) { Text("\($0)/10").tag(Optional($0)) }
                }
                if let effort = fields.wrappedValue.effort {
                    let load = Double(effort) * session.activeDuration / 60
                    LabeledContent("Effort × minutes actives", value: Formatters.number_string(load, decimals: 0) + " u.a.")
                }
            }
            Section("Équipement") {
                Picker("Chaussures", selection: fields.equipment) {
                    Text("Aucune").tag(UUID?.none)
                    ForEach(journal.equipment.filter { !$0.retired || $0.id == fields.wrappedValue.equipment }) {
                        Text($0.name).tag(Optional($0.id))
                    }
                }
                Button("Ajouter une paire") { gear = .init(name: "") }
            }
            Section {
                Button("Enregistrer mes notes") {
                    let key = SessionJournal.key(session), value = fields.wrappedValue
                    update(close: true) { $0.entries[key] = value }
                }.accessibilityIdentifier("journal-save")
                if journal.entries[SessionJournal.key(session)] != nil {
                    Button("Retirer mes annotations", role: .destructive) { confirmReset = true }
                }
            }
        }
    }

    private func dashboard(_ journal: SessionJournal) -> some View {
        let sessions = model.statistics_sessions
        let mileage = journal.mileage(sessions)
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
                Picker("Période", selection: $period) {
                    ForEach(SessionJournal.Period.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Button { page(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Période précédente")
                    Spacer()
                    if let range {
                        Text(range.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                             range.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline.bold()).multilineTextAlignment(.center)
                    }
                    Spacer()
                    Button { page(1) } label: { Image(systemName: "chevron.right") }
                        .disabled((range?.end ?? Date()) > Date())
                        .accessibilityLabel("Période suivante")
                }.buttonStyle(.borderless)
                DatePicker("Date du bilan", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            summary(current, previous: previous)
            goals(current, journal: journal)
            Section {
                ForEach(journal.equipment) { item in
                    Button { gear = item } label: {
                        EquipmentRow(item: item, meters: mileage[item.id] ?? item.initialMeters, unit: unit, factor: factor)
                    }
                }
                Button { gear = .init(name: "") } label: { Label("Ajouter une paire", systemImage: "plus.circle") }
            } header: {
                Text("Chaussures")
            } footer: {
                Text("Kilométrage initial et courses associées sur tout l’historique disponible. Le seuil de rappel est personnel.")
            }
            Section("Courses de la période") {
                if runs.isEmpty { Text("Aucune course correspondante.").foregroundStyle(.secondary) }
                ForEach(runs) { run in
                    NavigationLink { JournalView(session: run) } label: {
                        JournalRow(session: run, entry: journal.entries[SessionJournal.key(run)], distance: distance(run.distanceMeters))
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Course, notes, mots-clés ou ressenti")
        .onChange(of: period) { loadGoal() }
    }

    private func summary(_ current: SessionJournal.Totals, previous: SessionJournal.Totals) -> some View {
        Section {
            Text(distance(current.meters)).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(.tint)
            LabeledContent("Temps actif", value: Formatters.duration_string(seconds: current.duration))
            LabeledContent("Courses", value: "\(current.count) dont \(current.races) en compétition")
            LabeledContent("Jours de course", value: "\(current.days.count)")
            if current.count > 0 {
                LabeledContent("Sortie la plus longue", value: distance(current.longest))
                LabeledContent("Allure moyenne", value: Formatters.pace_string(sec_per_km: current.avgPace, unitSystem: model.settings.unitSystem))
            }
            if previous.count > 0 {
                let change = current.meters - previous.meters
                LabeledContent("Période précédente complète", value: distance(previous.meters))
                LabeledContent("Écart", value: (change > 0 ? "+" : "") + distance(change))
            }
            if current.effortCount > 0 {
                LabeledContent("Charge perçue · \(current.effortCount) courses", value: Formatters.number_string(current.effortLoad, decimals: 0) + " u.a.")
            }
        } header: { Text("Bilan") }
          footer: { Text("Bilan de toutes les courses disponibles pour la période. Charge perçue calculée sur les séances renseignées uniquement, en multipliant l’effort par les minutes actives.") }
    }

    private func goals(_ current: SessionJournal.Totals, journal: SessionJournal) -> some View {
        let key = period.rawValue
        return Section("Objectif de volume · " + period.label.lowercased()) {
            if let target = journal.distanceGoals[key], target > 0 {
                ProgressView(value: min(current.meters, target), total: target)
                if current.meters >= target {
                    Label("Objectif atteint · " + distance(target), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else { LabeledContent("Distance restante", value: distance(target - current.meters)) }
            }
            TextField("Objectif en " + unit, text: $goalText).keyboardType(.decimalPad)
            Button("Enregistrer l’objectif") {
                guard let value = Double(goalText.replacingOccurrences(of: ",", with: ".")), value.isFinite,
                      value > 0, value * factor < 100_000_000 else { errorText = "Saisis une distance positive en " + unit + "."; return }
                let meters = value * factor
                update { $0.distanceGoals[key] = meters }
            }
            if journal.distanceGoals[key] != nil {
                Button("Désactiver l’objectif") { update { $0.distanceGoals[key] = nil } }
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
            Text(entry?.title.isEmpty == false ? entry?.title ?? "" : session.name ?? session.activityTypeName).font(.headline)
            Text(session.startDate.formatted(date: .abbreviated, time: .shortened) + " · " + distance).font(.subheadline)
            if let entry {
                let parts = [entry.intent?.label, entry.feeling, entry.effort.map { "Effort \($0)/10" }, entry.tags].compactMap { $0 }.filter { !$0.isEmpty }
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

private struct EquipmentRow: View {
    let item: SessionJournal.Equipment
    let meters: Double
    let unit: String
    let factor: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            LabeledContent(item.name, value: Formatters.number_string(meters / factor) + " " + unit)
            if item.retired { Text("Paire retirée").font(.caption).foregroundStyle(.secondary) }
            else if let reminder = item.reminderMeters, reminder > 0 {
                ProgressView(value: min(meters, reminder), total: reminder)
                if meters >= reminder { Label("Seuil de suivi atteint", systemImage: "bell.fill").font(.footnote).foregroundStyle(.orange) }
            }
        }
    }
}

private struct EquipmentForm: View {
    @Environment(\.dismiss) private var dismiss
    let initial: SessionJournal.Equipment
    let factor: Double
    let unit: String
    let onSave: (SessionJournal) -> Void
    @State private var name = ""
    @State private var base = ""
    @State private var reminder = ""
    @State private var retired = false
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ThemedForm {
                TextField("Marque et modèle", text: $name)
                Section("Distance déjà parcourue hors journal (\(unit))") {
                    TextField("Distance", text: $base).keyboardType(.decimalPad)
                }
                Section("Seuil de suivi facultatif (\(unit))") {
                    TextField("Distance de rappel dans le journal", text: $reminder).keyboardType(.decimalPad)
                }
                if !initial.name.isEmpty { Toggle("Paire retirée", isOn: $retired) }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("Chaussures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }.disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                name = initial.name
                base = Formatters.number_string(initial.initialMeters / factor, decimals: 2)
                reminder = initial.reminderMeters.map { Formatters.number_string($0 / factor, decimals: 2) } ?? ""
                retired = initial.retired
            }
        }
    }

    private func save() {
        func meters(_ text: String) -> Double? {
            guard let d = Double(text.replacingOccurrences(of: ",", with: ".")), d.isFinite, d >= 0, d * factor < 100_000_000 else { return nil }
            return d * factor
        }
        guard let start = meters(base.isEmpty ? "0" : base), reminder.isEmpty || (meters(reminder) ?? 0) > 0 else {
            problem = "Vérifie les distances en " + unit + "."
            return
        }
        var copy = initial
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.initialMeters = start
        copy.reminderMeters = meters(reminder)
        copy.retired = retired
        let equipment = copy
        saving = true
        Task {
            defer { saving = false }
            do {
                let saved = try await SessionJournalStore.shared.update {
                    $0.equipment.removeAll { $0.id == equipment.id }
                    $0.equipment.append(equipment)
                }
                onSave(saved)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}
