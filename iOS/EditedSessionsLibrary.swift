import SwiftUI
import MapKit
import UniformTypeIdentifiers
import iWorkoutShared

struct EditionStats: View {
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession

    var body: some View {
        let units = model.settings.unitSystem
        let distance = units == .imperial ? Formatters.distance_string_imperial(meters: session.distanceMeters) :
                                            Formatters.distance_string(meters: session.distanceMeters)
        VStack(alignment: .leading, spacing: 9) {
            Text(tr(stored: session.activityTypeName) + " · " + session.startDate.text(date: .abbreviated, time: .shortened))
                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            ViewThatFits(in: .horizontal) {
                HStack { metrics }
                VStack(alignment: .leading) { metrics }
            }.font(.title3.bold().monospacedDigit())
            LabeledContent(tr("Distance"), value: distance)
            LabeledContent(tr("Temps écoulé"), value: Formatters.duration_string(seconds: session.totalDuration))
            LabeledContent(tr("Pauses"), value: Formatters.duration_string(seconds: max(0, session.totalDuration - session.activeDuration)))
            if let hr = session.avgHeartRate {
                LabeledContent(tr("FC moyenne"), value: Formatters.number_string(hr, decimals: 0) + " bpm")
            }
            if let kcal = session.activeEnergyKcal {
                LabeledContent(tr("Énergie active"), value: Formatters.number_string(kcal, decimals: 0) + " kcal")
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    @ViewBuilder private var metrics: some View {
        Text(Formatters.duration_string(seconds: session.activeDuration) + tr(" actif"))
            .foregroundStyle(.tint)
        if session.avgPaceSecPerKm != nil {
            Text(Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: model.settings.unitSystem))
        }
    }
}

struct EditionPreview: View {
    @Environment(\.dismiss) private var dismiss
    let version: SessionEdition
    let original: RunningSession
    let onSave: () -> Void
    @State private var saving = false
    @State private var failure: String?
    var body: some View {
        NavigationStack {
            ThemedList {
                EditionComparison(original: original, version: version)
                EditionSections(version: version, saved: false)
                Section {
                    Text(tr("L’enregistrement crée une version sur cet appareil, sans modifier Santé ni l’original."))
                        .font(.footnote).foregroundStyle(IWTheme.textSecondary)
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle(tr("Avant et après"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Retour")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() }
                    else {
                        Button(tr("Enregistrer")) {
                            saving = true
                            Task {
                                defer { saving = false }
                                do {
                                    try await EditedSessionsStore.shared.save(version)
                                    onSave()
                                    dismiss()
                                } catch { failure = error.localizedDescription }
                            }
                        }.accessibilityIdentifier("edit-save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }
}

/// Avant et après, valeur par valeur, avec la portion conservée sur le tracé d'origine.
private struct EditionComparison: View {
    let original: RunningSession
    let version: SessionEdition
    @Environment(PhoneAppModel.self) private var model
    @State private var before: [CLLocationCoordinate2D] = []
    @State private var after: [[CLLocationCoordinate2D]] = []

    private struct Row: Identifiable { let id: String, old: String, new: String, change: String }

    var body: some View {
        if version.edits.count == 1, let session = version.edits.first?.session {
            if before.count > 1 {
                Section {
                    Map(interactionModes: [.zoom, .pan]) {
                        MapPolyline(coordinates: before).stroke(.gray.opacity(0.75), lineWidth: 4)
                        ForEach(after.indices, id: \.self) { MapPolyline(coordinates: after[$0]).stroke(IWTheme.accent, lineWidth: 5) }
                    }
                    .frame(height: 210).listRowInsets(EdgeInsets())
                    .accessibilityLabel(tr("Tracé d’origine en gris, tracé conservé en couleur"))
                } footer: { Text(tr("En gris, le tracé d’origine. En couleur, ce qui est conservé.")) }
            }
            Section(tr("Avant et après")) {
                Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 12) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text(tr("Avant")); Text(tr("Après")); Text(tr("Écart"))
                    }.font(.caption.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                    ForEach(rows(session)) { row in
                        GridRow {
                            Text(row.id).foregroundStyle(IWTheme.textSecondary)
                            Text(row.old)
                            Text(row.new).fontWeight(.semibold)
                            Text(row.change).foregroundStyle(row.change == "=" ? Color.secondary : IWTheme.accent)
                        }.lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityElement(children: .combine)
                    }
                }.font(.subheadline.monospacedDigit())
                if session.activityTypeName != original.activityTypeName {
                    LabeledContent(tr("Sport"), value: "\(tr(stored: original.activityTypeName)) → \(tr(stored: session.activityTypeName))")
                }
            }
            .task {
                let source = original, edit = version.edits[0]
                let paths = await Task.detached { () -> ([CLLocationCoordinate2D], [[CLLocationCoordinate2D]]) in
                    let all = source.gpsPoints, step = max(1, all.count / 1_500)
                    return (stride(from: 0, to: all.count, by: step).map { all[$0].coordinate }, edit.tracks.map { $0.map(\.coordinate) })
                }.value
                (before, after) = paths
            }
        } else { Section(tr("Séance d’origine")) { EditionStats(session: original) } }
    }

    private func rows(_ new: RunningSession) -> [Row] {
        let units = model.units
        func signed(_ value: Double, _ text: String, _ tolerance: Double) -> String { abs(value) < tolerance ? "=" : (value > 0 ? "+" : "−") + text }
        func time(_ title: String, _ a: Double, _ b: Double) -> Row {
            Row(id: title, old: Formatters.duration_string(seconds: a), new: Formatters.duration_string(seconds: b),
                change: signed(b - a, Formatters.duration_string(seconds: abs(b - a)), 0.5))
        }
        var rows = [
            Row(id: tr("Distance"), old: units.distance(original.distanceMeters), new: units.distance(new.distanceMeters),
                change: signed(new.distanceMeters - original.distanceMeters, units.distance(abs(new.distanceMeters - original.distanceMeters)), 5)),
            time(tr("Temps actif"), original.activeDuration, new.activeDuration),
            time(tr("Temps écoulé"), original.totalDuration, new.totalDuration),
            time(tr("Pauses"), max(0, original.totalDuration - original.activeDuration), max(0, new.totalDuration - new.activeDuration))
        ]
        if let a = original.avgPaceSecPerKm, let b = new.avgPaceSecPerKm {
            rows.append(Row(id: tr("Allure"), old: units.paceString(a), new: units.paceString(b), change: signed(b - a, units.paceGap(b - a), 0.5)))
        }
        func number(_ title: String, _ key: KeyPath<RunningSession, Double?>, _ unit: String) {
            guard let a = original[keyPath: key] else { return }
            let b = new[keyPath: key]
            rows.append(Row(id: title, old: units.number(a) + unit, new: b.map { units.number($0) + unit } ?? "–", change: b.map { signed($0.rounded() - a.rounded(), units.number(abs($0.rounded() - a.rounded())), 0.5) } ?? ""))
        }
        number(tr("FC moyenne"), \.avgHeartRate, " bpm")
        number(tr("Énergie"), \.activeEnergyKcal, " kcal")
        return rows
    }
}

struct EditedSessionsLibrary: View {
    let sourceID: UUID?
    @State private var archive = false
    @State private var entries: [SessionEdition.IndexEntry] = []
    @State private var loading = true
    @State private var query = ""
    @State private var problem: String?
    @State private var deleteCandidate: SessionEdition.IndexEntry?

    init(sourceID: UUID? = nil) { self.sourceID = sourceID }

    private var filtered: [SessionEdition.IndexEntry] {
        entries.filter { item in
            (sourceID.map { item.sources.contains($0) } ?? true) &&
            (query.isEmpty || [item.title, item.sport, tr(stored: item.sport), item.tags, item.shoes].joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ThemedList {
            Picker(tr("Versions"), selection: $archive) {
                Text(tr("Enregistrées")).tag(false)
                Text(tr("Archivées")).tag(true)
            }.pickerStyle(.segmented)
            if let problem {
                Text(problem).foregroundStyle(.red)
                Button(tr("Réessayer")) { Task { await refresh() } }
            } else if loading {
                ProgressView()
            } else if filtered.isEmpty {
                ContentUnavailableView(tr("Aucune version"), systemImage: "doc.on.doc",
                                       description: Text(tr("Ouvre une activité puis choisis « Modifier ou copier » pour créer une version.")))
            } else {
                Section {
                    ForEach(filtered) { item in
                        NavigationLink {
                            EditionDetail(id: item.id, archived: archive)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline)
                                Text(item.operation + " · " + Formatters.distance_string(meters: item.meters))
                                if item.count > 1 { Text(tr(grouped: "\(item.count) séances")) }
                                Text(item.created.text(date: .abbreviated, time: .shortened)).foregroundStyle(IWTheme.textSecondary)
                            }.font(.subheadline)
                        }
                        .accessibilityIdentifier("edit-library-item")
                        .swipeActions(allowsFullSwipe: false) {
                            if archive {
                                SwipeButton(tr("Supprimer"), "trash", .delete) { deleteCandidate = item }
                            }
                            Button(archive ? tr("Restaurer") : tr("Archiver")) { Task { await toggle(item.id) } }
                                .tint(archive ? .green : .orange)
                        }
                        .contextMenu {
                            Button(archive ? tr("Restaurer") : tr("Archiver")) { Task { await toggle(item.id) } }
                            if archive { Button(tr("Supprimer"), role: .destructive) { deleteCandidate = item } }
                        }
                    }
                } footer: {
                    Text(tr("Versions locales, hors statistiques et Santé. Balaye vers la gauche pour archiver ou restaurer une version."))
                }
            }
        }
        .navigationTitle(tr("Mes séances modifiées"))
        .searchable(text: $query, prompt: tr("Nom, sport, chaussures ou mot-clé"))
        .task(id: archive) { await refresh() }
        .refreshable { await refresh() }
        .confirmationDialog(tr("Supprimer définitivement cette version et ses photos ?"),
                            isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }),
                            titleVisibility: .visible, presenting: deleteCandidate) { item in
            Button(tr("Supprimer la version"), role: .destructive) {
                Task {
                    do { try await EditedSessionsStore.shared.deleteArchived(item.id); await refresh() }
                    catch { problem = error.localizedDescription }
                }
            }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }

    private func refresh() async {
        loading = true
        do {
            let snapshots = try await EditedSessionsStore.shared.list(archived: archive)
            guard !Task.isCancelled else { return }
            entries = snapshots
            problem = nil
        } catch { problem = error.localizedDescription }
        loading = false
    }

    private func toggle(_ id: UUID) async {
        do { try await EditedSessionsStore.shared.setArchived(!archive, id: id); await refresh() }
        catch { problem = error.localizedDescription }
    }
}

private struct EditionDetail: View {
    let id: UUID
    let archived: Bool
    @State private var version: SessionEdition?
    @State private var problem: String?

    var body: some View {
        ThemedList {
            if let version { EditionSections(version: version, saved: true) }
            else if let problem { Text(problem) }
            else { ProgressView(tr("Ouverture de la version…")) }
        }
        .navigationTitle(tr("Version locale"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { version = try await EditedSessionsStore.shared.load(id, archived: archived) }
            catch { problem = error.localizedDescription }
        }
    }
}

private struct EditionSections: View {
    let version: SessionEdition
    let saved: Bool
    private var journal: SessionEdition.Journal { version.journal }
    var body: some View {
        ForEach(version.edits) { edit in
            Section(tr(stored: edit.session.name ?? version.operation)) {
                EditionStats(session: edit.session)
                if let intent = edit.session.intent { LabeledContent(tr("Objectif"), value: intent.label) }
                if let comment = edit.session.comment, !comment.isEmpty { Text(comment) }
                ForEach(edit.notes, id: \.self) { Text(tr(stored: $0)).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
                EditionAnalysis(edit: edit)
                DisclosureGroup(tr("Portions conservées (\(edit.spans.count))")) {
                    ForEach(edit.spans.indices, id: \.self) { index in
                        let span = edit.spans[index]
                        Text(span.originalStart.text(date: .abbreviated, time: .standard) + " – " +
                             span.originalEnd.text(date: .abbreviated, time: .standard)).font(.caption.monospacedDigit())
                    }
                }
                if saved {
                    NavigationLink {
                        SessionEditorView(session: edit.session, journal: journal, parent: edit)
                    } label: { Label(tr("Modifier cette version"), systemImage: "scissors") }
                    NavigationLink {
                        TrainingPlannerView(session: edit.session)
                    } label: { Label(tr("Réutiliser pour un entraînement"), systemImage: "calendar.badge.plus") }
                    EditionExport(edit: edit)
                }
            }
        }
        if !journal.shoes.isEmpty || !journal.feeling.isEmpty || !journal.tags.isEmpty || journal.exertion != nil || !journal.photos.isEmpty {
            Section(tr("Journal")) {
                if !journal.shoes.isEmpty { LabeledContent(tr("Chaussures"), value: journal.shoes) }
                if !journal.tags.isEmpty { LabeledContent(tr("Mots-clés"), value: journal.tags) }
                if !journal.feeling.isEmpty { LabeledContent(tr("Ressenti"), value: journal.feeling) }
                if let rpe = journal.exertion { LabeledContent(tr("Effort"), value: "\(rpe)/10") }
                ForEach(journal.photos.indices, id: \.self) { i in
                    if let image = UIImage(data: journal.photos[i]) {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
    }
}

private struct EditionAnalysis: View {
    let edit: ActivityEdit
    @Environment(PhoneAppModel.self) private var model
    @State private var analysis: SessionAnalysis?
    @State private var tracks: [[GPSSample]] = []

    var body: some View {
        Group {
            if !tracks.isEmpty {
                Map(interactionModes: [.zoom]) {
                    ForEach(tracks.indices, id: \.self) { index in
                        MapPolyline(coordinates: tracks[index].map(\.coordinate)).stroke(.blue, lineWidth: 4)
                    }
                }.frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if let analysis {
                if let elevation = analysis.elevation, elevation.positiveElevationAvailable == true {
                    LabeledContent(tr("Dénivelé positif"), value: Formatters.number_string(elevation.positiveElevationM, decimals: 0) + " m")
                }
                if !analysis.kilometerSplits.isEmpty {
                    DisclosureGroup(tr("Temps intermédiaires")) {
                        ForEach(analysis.kilometerSplits) { split in
                            LabeledContent(Formatters.distance_string(meters: split.distanceEndM),
                                           value: Formatters.pace_string(sec_per_km: split.paceSecPerKm, unitSystem: model.settings.unitSystem))
                        }
                    }
                }
                if !edit.session.zoneSeconds.isEmpty {
                    DisclosureGroup(tr("Zones cardiaques")) {
                        ForEach(edit.session.zoneSeconds.keys.sorted(), id: \.self) { index in
                            LabeledContent(tr(grouped: "Zone \(index)"), value: Formatters.duration_string(seconds: edit.session.zoneSeconds[index] ?? 0))
                        }
                    }
                }
            } else { ProgressView(tr("Recalcul des mesures…")) }
        }
        .task {
            let item = edit
            tracks = await Task.detached { item.tracks }.value
            guard !Task.isCancelled else { return }
            analysis = await model.analysis(for: item.session, temporary: true)
        }
    }
}

private struct EditionFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}

private struct EditionExport: View {
    let edit: ActivityEdit
    @State private var exporting = false
    @State private var preparing = false
    @State private var document: EditionFile?
    @State private var fileType: UTType = .json
    @State private var filename = ""
    @State private var problem: String?

    var body: some View {
        Group {
            if preparing { ProgressView(tr("Préparation du fichier…")) }
            else {
                Menu(tr("Exporter une copie"), systemImage: "square.and.arrow.up") {
                    Button(tr("JSON · séance complète")) { export("json") }
                    if !edit.session.gpsPoints.isEmpty {
                        Button(tr("GPX · parcours seul")) { export("gpx") }
                        Button(tr("CSV · parcours et mesures")) { export("csv") }
                    }
                }
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: fileType, defaultFilename: filename) { result in
            if case .failure(let error) = result { problem = error.localizedDescription }
            document = nil
        }
    }

    private func export(_ ext: String) {
        let source = edit
        preparing = true
        problem = nil
        Task {
            defer { preparing = false }
            let bytes = await Task.detached { () -> Data? in
                switch ext {
                case "gpx":
                    var route = source
                    route.session.heartRateSamples = []
                    route.session.cadenceSamples = []
                    route.session.powerSamples = []
                    guard !route.tracks.isEmpty else { return nil }
                    return Data(route.gpx().utf8)
                case "csv": return Data(SessionExporters.csv_string(session: source.session).utf8)
                default: return SessionExporters.json_data(session: source.session)
                }
            }.value
            guard let bytes else { problem = tr("Aucun contenu exportable dans ce format."); return }
            filename = "iWorkout-" + String(edit.id.uuidString.prefix(8)) + "." + ext
            fileType = UTType(filenameExtension: ext) ?? .data
            document = EditionFile(bytes: bytes)
            exporting = true
        }
    }
}
