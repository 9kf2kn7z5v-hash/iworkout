import SwiftUI
import MapKit
import Charts
import PhotosUI
import iWorkoutShared

/// No writes take place until the user accepts a preview.
struct SessionEditorView: View {
    private enum Action: String, CaseIterable {
        case copy = "Dupliquer ou corriger"
        case trim = "Extraire une portion"
        case race = "Extraire la course officielle"
        case remove = "Retirer des portions"
        case split = "Scinder en plusieurs séances"
        case stops = "Supprimer les temps morts"
        case merge = "Fusionner des activités"
        var symbol: String {
            switch self {
            case .copy: "doc.on.doc"
            case .trim: "crop"
            case .race: "flag.checkered"
            case .remove: "minus.circle"
            case .split: "scissors"
            case .stops: "pause.circle"
            case .merge: "arrow.triangle.merge"
            }
        }
    }

    private struct Detection: Equatable {
        var threshold = 0.5
        var duration = 15.0
    }

    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    private let parent: ActivityEdit?
    @State private var action: Action = .copy
    @State private var title: String
    @State private var notes: String
    @State private var sport: String
    @State private var intent: SessionIntent?
    @State private var journal: SessionEdition.Journal
    @State private var photos: [PhotosPickerItem] = []
    @State private var start: Double = 0
    @State private var end: Double
    @State private var endSelected = false
    @State private var axis: EditDistanceAxis?
    @State private var windows: [Double: PauseInterval] = [:]
    @State private var official: Double?
    @State private var distanceMode = false
    @State private var profile: [MetricSample] = []
    @State private var points: [GPSSample] = []
    @State private var removed: [PauseInterval] = []
    @State private var boundaries: Set<Date> = []
    @State private var detection = Detection()
    @State private var detected: [PauseInterval] = []
    @State private var removing: Set<PauseInterval> = []
    @State private var selected: [String: HistoryEntry] = [:]
    @State private var keepGaps = true
    @State private var adjustments = ActivityEditor.Adjustments()
    @State private var distanceText = ""
    @State private var altitudeText = ""
    @State private var edition: SessionEdition?
    @State private var busy = false
    @State private var photoBusy = false
    @State private var problem: String?
    @State private var saved = false

    init(session: RunningSession, journal: SessionEdition.Journal = .init(), parent: ActivityEdit? = nil) {
        self.parent = parent
        self.session = session
        _title = State(initialValue: tr(stored: session.name ?? session.activityTypeName))
        _notes = State(initialValue: session.comment ?? "")
        _sport = State(initialValue: session.activityTypeName)
        _intent = State(initialValue: session.intent)
        _end = State(initialValue: max(0, session.endDate.timeIntervalSince(session.startDate)))
        _journal = State(initialValue: journal)
    }

    /// Mêmes noms que les activités lues dans Santé, plus celui d'origine.
    private var sports: [String] {
        let known = ["Course", "Marche", "Randonnée", "Cyclisme", "Natation", "Elliptique", "Aviron", "Renforcement musculaire", "Cross-training", "Yoga", "Activité"]
        return known.contains(session.activityTypeName) ? known : [session.activityTypeName] + known
    }
    private var duration: Double { session.endDate.timeIntervalSince(session.startDate) }
    private var interval: PauseInterval {
        .init(start: session.startDate.addingTimeInterval(start), end: session.startDate.addingTimeInterval(end))
    }
    private var imperial: Bool { model.settings.unitSystem == .imperial }
    private var unit: String { imperial ? "mi" : "km" }
    private var metersPerUnit: Double { imperial ? 1_609.344 : 1_000 }
    private var showSelection: Bool { action == .trim || action == .race || action == .remove || action == .split }

