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
        /// Clés des modèles fournis que l'utilisateur a supprimés.
        var hiddenTemplates: [String]?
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
                self.error = tr("Lecture de la bibliothèque impossible. Le fichier est conservé sans modification.")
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
            self.error = tr("La bibliothèque n’a pas pu être enregistrée. \(error.localizedDescription)")
            return false
        }
    }

    func save(_ program: TrainingProgram) -> Bool {
        update {
            $0.programs.removeAll { $0.id == program.id }
            $0.programs.insert(program, at: 0)
        }
    }

    func isHidden(_ template: BuiltInTemplate) -> Bool { archive.hiddenTemplates?.contains(template.key) ?? false }

    func hide(_ key: String) -> Bool { update { $0.hiddenTemplates = ($0.hiddenTemplates ?? []) + [key] } }

    func restore(_ templates: [BuiltInTemplate]) {
        update { archive in archive.hiddenTemplates?.removeAll { key in templates.contains { $0.key == key } } }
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
                self.error = tr("Les séances sont conservées sur l’iPhone. \(error.localizedDescription)")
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

    /// S'arrête à la première qui résiste : les suivantes restent dans l'agenda.
    func delete(_ events: [TrainingEvent]) async {
        for event in events {
            await delete(event)
            if self.events.contains(where: { $0.id == event.id }) { return }
        }
    }
}

/// Modèle fourni avec l'app. Sa clé ne change ni avec la langue, ni d'une ouverture à l'autre, contrairement à son nom et à son identifiant.
struct BuiltInTemplate: Identifiable {
    static let example = "strength-example"
    let key: String
    let program: TrainingProgram
    var id: String { key }
}

/// Famille de séances préparées : la musculation a ses propres exercices, la course et la marche des étapes.
enum TrainingKind {
    case running, strength

    var title: String { self == .strength ? tr("Séances de musculation") : tr("Séances de course") }
    var templates: [BuiltInTemplate] {
        let isStrength = self == .strength
        let list = (isStrength ? TrainingProgram.strengthTemplates : TrainingProgram.templates).enumerated().map {
            BuiltInTemplate(key: (isStrength ? "strength-" : "running-") + String($0.offset), program: $0.element)
        }
        return isStrength ? [.init(key: BuiltInTemplate.example, program: .strengthExample)] + list : list
    }
    var draft: TrainingProgram {
        self == .strength ? TrainingProgram(name: "", exercises: [])
            : TrainingProgram(name: tr("Nouvelle séance"), blocks: [.init(.warmup, .time, 600), .init(.free, .open)])
    }
    func contains(_ program: TrainingProgram) -> Bool { (program.activity == .strength) == (self == .strength) }
}

struct TrainingPlannerView: View {
    private let session: RunningSession?
    /// nil : toutes les séances, depuis un widget ou Siri.
    private let kind: TrainingKind?
    @Environment(PhoneAppModel.self) private var model
    @State private var library = TrainingLibrary.shared
    @State private var templates: [BuiltInTemplate]
    @State private var editing: TrainingProgram?
    @State private var removing: TrainingEvent?
    @State private var reusing = false
    @State private var tab = 0
    @State private var date = Date()
    @State private var query = ""
    @State private var onlyFavorites = false

    init(session: RunningSession? = nil, kind: TrainingKind? = nil) {
        let kind = kind ?? session.map { $0.isStrength ? .strength : .running }
        self.session = session
        self.kind = kind
        _templates = State(initialValue: kind?.templates ?? TrainingKind.running.templates + TrainingKind.strength.templates)
    }

    private var own: [TrainingProgram] { library.programs.filter { kind?.contains($0) ?? true } }

    private var sorted: [TrainingProgram] {
        own.filter {
            (!onlyFavorites || $0.favorite) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }.sorted { $0.favorite && !$1.favorite }
    }
    private var calendar: [TrainingEvent] {
        library.events.sorted { $0.date < $1.date }
    }

