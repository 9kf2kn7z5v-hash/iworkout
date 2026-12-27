import SwiftUI
import WorkoutKit
import iWorkoutShared

@MainActor @Observable
final class TrainingLibrary {
    static let shared = TrainingLibrary()
    struct Archive: Codable {
        var goals: [TrainingRaceGoal]?
        var programs: [TrainingProgram] = []
        var events: [TrainingEvent] = []
    }
    private(set) var archive = Archive()
    var programs: [TrainingProgram] { archive.programs }
    var events: [TrainingEvent] { archive.events }
    private let location = StorageLocation.support.appendingPathComponent("training-programs-v1.json")
    private(set) var unreadable = false
    private(set) var syncing = false
    var error: String?
    @ObservationIgnored var on_change: (() -> Void)?

    private init() {
        if FileManager.default.fileExists(atPath: location.path) {
            do {
                archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: location))
            } catch {
                unreadable = true
                self.error = "Lecture de la bibliothèque impossible. Le fichier est conservé sans modification."
            }
        }
    }

    @discardableResult
    func update(_ change: (inout Archive) -> Void) -> Bool {
        guard !unreadable else { return false }
        do {
            var next = archive
            change(&next)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: location, options: [.atomic, .completeFileProtection])
            archive = next
            on_change?()
            return true
        } catch {
            self.error = "La bibliothèque n’a pas pu être enregistrée. \(error.localizedDescription)"
            return false
        }
    }

    func save(_ program: TrainingProgram) -> Bool {
        update {
            $0.programs.removeAll { $0.id == program.id }
            $0.programs.insert(program, at: 0)
        }
    }

    func associate(_ eventID: UUID, with sessionID: UUID) {
        guard events.contains(where: { $0.id == eventID && $0.sessionID == nil }) else { return }
        update { archive in
            if let i = archive.events.firstIndex(where: { $0.id == eventID }) { archive.events[i].sessionID = sessionID }
        }
    }

    private nonisolated static func canRead() async -> Bool {
        guard WorkoutScheduler.isSupported else { return false }
        return await WorkoutScheduler.shared.authorizationState == .authorized
    }

    func refreshWatch() async {
        guard await Self.canRead() else { return }
        let current = await WorkoutScheduler.shared.scheduledWorkouts
        let changed = events.compactMap { event -> TrainingEvent? in
            guard let match = current.first(where: { $0.plan.id == event.id }),
                  !event.watchScheduled || event.watchCompleted != match.complete else { return nil }
            var value = event
            value.watchScheduled = true
            value.watchCompleted = match.complete
            return value
        }
        guard !changed.isEmpty else { return }
        update { archive in
            for event in changed {
                if let i = archive.events.firstIndex(where: { $0.id == event.id }) { archive.events[i] = event }
            }
        }
    }

    func send(_ events: [TrainingEvent]) async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        for event in events {
            do {
                try await TrainingWorkoutKit.send(event)
                guard update({ archive in
                    if let i = archive.events.firstIndex(where: { $0.id == event.id }) { archive.events[i].watchScheduled = true }
                }) else { return }
            } catch {
                self.error = "Les séances sont conservées sur l’iPhone. \(error.localizedDescription)"
                return
            }
        }
    }

    func delete(_ event: TrainingEvent) async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            if event.watchScheduled && !event.watchCompleted { try await TrainingWorkoutKit.remove(event) }
            update { $0.events.removeAll { $0.id == event.id } }
        } catch { self.error = error.localizedDescription }
    }
}

struct TrainingPlannerView: View {
    private let session: RunningSession?
    @Environment(PhoneAppModel.self) private var model
    @State private var library = TrainingLibrary.shared
    @State private var templates = TrainingProgram.templates
    @State private var editing: TrainingProgram?
    @State private var deleting: TrainingProgram?
    @State private var removing: TrainingEvent?
    @State private var reusing = false
    @State private var tab = 0
    @State private var date = Date()
    @State private var query = ""
    @State private var onlyFavorites = false

    init(session: RunningSession? = nil) { self.session = session }

    private var sorted: [TrainingProgram] {
        library.programs.filter {
            (!onlyFavorites || $0.favorite) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }.sorted { $0.favorite && !$1.favorite }
    }
    private var calendar: [TrainingEvent] {
        library.events.sorted { $0.date < $1.date }
    }