    var body: some View {
        ThemedForm {
            Section {
                EditionStats(session: session)
                Picker(tr("Action"), selection: $action) {
                    ForEach(Action.allCases, id: \.self) { action in
                        Label(tr(stored: action.rawValue), systemImage: action.symbol).tag(action)
                    }
                }
                .accessibilityIdentifier("edit-action")
            } footer: {
                Text(tr("L’original reste intact. Les versions locales sont exclues des statistiques et de Santé."))
            }
            if action == .race { race }
            if showSelection { timeline }
            if action == .stops { pauses }
            if action == .merge { merge }
            metadata
            corrections
            Section {
                Button { Task { await preview() } } label: {
                    if busy { ProgressView(tr("Préparation…")) }
                    else { Label(tr("Comparer avant d’enregistrer"), systemImage: "rectangle.split.2x1") }
                }
                .disabled(!canPreview || busy || photoBusy)
                .accessibilityIdentifier("edit-preview")
                if saved {
                    NavigationLink { EditedSessionsLibrary() } label: {
                        Label(tr("Version enregistrée · ouvrir mes versions"), systemImage: "checkmark.circle.fill")
                    }.accessibilityIdentifier("edit-saved-library")
                }
            }
            Section(tr("Réutiliser l’original")) {
                if session.gpsPoints.count > 1 {
                    NavigationLink { RouteWorkshop(session: session) } label: { Label(tr("Copier le parcours"), systemImage: "map") }
                }
                NavigationLink { TrainingPlannerView(session: session) } label: {
                    Label(tr("Créer un entraînement"), systemImage: "calendar.badge.plus")
                }
                NavigationLink { EditedSessionsLibrary(sourceID: session.id) } label: {
                    Label(tr("Historique des versions"), systemImage: "clock.arrow.circlepath")
                }
            }
        }
        .navigationTitle(tr("Modifier ou copier"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .disabled(busy)
        .task { await prepare() }
        .task(id: detection) { await detect() }
        .task(id: photos) { await loadPhotos() }
        .sheet(item: $edition) { version in
            EditionPreview(version: version, original: session) { saved = true }
        }
        .alert(tr("Édition impossible"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(tr("Fermer"), role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    private var canPreview: Bool {
        guard duration > 0 else { return false }
        switch action {
        case .copy: return true
        case .merge: return !selected.isEmpty
        case .split: return !boundaries.isEmpty
        case .stops: return !removing.isEmpty
        case .trim, .race: return start < end
        case .remove: return !removed.isEmpty
        }
    }

    /// Course chronométrée au milieu d'une séance avec échauffement et retour au calme.
    private var race: some View {
        Section {
            ForEach([5_000.0, 10_000, 15_000, 21_097.5, 42_195].filter { $0 <= (axis?.total ?? 0) }, id: \.self) { meters in
                let found = windows[meters]
                Button {
                    guard let found else { return }
                    start = found.start.timeIntervalSince(session.startDate)
                    end = found.end.timeIntervalSince(session.startDate)
                    intent = .race
                    official = meters
                } label: {
                    LabeledContent {
                        Text(found.map { Formatters.duration_string(seconds: $0.duration) } ?? "–").monospacedDigit()
                    } label: { Label(model.units.distance(meters), systemImage: official == meters ? "checkmark.circle.fill" : "circle") }
                }.disabled(found == nil).accessibilityIdentifier("race-\(Int(meters))")
            }
            if axis != nil, (axis?.total ?? 0) < 5_000 {
                Text(tr("La séance fait moins de 5 km. Place toi-même le départ et l’arrivée.")).foregroundStyle(IWTheme.textSecondary)
            }
        } header: { Text(tr("Distance officielle")) } footer: {
            Text(tr("La portion proposée est la plus rapide sur cette distance, arrêts compris. Une montre mesure souvent un peu plus que la distance officielle : ajuste les bornes au départ et à l’arrivée réels, puis corrige la distance finale si besoin."))
        }
    }

    private var timeline: some View {
        Section {
            if action != .split {
                Picker(tr("Borne à placer"), selection: $endSelected) {
                    Text(tr("Début")).tag(false)
                    Text(tr("Fin")).tag(true)
                }.pickerStyle(.segmented)
            }
            if !points.isEmpty {
                EditRoutePicker(points: points, highlight: action == .split ? nil : interval,
                                pins: action == .split ? Array(boundaries) + [interval.start] : [interval.start, interval.end]) {
                    place($0.timestamp.timeIntervalSince(session.startDate))
                }
            }
            if !profile.isEmpty {
                Chart {
                    ForEach(profile, id: \.timestamp) { sample in
                        LineMark(x: .value(tr("Temps"), sample.timestamp.timeIntervalSince(session.startDate)),
                                 y: .value(tr("FC"), sample.value)).foregroundStyle(.pink)
                    }
                    if action != .split {
                        RectangleMark(xStart: .value(tr("Début"), start), xEnd: .value(tr("Fin"), end)).foregroundStyle(.blue.opacity(0.13))
                    }
                    RuleMark(x: .value(tr("Borne"), endSelected && action != .split ? end : start)).foregroundStyle(.blue)
                }
                .chartXScale(domain: 0...max(1, duration))
                .chartXAxis(.hidden)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle()).onTapGesture { location in
                            if let frame = proxy.plotFrame,
                               let t: Double = proxy.value(atX: location.x - geo[frame].minX) { place(t) }
                        }
                    }
                }
                .frame(height: 95)
                .accessibilityLabel(tr("Fréquence cardiaque en battements par minute"))
            }
            if (axis?.total ?? 0) > 0 {
                Picker(tr("Unité de sélection"), selection: $distanceMode) {
                    Text(tr("Temps")).tag(false)
                    Text(tr("Distance")).tag(true)
                }.pickerStyle(.segmented)
            }
            control(isEnd: false)
            if action != .split { control(isEnd: true) }
            switch action {
            case .remove:
                Button(tr("Retirer cette portion")) {
                    removed.append(interval)
                }.disabled(start >= end || removed.contains(interval))
                ForEach(removed, id: \.self) { item in
                    Button { removed.removeAll { $0 == item } } label: {
                        Label(rangeTitle(item), systemImage: "xmark.circle")
                    }
                }
            case .split:
                Button(tr("Ajouter une coupe")) { boundaries.insert(interval.start) }
                    .disabled(start <= 0 || start >= duration || boundaries.contains(interval.start))
                ForEach(boundaries.sorted(), id: \.self) { date in
                    Button { boundaries.remove(date) } label: {
                        Label(time(date), systemImage: "xmark.circle")
                    }
                }
            default:
                LabeledContent(tr("Durée retenue"), value: Formatters.duration_string(seconds: interval.duration))
            }
        } header: {
            Text(tr("Sélection"))
        } footer: {
            Text(tr("Touche le parcours ou la courbe cardiaque pour placer la borne. Les boutons − et + permettent un réglage précis."))
        }
    }

    private func control(isEnd: Bool) -> some View {
        let maximum = distanceMode ? (axis?.total ?? 0) : duration
        let date = isEnd ? interval.end : interval.start
        let number = distanceMode ? axis?.meters(at: date) ?? 0 : (isEnd ? end : start)
        let value = Binding<Double>(get: { min(maximum, max(0, number)) }, set: { input in
            let raw = min(maximum, max(0, input))
            let seconds = distanceMode ? (axis?.date(at: raw)?.timeIntervalSince(session.startDate) ?? 0) : raw
            if isEnd { end = max(start, seconds) }
            else { start = min(action == .split ? duration : end, seconds) }
            endSelected = isEnd
        })
        let label = action == .split ? tr("Coupe") : (isEnd ? tr("Fin") : tr("Début"))
        let subtitle = axis?.meters(at: date).map { Formatters.number_string($0 / metersPerUnit, decimals: 3) + " " + unit }
        return VStack {
            Stepper(value: value, in: 0...max(1, maximum), step: 1) {
                Text(label + " · " + time(date)).font(.subheadline.monospacedDigit())
                if let subtitle { Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary) }
            }
            Slider(value: value, in: 0...max(1, maximum))
                .accessibilityLabel(label)
                .accessibilityIdentifier(isEnd ? "edit-end" : "edit-start")
                .accessibilityValue(time(date))
        }
    }

    private func place(_ seconds: Double) {
        let t = min(duration, max(0, seconds))
        if action == .split { start = t }
        else if endSelected { end = max(t, start) }
        else { start = min(t, end) }
    }

    private var pauses: some View {
        Section {
            Stepper(tr(grouped: "Vitesse ≤ \(Formatters.number_string(detection.threshold)) m/s"),
                    value: $detection.threshold, in: 0...2, step: 0.1)
            Stepper(tr(grouped: "Durée ≥ \(Int(detection.duration)) s"), value: $detection.duration, in: 5...300, step: 5)
            if !points.isEmpty, !detected.isEmpty {
                EditRoutePicker(points: points, highlight: nil, pins: detected.map(\.start)) { p in
                    guard let best = detected.min(by: { abs($0.start.timeIntervalSince(p.timestamp)) < abs($1.start.timeIntervalSince(p.timestamp)) }) else { return }
                    if !removing.insert(best).inserted { removing.remove(best) }
                }
            }
            if detected.isEmpty {
                Text(tr("Aucun arrêt enregistré ou détecté avec ces seuils. Essaie le retrait manuel.")).foregroundStyle(IWTheme.textSecondary)
            } else {
                Button(removing.count == detected.count ? tr("Tout conserver") : tr("Tout retirer")) {
                    removing = removing.count == detected.count ? [] : Set(detected)
                }
                ForEach(detected, id: \.self) { pause in
                    Toggle(isOn: Binding(get: { removing.contains(pause) }, set: { remove in
                        if remove { removing.insert(pause) } else { removing.remove(pause) }
                    })) {
                        Text(rangeTitle(pause)).monospacedDigit()
                        Text(tr("Retirer ") + Formatters.duration_string(seconds: pause.duration)).font(.caption)
                    }
                }
            }
        } header: {
            Text(tr("Arrêts à supprimer"))
        } footer: {
            Text(tr("Les pauses enregistrées sont toujours proposées. La détection utilise les variations de distance cumulée, en ignorant les interruptions de mesure de plus de 15 s."))
        }
    }

    private var merge: some View {
        Section {
            Toggle(tr("Conserver les interruptions en pause"), isOn: $keepGaps)
            ForEach(selected.values.sorted { $0.startDate < $1.startDate }) { entry in
                Button { selected[entry.id] = nil } label: {
                    Label(entry.startDate.text(date: .abbreviated, time: .shortened), systemImage: "minus.circle")
                }
            }
            NavigationLink {
                MergeCandidates(session: session, selected: $selected)
            } label: { Label(tr("Choisir des activités"), systemImage: "plus.circle") }
        } header: {
            Text(tr("Fusion chronologique"))
        } footer: {
            Text(tr("Chaque portion commune est conservée une seule fois, depuis la première activité. Les doublons complets sont refusés."))
        }
    }

    private var metadata: some View {
        Section(tr("Journal")) {
            TextField(tr("Nom de la séance"), text: $title)
            TextField(tr("Notes"), text: $notes, axis: .vertical).lineLimit(2...6)
            DisclosureGroup(tr("Activité et ressenti")) {
                Picker(tr("Sport"), selection: $sport) {
                    ForEach(sports, id: \.self) { Text(tr(stored: $0)).tag($0) }
                }.accessibilityIdentifier("edit-sport")
                Picker(tr("Objectif"), selection: $intent) {
                    Text(tr("Non indiqué")).tag(SessionIntent?.none)
                    ForEach(SessionIntent.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                TextField(tr("Chaussures"), text: $journal.shoes)
                TextField(tr("Mots-clés, séparés par des virgules"), text: $journal.tags)
                TextField(tr("Ressenti"), text: $journal.feeling)
                Picker(tr("Effort perçu"), selection: $journal.exertion) {
                    Text(tr("Non indiqué")).tag(Int?.none)
                    ForEach(1...10, id: \.self) { Text("\($0)/10").tag(Optional($0)) }
                }
                let photoCount = journal.photos.count
                PhotosPicker(selection: $photos, maxSelectionCount: 6, matching: .images) {
                    Label(tr(grouped: "Photos locales (\(photoCount))"), systemImage: "photo.on.rectangle")
                }
                if photoBusy { ProgressView() }
                if !journal.photos.isEmpty {
                    Button(tr("Retirer les photos de cette copie")) { photos = []; journal.photos = [] }
                }
            }
        }
    }

    private var corrections: some View {
        Section {
            DisclosureGroup(tr("Corrections et confidentialité")) {
                if action != .split {
                    TextField(tr(grouped: "Distance finale en \(unit)"), text: $distanceText).keyboardType(.decimalPad)
                }
                if session.gpsPoints.count > 1 || action == .merge {
                    Toggle(tr("Écarter les anomalies GPS"), isOn: $adjustments.filterGPS)
                    TextField(tr("Décalage d’altitude en mètres (±)"), text: $altitudeText).keyboardType(.numbersAndPunctuation)
                    Toggle(tr("Retirer toutes les positions"), isOn: $adjustments.hideAllLocations)
                    if !adjustments.hideAllLocations {
                        Stepper(tr(grouped: "Masquer \(Int(adjustments.privacyRadius)) m aux extrémités"), value: $adjustments.privacyRadius,
                                in: 0...3_000, step: 50)
                        if adjustments.privacyRadius > 0, !points.isEmpty {
                            Text(tr("Touche un lieu supplémentaire à masquer dans ce rayon.")).font(.caption)
                            EditRoutePicker(points: points, highlight: nil, pins: [adjustments.privacyCenter?.timestamp].compactMap { $0 }) {
                                adjustments.privacyCenter = $0
                            }
                            if adjustments.privacyCenter != nil {
                                Button(tr("Retirer la zone supplémentaire")) { adjustments.privacyCenter = nil }
                            }
                        }
                    }
                }
            }
        }
    }

    private func time(_ date: Date) -> String {
        Formatters.duration_string(seconds: date.timeIntervalSince(session.startDate))
    }

    private func rangeTitle(_ range: PauseInterval) -> String {
        time(range.start) + " – " + time(range.end)
    }

    private func prepare() async {
        let s = session
        guard axis == nil else { return }
        if parent == nil, let annotations = try? await SessionJournalStore.shared.load(),
           let saved = annotations.entries[SessionJournal.key(s)] {
            if title == tr(stored: s.name ?? s.activityTypeName), !saved.title.isEmpty { title = saved.title }
            if notes == (s.comment ?? "") { notes = saved.notes }
            if intent == s.intent { intent = saved.intent }
            journal.tags = saved.tags
            journal.exertion = saved.effort
            journal.feeling = saved.feeling
        }
        if parent == nil, journal.shoes.isEmpty { journal.shoes = model.gear.locker.gear(.shoes, for: s)?.name ?? "" }
        let content = await Task.detached(priority: .userInitiated) {
            let fixes = TrackSeries.normalized_points(s.gpsPoints)
            let spacing = max(1, fixes.count / 1_500)
            var points = stride(from: 0, to: fixes.count, by: spacing).map { fixes[$0] }
            if let last = fixes.last, points.last != last { points.append(last) }
            return (EditDistanceAxis(session: s), SampleSeriesMath.downsample(s.heartRateSamples, targetCount: 220), points)
        }.value
        guard !Task.isCancelled else { return }
        (axis, profile, points) = content
        let source = content.0
        windows = await Task.detached(priority: .userInitiated) {
            Dictionary(uniqueKeysWithValues: [5_000.0, 10_000, 15_000, 21_097.5, 42_195].compactMap { meters in source.fastest(meters).map { (meters, $0) } })
        }.value
    }

    private func detect() async {
        let s = session, settings = detection
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let candidates = await Task.detached {
            ActivityEditor.stops(s, thresholdMs: settings.threshold, minimum: settings.duration)
        }.value
        if !Task.isCancelled {
            detected = candidates
            removing = Set(candidates)
        }
    }

    private func loadPhotos() async {
        guard !photos.isEmpty else { return }
        photoBusy = true
        defer { photoBusy = false }
        var values: [Data] = []
        for item in photos {
            guard !Task.isCancelled else { return }
            if let bytes = try? await item.loadTransferable(type: Data.self),
               let photo = await Task.detached(operation: {
                   UIImage(data: bytes)?.preparingThumbnail(of: CGSize(width: 1280, height: 1280))?.jpegData(compressionQuality: 0.82)
               }).value { values.append(photo) }
            else { problem = tr("Impossible de charger une photo. Réessaie depuis Photos.") }
        }
        if !Task.isCancelled { journal.photos = values }
    }

    private func operation() async throws -> ActivityEditor.Operation {
        switch action {
        case .copy: return .copy
        case .trim, .race: return .keep(interval)
        case .remove: return .remove(removed)
        case .split: return .split(Array(boundaries))
        case .stops: return .remove(Array(removing))
        case .merge:
            var sources: [RunningSession] = []
            for entry in selected.values {
                switch entry {
                case .session(let s):
                    guard let full = await model.full_session(s) else { throw ActivityEditor.Failure.missingDistance }
                    sources.append(full)
                case .healthWorkout(let workout):
                    let detailed = await model.load_full_workout(workout)
                    let zones = model.settings.heartRateZones
                    let converted = await Task.detached { HealthWorkoutImporter.session(from: detailed, zones: zones) }.value
                    guard let converted else { throw ActivityEditor.Failure.missingDistance }
                    sources.append(converted)
                }
            }
            return .merge(sources, preserveGaps: keepGaps)
        }
    }

    private func preview() async {
        busy = true
        defer { busy = false }
        func number(_ text: String) -> Double? {
            Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
        }
        var request = adjustments
        if !distanceText.isEmpty && action != .split {
            guard let d = number(distanceText), d.isFinite, d > 0, d * metersPerUnit <= 10_000_000 else {
                problem = tr("Distance invalide. Saisis une valeur en ") + unit + "."
                return
            }
            request.distance = d * metersPerUnit
        }
        if !altitudeText.isEmpty {
            guard let offset = number(altitudeText), offset.isFinite, abs(offset) <= 10_000 else {
                problem = tr("Correction d’altitude invalide.")
                return
            }
            request.altitudeOffset = offset
        }
        do {
            let op = try await operation(), s = session, values = request, previous = parent
            var edits = try await Task.detached(priority: .userInitiated) {
                try ActivityEditor.apply(op, to: s, adjustments: values, parent: previous)
            }.value
            for index in edits.indices {
                let original = session.name ?? session.activityTypeName
                let name = title.isEmpty ? session.activityTypeName : title == tr(stored: original) ? original : title
                edits[index].session.name = edits.count == 1 ? name : name + " · \(index + 1)"
                edits[index].session.comment = notes.isEmpty ? nil : notes
                edits[index].session.intent = intent
                if !sport.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { edits[index].session.activityTypeName = sport }
            }
            edition = SessionEdition(operation: action.rawValue, edits: edits, journal: journal)
        } catch { problem = error.localizedDescription }
    }
}

private struct EditRoutePicker: View {
    let points: [GPSSample]
    let highlight: PauseInterval?
    let pins: [Date]
    let choose: (GPSSample) -> Void

    private var selectedPoints: [CLLocationCoordinate2D] {
        guard let highlight else { return [] }
        return points.filter { $0.timestamp >= highlight.start && $0.timestamp <= highlight.end }.map(\.coordinate)
    }

    var body: some View {
        MapReader { proxy in
            Map(interactionModes: [.zoom]) {
                MapPolyline(coordinates: points.map(\.coordinate)).stroke(.gray.opacity(0.6), lineWidth: 4)
                if selectedPoints.count > 1 {
                    MapPolyline(coordinates: selectedPoints).stroke(.blue, lineWidth: 5)
                }
                ForEach(pins.indices, id: \.self) { i in
                    if let p = nearest(pins[i]) {
                        Annotation("", coordinate: p.coordinate) {
                            Circle().fill(i == 0 ? Color.green : Color.orange).frame(width: 14, height: 14)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }
            }.onTapGesture { position in
                if let center = proxy.convert(position, from: .local) {
                    func distance(_ point: GPSSample) -> Double {
                        RunningMath.haversine_meters(from_lat: center.latitude, from_lon: center.longitude,
                                                     to_lat: point.latitude, to_lon: point.longitude)
                    }
                    if let item = points.min(by: { distance($0) < distance($1) }) { choose(item) }
                }
            }
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func nearest(_ date: Date) -> GPSSample? {
        points.min { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }
    }
}

private struct MergeCandidates: View {
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    @Binding var selected: [String: HistoryEntry]

    private var candidates: [HistoryEntry] {
        let excluded = Set([session.id.uuidString.lowercased(), session.healthKitUUID?.lowercased()].compactMap { $0 })
        return model.history_entries.filter { entry in
            let sport: String
            switch entry {
            case .session(let s):
                if excluded.contains(s.id.uuidString.lowercased()) || excluded.contains(s.healthKitUUID?.lowercased() ?? "") { return false }
                sport = s.activityTypeName
            case .healthWorkout(let w):
                if excluded.contains(w.id.lowercased()) { return false }
                sport = w.activityTypeName
            }
            return sport.localizedCaseInsensitiveCompare(session.activityTypeName) == .orderedSame
        }.sorted { abs($0.startDate.timeIntervalSince(session.startDate)) < abs($1.startDate.timeIntervalSince(session.startDate)) }
    }

    var body: some View {
        ThemedList {
            Section(tr("Même sport · dates les plus proches")) {
                if candidates.isEmpty { Text(tr("Aucune autre activité compatible dans la liste chargée.")).foregroundStyle(IWTheme.textSecondary) }
                ForEach(candidates) { entry in
                    Button {
                        if selected[entry.id] == nil { selected[entry.id] = entry } else { selected[entry.id] = nil }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.startDate.text(date: .abbreviated, time: .shortened))
                                Text(details(entry)).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: selected[entry.id] == nil ? "circle" : "checkmark.circle.fill")
                        }
                    }
                }
                if model.has_more_activity_entries(since: nil) {
                    Button(tr("Charger la suite")) { Task { await model.load_next_activity_page() } }
                        .disabled(model.activities_is_loading)
                }
            }
        }
        .navigationTitle(tr("Choisir des activités"))
        .task { if !LaunchArguments.is_demo_mode { await model.ensure_activities_first_page() } }
    }

    private func details(_ entry: HistoryEntry) -> String {
        switch entry {
        case .session(let s):
            return Formatters.distance_string(meters: s.distanceMeters) + " · " + Formatters.duration_string(seconds: s.activeDuration)
        case .healthWorkout(let w):
            return Formatters.distance_string(meters: w.distanceMeters ?? 0) + " · " + Formatters.duration_string(seconds: w.duration)
        }
    }
}