    var body: some View {
        ThemedList {
            if library.unreadable {
                Text(tr("Bibliothèque inaccessible. Tes programmes sont préservés.")).foregroundStyle(IWTheme.textSecondary)
            }
            if let session {
                Section {
                    Button {
                        if session.isStrength {
                            var copy = session
                            copy.strength = model.strength.log(session)
                            editing = TrainingReview.reuse(copy)
                            return
                        }
                        reusing = true
                        Task {
                            let program = await Task.detached(priority: .userInitiated) { TrainingReview.reuse(session) }.value
                            reusing = false
                            editing = program
                        }
                    } label: {
                        if reusing { ProgressView() }
                        else { Label(tr("Réutiliser cette sortie"), systemImage: "doc.on.doc") }
                    }.disabled(reusing)
                    ForEach(calendar.filter { Calendar.current.isDate($0.date, inSameDayAs: session.startDate) }) { event in
                        NavigationLink {
                            TrainingReviewView(event: event, session: session)
                        } label: {
                            Label(tr(grouped: "Comparer · \(event.program.name)"), systemImage: "checklist")
                        }
                    }
                } header: {
                    Text(session.startDate.text(date: .abbreviated, time: .shortened))
                } footer: {
                    Text(session.isStrength ? tr("Reprends les muscles, les séries, les répétitions et les poids. Sélectionne une séance programmée pour la comparer.")
                         : tr("Reprends les allures par kilomètre (±5 s/km) ou l’objectif global si les séries manquent. Sélectionne une séance programmée pour la comparer."))
                }
            }
            if tab == 0 { programs }
            if tab == 1 { agenda }
            if tab == 2 { history }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(tr("Contenu"), selection: $tab) {
                Text(tr("Modèles")).tag(0)
                Text(tr("Agenda")).tag(1)
                Text(tr("Historique")).tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle(kind?.title ?? tr("Entraînements"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let kind {
                Button(tr("Créer une séance"), systemImage: "plus") { editing = kind.draft }.accessibilityIdentifier("training-new")
            } else {
                Menu(tr("Créer une séance"), systemImage: "plus") {
                    Button(tr("Séance de course"), systemImage: "figure.run") { editing = TrainingKind.running.draft }
                    Button(tr("Séance de musculation"), systemImage: "dumbbell") { editing = TrainingKind.strength.draft }
                }.accessibilityIdentifier("training-new")
            }
        }
        .task { await library.refreshWatch() }
        .refreshable { await library.refreshWatch() }
        .sheet(item: $editing) { draft in
            ProgramEditor(program: draft, save: library.save)
        }
        .confirmationDialog(tr("Retirer cette occurrence du calendrier et de la montre ? L’activité enregistrée sera conservée."),
                            isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { event in
            Button(tr("Retirer"), role: .destructive) { Task { await library.delete(event) } }
        }
        .alert(tr("Entraînements"), isPresented: .init(get: { library.error != nil && editing == nil },
                                                   set: { _ in library.error = nil })) {
            Button(tr("Fermer")) { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    @ViewBuilder private var programs: some View {
        if kind != .strength {
            NavigationLink {
                TrainingGoalsView()
            } label: {
                Label(tr("Objectifs et préparation de course"), systemImage: "flag.checkered")
            }.accessibilityIdentifier("training-goals")
        }
        if !own.isEmpty {
            Section(tr("Ma bibliothèque")) {
                TextField(tr("Rechercher un modèle"), text: $query)
                Toggle(tr("Favoris uniquement"), isOn: $onlyFavorites)
                if sorted.isEmpty { Text(tr("Aucun modèle correspondant")).foregroundStyle(IWTheme.textSecondary) }
                ForEach(sorted) { program in
                    link(program, template: nil)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // Sans confirmation : les séances déjà programmées gardent leur propre copie.
                            SwipeButton(tr("Supprimer"), "trash", .delete) {
                                withAnimation { _ = library.update { $0.programs.removeAll { $0.id == program.id } } }
                            }
                            SwipeButton(tr("Modifier"), "pencil", .edit) { editing = program }
                        }
                        .swipeActions(edge: .leading) {
                            SwipeButton(tr("Favori"), program.favorite ? "star.slash" : "star", .favorite) {
                                var copy = program
                                copy.favorite.toggle()
                                _ = library.save(copy)
                            }
                        }
                }
            }
        }
        let shown = templates.filter { !library.isHidden($0) }
        Section(tr("Modèles à personnaliser")) {
            ForEach(shown) { template in
                link(template.program, template: template.key)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        SwipeButton(tr("Supprimer"), "trash", .delete) { withAnimation { _ = library.hide(template.key) } }
                    }
            }
            if shown.count < templates.count {
                Button(tr("Rétablir les modèles supprimés"), systemImage: "arrow.uturn.backward") { withAnimation { library.restore(templates) } }
                    .accessibilityIdentifier("training-restore")
            }
        }
    }

    private func link(_ program: TrainingProgram, template: String?) -> some View {
        NavigationLink {
            TrainingProgramDetail(program: program, template: template, source: session)
        } label: {
            HStack {
                Image(systemName: program.favorite ? "star.fill" : program.activity.symbol).frame(width: 26)
                    .foregroundStyle(program.favorite ? IWTheme.metricPace : IWTheme.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(program.name).font(.headline)
                    if let exercises = program.exercises {
                        Text("\(Plural.text(exercises.count, "exercice")) · \(StrengthText.sets(program.setCount))")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                    } else if let summary = try? program.forecast(zones: model.settings.heartRateZones) {
                        let time = Formatters.duration_string(seconds: summary.seconds)
                        Text(tr(grouped: "\(summary.steps.count) étapes · \(time)\(summary.unknown > 0 ? " +" : "")"))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }.padding(.vertical, 4)
        }
    }

    @ViewBuilder private var agenda: some View {
        Section {
            DatePicker(tr("Jour"), selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
            let current = calendar.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
            if current.isEmpty { Text(tr("Aucune séance ce jour.")).foregroundStyle(IWTheme.textSecondary) }
            ForEach(current) { event in eventRow(event) }
        }
        Section(tr("À venir")) {
            let future = calendar.filter { $0.date > Date() && $0.sessionID == nil && !$0.watchCompleted }
            if future.isEmpty { Text(tr("Sélectionne un modèle pour planifier une séance.")).foregroundStyle(IWTheme.textSecondary) }
            ForEach(future) { event in eventRow(event) }
        }
    }

    @ViewBuilder private var history: some View {
        Section(tr("Séances passées ou associées")) {
            let past = calendar.reversed().filter { $0.date <= Date() || $0.sessionID != nil || $0.watchCompleted }
            if past.isEmpty { Text(tr("Aucune séance passée.")).foregroundStyle(IWTheme.textSecondary) }
            ForEach(past) { event in eventRow(event) }
        }
    }

    private func eventRow(_ event: TrainingEvent) -> some View {
        NavigationLink {
            TrainingProgramDetail(program: event.program, template: nil, source: session, occurrence: event)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(event.program.name).font(.headline)
                Text(event.date.text(date: .abbreviated, time: .shortened)).font(.subheadline)
                Text(event.program.activity.title).font(.caption).foregroundStyle(IWTheme.textSecondary)
                if event.watchCompleted || event.sessionID != nil {
                    Label(event.sessionID != nil ? tr("Activité associée") : tr("Terminée sur la montre"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(IWTheme.metricElevation).font(.caption)
                } else {
                    Label(event.watchScheduled ? tr("Programmé via Exercice") : tr("Calendrier local"),
                          systemImage: event.watchScheduled ? "applewatch" : "calendar").font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
        }.swipeActions(allowsFullSwipe: false) {
            SwipeButton(tr("Retirer"), "trash", .delete) { removing = event }.disabled(library.syncing)
        }
    }
}

private struct TrainingProgramDetail: View {
    let program: TrainingProgram
    /// Clé du modèle fourni, nil pour une séance de la bibliothèque ou de l'agenda.
    let template: String?
    let source: RunningSession?
    var occurrence: TrainingEvent?
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var library = TrainingLibrary.shared
    @State private var editing: TrainingProgram?
    /// Annulation de toutes les dates, à confirmer.
    @State private var clearing = false
    @State private var deleting = false
    @State private var date = Date()
    /// Date et heure affichées seulement après « Programmer la séance ».
    @State private var choosing = false
    @State private var count = 1
    @State private var interval = 7
    @State private var sendWatch = false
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
                LabeledContent(tr("Type d’activité"), value: current.activity.title).accessibilityIdentifier("training-activity")
                if let event { Text(event.date.text(date: .complete, time: .shortened)).foregroundStyle(IWTheme.textSecondary) }
                if let exercises = current.exercises {
                    MuscleFigure(sets: StrengthProgramSummary.sets(exercises), height: 200)
                        // Sans cela, le trait commence au mot « Face » au lieu du bord.
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                } else {
                    TrainingForecastView(program: current, zones: zones)
                    actions
                }
            }
            if let exercises = current.exercises {
                Section {
                    ForEach(exercises) { StrengthExerciseRow(exercise: $0).alignmentGuide(.listRowSeparatorLeading) { _ in 0 } }
                    StrengthProgramSummary(program: current).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    actions
                } header: {
                    Text(tr("Exercices"))
                } footer: {
                    if builtIn == BuiltInTemplate.example {
                        Text(tr("Cet exemple montre tout ce que tu peux régler : échauffement puis charges qui montent, deux exercices pour un même muscle, un repos par ligne, poids du corps, et séries à l’échec sans nombre fixé. Les poids sont à adapter dans ta copie."))
                    }
                }
            }
            if let event { if Self.isAhead(event) { cancellation(event) } } else { schedule }
            Section {
                if (try? current.expanded(zones: zones)) != nil {
                    if event.map({ $0.sessionID == nil }) ?? true {
                        Button(tr("Envoyer à iWorkout sur la montre"), systemImage: "applewatch.radiowaves.left.and.right") { sendToWatch() }
                            .accessibilityIdentifier("training-send-watch")
                    }
                    if let watchMessage { Text(watchMessage).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
                }
                TrainingWatchPreview(program: current, zones: zones)
                if let event, Self.isAhead(event) {
                    Button(event.watchScheduled ? tr("Vérifier et renvoyer si nécessaire") : tr("Envoyer à la montre"), systemImage: "applewatch") {
                        Task { await library.send([event]) }
                    }.disabled(library.syncing)
                }
                if let steps = try? current.expanded(zones: zones) {
                    NavigationLink {
                        TrainingGuide(steps: steps, zones: zones)
                    } label: { Label(tr("Guide sur iPhone"), systemImage: "play.circle.fill") }
                }
                if library.syncing { ProgressView(tr("Synchronisation avec Exercice")) }
            } header: {
                Text(tr("Exécution"))
            } footer: {
                Text(tr(grouped: "Dans iWorkout sur la montre, touche « … » sur la carte \(current.activity.title), puis « Séances guidées ». ") + (current.exercises == nil ? tr("Les étapes avancent seules, avec une vibration à chaque changement.")
                     : tr("La montre propose chaque série avec ses répétitions et son poids, puis passe à l’exercice suivant.")))
            }
            Section(tr("Prévu et réalisé")) {
                let plan = event ?? TrainingEvent(date: source?.startDate ?? Date(), program: current, zones: zones)
                if let session = source ?? model.sessions.first(where: { $0.id == plan.sessionID }) {
                    NavigationLink {
                        TrainingReviewView(event: plan, session: session)
                    } label: { Label(tr("Comparer avec la sortie"), systemImage: "checklist") }
                }
                NavigationLink(tr("Choisir une activité")) {
                    TrainingSessionPicker(event: plan)
                }
            }
            if current.exercises == nil {
                Section(tr("Déroulé")) {
                    ForEach(current.blocks) { block in TrainingBlockRow(block: block, sport: current.activity) }
                }
            }
        }
        .navigationTitle(event == nil ? tr("Modèle") : tr("Au calendrier")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { draft in
            ProgramEditor(program: draft) { value in
                guard library.save(value) else { return false }
                if event == nil { addedProgram = value }
                return true
            }
        }
        .alert(tr("Entraînements"), isPresented: .init(get: { library.error != nil && editing == nil }, set: { _ in library.error = nil })) {
            Button(tr("Fermer")) { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    @ViewBuilder private var actions: some View {
        Button(builtIn != nil || event != nil ? tr("Personnaliser une copie") : tr("Modifier"),
               systemImage: "pencil") {
            var copy = current
            if builtIn != nil || event != nil { copy.id = UUID() }
            editing = copy
        }
        if template == nil && event == nil {
            Button(tr("Dupliquer"), systemImage: "doc.on.doc") {
                var copy = current
                copy.id = UUID()
                copy.name += tr(" · Copie")
                editing = copy
            }
        }
        if event == nil {
            Button(tr("Supprimer ce modèle"), systemImage: "trash", role: .destructive) { deleting = true }
                .foregroundStyle(IWTheme.metricHeartRate).accessibilityIdentifier("training-delete")
                .confirmationDialog(tr("Supprimer « \(current.name) » ? Les séances déjà programmées restent dans l’agenda."), isPresented: $deleting, titleVisibility: .visible) {
                    Button(tr("Supprimer"), role: .destructive) {
                        let id = current.id
                        if builtIn.map(library.hide) ?? library.update({ archive in archive.programs.removeAll { $0.id == id } }) { dismiss() }
                    }
                }
        }
    }

    private func sendToWatch() {
        // Un modèle fourni rejoint d'abord la bibliothèque : c'est elle que la montre reçoit.
        if event == nil, !library.programs.contains(where: { $0.id == current.id }) {
            guard library.save(current) else { return }
            addedProgram = current
        }
        if let event, event.date < Calendar.current.startOfDay(for: Date()) || event.date > Date().addingTimeInterval(13 * 86_400) {
            watchMessage = tr("La montre reçoit seulement les séances des deux prochaines semaines.")
            return
        }
        watchMessage = model.share_programs()
            ? tr("Envoi demandé. La séance apparaît sur la montre dès qu’elle est à proximité.")
            : tr("Montre injoignable. La séance partira à la prochaine connexion.")
    }

    /// Modèle fourni, tant qu'il n'a pas été copié dans la bibliothèque.
    private var builtIn: String? { addedProgram == nil ? template : nil }

    /// Occurrences à venir de cette séance.
    private var planned: [TrainingEvent] {
        // Un modèle fourni change d'identifiant à chaque ouverture : ses dates se retrouvent par son nom.
        let isBuiltIn = builtIn != nil
        return library.events.filter { item in
            guard Self.isAhead(item) else { return false }
            guard isBuiltIn, item.program.id != current.id else { return item.program.id == current.id }
            return item.program.name == current.name && item.program.activity == current.activity && !library.programs.contains { $0.id == item.program.id }
        }.sorted { $0.date < $1.date }
    }

    private static func isAhead(_ event: TrainingEvent) -> Bool { event.date > Date() && event.sessionID == nil && !event.watchCompleted }

    private static func moment(_ date: Date) -> String {
        date.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide)) + tr(" à\u{a0}") + date.text(date: .omitted, time: .shortened)
    }

    private var schedule: some View {
        Section {
            ForEach(planned.prefix(3)) { item in
                HStack(spacing: 8) {
                    Label(tr("Prévue ") + Self.moment(item.date), systemImage: "checkmark.circle.fill").foregroundStyle(IWTheme.metricElevation)
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("training-planned")
                    Button { Task { await library.delete(item) } } label: {
                        Text(tr("Annuler")).fontWeight(.semibold).foregroundStyle(IWTheme.metricHeartRate).frame(minHeight: IWTheme.touchTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless).disabled(library.syncing)
                    .accessibilityLabel(tr("Annuler la séance prévue ") + Self.moment(item.date)).accessibilityIdentifier("training-unplan")
                }
            }
            if planned.count > 3 { Text(tr(grouped: "Et \(planned.count - 3) de plus dans l’agenda.")).font(.subheadline).foregroundStyle(IWTheme.textSecondary) }
            if planned.count > 1 {
                Button(tr(grouped: "Annuler les \(planned.count) dates"), systemImage: "calendar.badge.minus", role: .destructive) { clearing = true }
                    .foregroundStyle(IWTheme.metricHeartRate).disabled(library.syncing).accessibilityIdentifier("training-unplan-all")
                    .confirmationDialog(tr(grouped: "Annuler les \(planned.count) dates prévues ?"), isPresented: $clearing, titleVisibility: .visible) {
                        Button(tr("Annuler toutes les dates"), role: .destructive) { Task { await library.delete(planned) } }
                        Button(tr("Garder"), role: .cancel) {}
                    }
            }
            if choosing {
                DatePicker(tr("Date"), selection: $date, in: Date()..., displayedComponents: .date).accessibilityIdentifier("training-date")
                DatePicker(tr("Heure"), selection: $date, in: Date()..., displayedComponents: .hourAndMinute).accessibilityIdentifier("training-time")
                Stepper(count == 1 ? tr("Une seule fois") : Plural.text(count, "séance"), value: $count, in: 1...52)
                if count > 1 { Stepper(interval == 1 ? tr("Tous les jours") : tr("Tous les \(interval) jours"), value: $interval, in: 1...90) }
                if WorkoutScheduler.isSupported { Toggle(tr("Synchroniser avec Exercice"), isOn: $sendWatch) }
                Button(action: confirm) {
                    Text(tr("Confirmer")).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                }
                .disabled(library.syncing || date < Date()).accessibilityIdentifier("training-schedule-confirm")
                Button(tr("Annuler"), role: .cancel) { withAnimation { choosing = false } }.frame(maxWidth: .infinity)
                    .accessibilityIdentifier("training-schedule-cancel")
            } else {
                Button(planned.isEmpty ? tr("Programmer la séance") : tr("Programmer une autre date"), systemImage: "calendar.badge.plus") {
                    // L'heure pleine suivante, à ajuster. Au moins un quart d'heure devant : elle ne passe pas pendant le réglage.
                    date = Calendar.current.nextDate(after: Date().addingTimeInterval(900), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date().addingTimeInterval(3_600)
                    count = 1
                    withAnimation { choosing = true }
                }
                .disabled((try? current.expanded(zones: zones)) == nil).accessibilityIdentifier("training-schedule")
            }
        } header: {
            Text(tr("Programmation"))
        } footer: {
            if choosing { Text(tr("La séance programmée garde sa propre copie : modifier le modèle ensuite ne la change pas.")) }
        }
    }

    /// Fiche ouverte depuis l'agenda : elle se ferme une fois la séance retirée.
    private func cancellation(_ event: TrainingEvent) -> some View {
        Section(tr("Programmation")) {
            Button(tr("Annuler cette séance"), systemImage: "calendar.badge.minus", role: .destructive) {
                Task {
                    await library.delete(event)
                    if !library.events.contains(where: { $0.id == event.id }) { dismiss() }
                }
            }
            .foregroundStyle(IWTheme.metricHeartRate).disabled(library.syncing).accessibilityIdentifier("training-unplan")
        }
    }

    private func confirm() {
        let events = TrainingEvent.series(program: current, zones: zones, first: date, everyDays: interval, count: count)
        let calendar = Calendar.current
        let new = events.filter { item in
            !library.events.contains { $0.program == item.program && calendar.isDate(item.date, equalTo: $0.date, toGranularity: .minute) }
        }
        guard !new.isEmpty else { library.error = tr("Ces séances figurent déjà dans l’agenda."); return }
        guard library.update({ $0.events.append(contentsOf: new) }) else { return }
        withAnimation { choosing = false }
        if sendWatch { Task { await library.send(new) } }
    }
}