    var body: some View {
        ThemedList {
            if library.unreadable {
                Text("Bibliothèque inaccessible. Tes programmes sont préservés.").foregroundStyle(IWTheme.textSecondary)
            }
            if let session {
                Section {
                    Button {
                        reusing = true
                        Task {
                            let program = await Task.detached(priority: .userInitiated) { TrainingReview.reuse(session) }.value
                            reusing = false
                            editing = program
                        }
                    } label: {
                        if reusing { ProgressView() }
                        else { Label("Réutiliser cette sortie", systemImage: "doc.on.doc") }
                    }.disabled(reusing)
                    ForEach(calendar.filter { Calendar.current.isDate($0.date, inSameDayAs: session.startDate) }) { event in
                        NavigationLink {
                            TrainingReviewView(event: event, session: session)
                        } label: {
                            Label("Comparer · \(event.program.name)", systemImage: "checklist")
                        }
                    }
                } header: {
                    Text(session.startDate.formatted(date: .abbreviated, time: .shortened))
                } footer: {
                    Text("Reprends les allures par kilomètre (±5 s/km) ou l’objectif global si les séries manquent. Sélectionne une séance programmée pour la comparer.")
                }
            }
            if tab == 0 { programs }
            if tab == 1 { agenda }
            if tab == 2 { history }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Contenu", selection: $tab) {
                Text("Modèles").tag(0)
                Text("Agenda").tag(1)
                Text("Historique").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle("Entraînements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Créer une séance", systemImage: "plus") {
                editing = TrainingProgram(name: "Nouvelle séance", blocks: [.init(.warmup, .time, 600), .init(.free, .open)])
            }.accessibilityIdentifier("training-new")
        }
        .task { await library.refreshWatch() }
        .refreshable { await library.refreshWatch() }
        .sheet(item: $editing) { draft in
            TrainingProgramEditor(program: draft, save: library.save)
        }
        .confirmationDialog("Supprimer ce modèle ? Les séances déjà programmées seront conservées.",
                            isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { program in
            Button("Supprimer le modèle", role: .destructive) {
                library.update { $0.programs.removeAll { $0.id == program.id } }
            }
        }
        .confirmationDialog("Retirer cette occurrence du calendrier et de la montre ? L’activité enregistrée sera conservée.",
                            isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { event in
            Button("Retirer", role: .destructive) { Task { await library.delete(event) } }
        }
        .alert("Entraînements", isPresented: .init(get: { library.error != nil && editing == nil },
                                                   set: { _ in library.error = nil })) {
            Button("Fermer") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    @ViewBuilder private var programs: some View {
        NavigationLink {
            TrainingGoalsView()
        } label: {
            Label("Objectifs et préparation de course", systemImage: "flag.checkered")
        }.accessibilityIdentifier("training-goals")
        if !library.programs.isEmpty {
            Section("Ma bibliothèque") {
                TextField("Rechercher un modèle", text: $query)
                Toggle("Favoris uniquement", isOn: $onlyFavorites)
                if sorted.isEmpty { Text("Aucun modèle correspondant").foregroundStyle(IWTheme.textSecondary) }
                ForEach(sorted) { program in
                    link(program, template: false)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Supprimer", systemImage: "trash", role: .destructive) { deleting = program }
                            Button("Modifier", systemImage: "pencil") { editing = program }.tint(IWTheme.accent)
                        }
                        .swipeActions(edge: .leading) {
                            Button("Favori", systemImage: program.favorite ? "star.slash" : "star") {
                                var copy = program
                                copy.favorite.toggle()
                                _ = library.save(copy)
                            }.tint(IWTheme.metricPace)
                        }
                }
            }
        }
        Section("Modèles à personnaliser") {
            ForEach(templates) { program in
                link(program, template: true)
            }
        }
    }

    private func link(_ program: TrainingProgram, template: Bool) -> some View {
        NavigationLink {
            TrainingProgramDetail(program: program, template: template, source: session)
        } label: {
            HStack {
                Image(systemName: program.favorite ? "star.fill" : "figure.run")
                    .foregroundStyle(program.favorite ? IWTheme.metricPace : IWTheme.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(program.name).font(.headline)
                    if let summary = try? program.forecast(zones: model.settings.heartRateZones) {
                        let time = Formatters.duration_string(seconds: summary.seconds)
                        Text("\(summary.steps.count) étapes · \(time)\(summary.unknown > 0 ? " +" : "")")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }.padding(.vertical, 4)
        }
    }

    @ViewBuilder private var agenda: some View {
        Section {
            DatePicker("Jour", selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
            let current = calendar.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
            if current.isEmpty { Text("Aucune séance ce jour.").foregroundStyle(IWTheme.textSecondary) }
            ForEach(current) { event in eventRow(event) }
        }
        Section("À venir") {
            let future = calendar.filter { $0.date > Date() && $0.sessionID == nil && !$0.watchCompleted }
            if future.isEmpty { Text("Sélectionne un modèle pour planifier une séance.").foregroundStyle(IWTheme.textSecondary) }
            ForEach(future) { event in eventRow(event) }
        }
    }

    @ViewBuilder private var history: some View {
        Section("Séances passées ou associées") {
            let past = calendar.reversed().filter { $0.date <= Date() || $0.sessionID != nil || $0.watchCompleted }
            if past.isEmpty { Text("Aucune séance passée.").foregroundStyle(IWTheme.textSecondary) }
            ForEach(past) { event in eventRow(event) }
        }
    }

    private func eventRow(_ event: TrainingEvent) -> some View {
        NavigationLink {
            TrainingProgramDetail(program: event.program, template: false, source: session, occurrence: event)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(event.program.name).font(.headline)
                Text(event.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                if event.watchCompleted || event.sessionID != nil {
                    Label(event.sessionID != nil ? "Activité associée" : "Terminée sur la montre", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(IWTheme.metricElevation).font(.caption)
                } else {
                    Label(event.watchScheduled ? "Programmé via Exercice" : "Calendrier local",
                          systemImage: event.watchScheduled ? "applewatch" : "calendar").font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }.swipeActions(allowsFullSwipe: false) {
            Button("Retirer", systemImage: "trash", role: .destructive) { removing = event }.disabled(library.syncing)
        }
    }
}

private struct TrainingProgramDetail: View {
    let program: TrainingProgram
    let template: Bool
    let source: RunningSession?
    var occurrence: TrainingEvent?
    @Environment(PhoneAppModel.self) private var model
    @State private var library = TrainingLibrary.shared
    @State private var editing: TrainingProgram?
    @State private var date = Date().addingTimeInterval(3600)
    @State private var count = 1
    @State private var interval = 7
    @State private var sendWatch = false
    @State private var saved = false
    @State private var addedProgram: TrainingProgram?
    @State private var watchMessage: String?

    private var event: TrainingEvent? {
        library.events.first { $0.id == occurrence?.id } ?? occurrence
    }

    private var current: TrainingProgram {
        if event != nil { return program }
        return addedProgram ?? library.programs.first { $0.id == program.id } ?? program
    }

    private var zones: HeartRateZones { event?.zones ?? model.settings.heartRateZones }

    var body: some View {
        ThemedList {
            Section {
                Text(current.name).font(.title2.bold())
                if let event { Text(event.date.formatted(date: .complete, time: .shortened)).foregroundStyle(IWTheme.textSecondary) }
                TrainingForecastView(program: current, zones: zones)
                Button(template && addedProgram == nil || event != nil ? "Personnaliser une copie" : "Modifier",
                       systemImage: "pencil") {
                    var copy = current
                    if (template && addedProgram == nil) || event != nil { copy.id = UUID() }
                    editing = copy
                }
                if !template && event == nil {
                    Button("Dupliquer", systemImage: "doc.on.doc") {
                        var copy = current
                        copy.id = UUID()
                        copy.name += " · Copie"
                        editing = copy
                    }
                }
            }
            if event == nil { schedule }
            Section {
                if (try? current.expanded(zones: zones)) != nil {
                    if event.map({ $0.sessionID == nil }) ?? true {
                        Button("Envoyer à iWorkout sur la montre", systemImage: "applewatch.radiowaves.left.and.right") { sendToWatch() }
                            .accessibilityIdentifier("training-send-watch")
                    }
                    if let watchMessage { Text(watchMessage).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
                }
                TrainingWatchPreview(program: current, zones: zones)
                if let event, event.date > Date(), event.sessionID == nil, !event.watchCompleted {
                    Button(event.watchScheduled ? "Vérifier et renvoyer si nécessaire" : "Envoyer à la montre", systemImage: "applewatch") {
                        Task { await library.send([event]) }
                    }.disabled(library.syncing)
                }
                if let steps = try? current.expanded(zones: zones) {
                    NavigationLink {
                        TrainingGuide(steps: steps, zones: zones)
                    } label: { Label("Guide sur iPhone", systemImage: "play.circle.fill") }
                }
                if library.syncing { ProgressView("Synchronisation avec Exercice") }
            } header: {
                Text("Exécution")
            } footer: {
                Text("Dans iWorkout sur la montre, touche « Séance guidée » avant de démarrer. Les étapes avancent seules, avec une vibration à chaque changement.")
            }
            Section("Prévu et réalisé") {
                let plan = event ?? TrainingEvent(date: source?.startDate ?? Date(), program: current, zones: zones)
                if let session = source ?? model.sessions.first(where: { $0.id == plan.sessionID }) {
                    NavigationLink {
                        TrainingReviewView(event: plan, session: session)
                    } label: { Label("Comparer avec la sortie", systemImage: "checklist") }
                }
                NavigationLink("Choisir une activité") {
                    TrainingSessionPicker(event: plan)
                }
            }
            Section("Déroulé") {
                ForEach(current.blocks) { block in TrainingBlockRow(block: block) }
            }
        }
        .navigationTitle(event == nil ? "Modèle" : "Au calendrier").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { draft in
            TrainingProgramEditor(program: draft) { value in
                guard library.save(value) else { return false }
                if event == nil { addedProgram = value }
                saved = false
                return true
            }
        }
        .alert("Entraînements", isPresented: .init(get: { library.error != nil && editing == nil }, set: { _ in library.error = nil })) {
            Button("Fermer") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    private func sendToWatch() {
        // Un modèle fourni rejoint d'abord la bibliothèque : c'est elle que la montre reçoit.
        if event == nil, !library.programs.contains(where: { $0.id == current.id }) {
            guard library.save(current) else { return }
            addedProgram = current
        }
        if let event, event.date < Calendar.current.startOfDay(for: Date()) || event.date > Date().addingTimeInterval(13 * 86_400) {
            watchMessage = "La montre reçoit seulement les séances des deux prochaines semaines."
            return
        }
        watchMessage = model.share_programs()
            ? "Envoi demandé. La séance apparaît sur la montre dès qu’elle est à proximité."
            : "Montre injoignable. La séance partira à la prochaine connexion."
    }

    private var schedule: some View {
        Section {
            DatePicker("Départ", selection: $date, in: Date()...)
            Stepper(Plural.text(count, "séance"), value: $count, in: 1...52)
            if count > 1 { Stepper("Tous les \(interval) jours", value: $interval, in: 1...90) }
            if WorkoutScheduler.isSupported { Toggle("Synchroniser avec Exercice", isOn: $sendWatch) }
            if saved {
                Label("Ajouté au calendrier local", systemImage: "checkmark.circle.fill").foregroundStyle(IWTheme.metricElevation)
            } else {
                Button("Programmer", systemImage: "calendar.badge.plus") {
                    let events = TrainingEvent.series(program: current, zones: zones, first: date, everyDays: interval, count: count)
                    let calendar = Calendar.current
                    let new = events.filter { item in
                        !library.events.contains { $0.program == item.program && calendar.isDate(item.date, equalTo: $0.date, toGranularity: .minute) }
                    }
                    guard !new.isEmpty else { library.error = "Ces séances figurent déjà dans l’agenda."; return }
                    saved = library.update { $0.events.append(contentsOf: new) }
                    if saved && sendWatch { Task { await library.send(new) } }
                }.disabled(library.syncing || date < Date() || (try? current.expanded(zones: zones)) == nil)
                .accessibilityIdentifier("training-schedule")
            }
        } header: {
            Text("Programmation")
        } footer: {
            Text("Les séances programmées conservent leurs étapes et zones. Les modifications du modèle s’appliquent aux futures programmations. Les alertes sonores et haptiques d’Exercice se règlent sur la montre.")
        }
        .onChange(of: date) { saved = false }
        .onChange(of: interval) { saved = false }
        .onChange(of: count) { saved = false }
    }
}
