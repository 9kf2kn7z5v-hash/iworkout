import SwiftUI
import MapKit
import Charts
import UniformTypeIdentifiers
import iWorkoutShared

struct RouteWorkshop: View {
    @Environment(PhoneAppModel.self) private var model
    var session: RunningSession? = nil
    @State private var draft = CourseDraft()
    @State private var camera: MapCameraPosition = .automatic
    @State private var library: [CoursePlan] = []
    @State private var active: CoursePlan?
    @State private var message: String?
    @State private var importing = false
    @State private var working = false
    @State private var initialized = false
    @State private var moveIndex: Int?
    @State private var weather: WeatherSnapshot?
    @State private var selectedDate = Date()
    @State private var matched: [RunningSession] = []
    @State private var locationSearch = ""
    @State private var download: URL?
    @State private var showReset = false
    @State private var buildingLoop = false

    var body: some View {
        ThemedForm {
            if let active {
                Section(tr("Partenaire actif")) {
                    Text(active.title).font(.headline)
                    LabeledContent(distance(active.total), value: duration(active.duration))
                    Button(tr("Désactiver sur iPhone et montre")) { activate(nil) }
                }
            }
            if !library.isEmpty {
                Section {
                    NavigationLink { CourseLibraryPage(library: $library, activeID: active?.id, open: load) } label: {
                        LabeledContent { Text("\(library.count)") } label: { Label(tr("Mes parcours et objectifs"), systemImage: "bookmark") }
                    }.accessibilityIdentifier("course-library")
                }
            }
            Section {
                TextField(tr("Nom du parcours ou de l’objectif"), text: $draft.title)
                courseMap
                    .frame(height: 265).listRowInsets(EdgeInsets())
                if let moveIndex {
                    Text(tr(grouped: "Touche la nouvelle position du point \(moveIndex + 1).")).foregroundStyle(IWTheme.textSecondary)
                } else {
                    Text(tr("Touche la carte pour ajouter une étape. Les traits directs ne tiennent pas compte des obstacles.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
                HStack {
                    TextField(tr("Ville, adresse ou lieu"), text: $locationSearch)
                        .submitLabel(.search).onSubmit { search() }
                    Button(tr("Localiser")) { search() }.disabled(locationSearch.isEmpty)
                }
                if !draft.waypoints.isEmpty {
                    waypointTools
                }
                Button { importing = true } label: { Label(tr("Importer GPX, FIT ou TCX"), systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("import-course")
                if !draft.path.isEmpty {
                    Button(tr("Effacer le tracé"), role: .destructive) { showReset = true }
                        .confirmationDialog(tr("Effacer le tracé en cours ?"), isPresented: $showReset) {
                            Button(tr("Effacer le brouillon"), role: .destructive) { replace([]) }
                        }
                }
            } header: { Text(tr("Parcours facultatif")) }
            CourseGoalEditor(draft: $draft)
            if let plan = draft.plan {
                CourseInsights(plan: plan, weather: weather) { Task { await addTerrain() } }
                if let first = plan.pins.first {
                    Section(tr("Conditions au départ")) {
                        DatePicker(tr("Départ"), selection: $selectedDate, in: Date.now.addingTimeInterval(-3600)...Date.now.addingTimeInterval(6 * 86400))
                        Button(tr("Consulter Open-Meteo")) {
                            Task {
                                let date = selectedDate
                                let observation = await ArchiveWeatherService.fetch_closest(latitude: first.latitude, longitude: first.longitude, referenceDate: date)
                                guard first == draft.path.first, date == selectedDate else { return }
                                if let observation, abs(observation.observedAt.timeIntervalSince(date)) <= 3600 {
                                    weather = observation
                                } else { weather = nil; message = tr("Prévision horaire indisponible pour ce départ.") }
                            }
                        }
                        if let weather {
                            Label("\(Formatters.number_string(weather.temperatureCelsius)) °C · \(weather.observedAt.text(date: .abbreviated, time: .shortened))", systemImage: weather.displaySymbol)
                            if let wind = weather.windSpeedMs { Text(tr(grouped: "Vent de \(Formatters.number_string(wind * 3.6, decimals: 0)) km/h")) }
                        }
                        Text(tr("Envoie le point de départ à Open-Meteo pour cette prévision.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
                    }.onChange(of: selectedDate) { weather = nil }
                }
                Section(tr("Utiliser ce plan")) {
                    Button { save(plan) } label: { Label(tr("Enregistrer dans mes parcours"), systemImage: "bookmark") }.accessibilityIdentifier("save-course")
                    Button { activate(plan) } label: { Label(tr("Activer le partenaire virtuel"), systemImage: "figure.run") }
                        .accessibilityIdentifier("activate-course")
                    Text(tr("Le plan actif est utilisé pour les courses iWorkout jusqu’à sa désactivation. Vérifie sa réception sur la montre avant de partir.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
                    if !plan.pins.isEmpty {
                        Button(tr("Rechercher mes passages sur ce parcours")) { findMatches(plan) }
                        ForEach(matched, id: \.id) { other in
                            NavigationLink { SessionDetailIOSView(session: other) } label: {
                                LabeledContent(other.startDate.text(date: .abbreviated, time: .omitted), value: duration(other.activeDuration))
                            }
                        }
                        Menu(tr("Préparer un export")) {
                            Button("GPX") { export(plan, type: "gpx") }
                            Button("TCX") { export(plan, type: "tcx") }
                            Button("FIT") { export(plan, type: "fit") }
                        }
                        if let download { ShareLink(item: download) { Label(tr(grouped: "Partager le fichier \(download.pathExtension.uppercased())"), systemImage: "square.and.arrow.up") } }
                    }
                }
            } else {
                Text(tr("Vérifie la distance et la durée. Pour utiliser un tracé, place au moins deux points distincts puis choisis une stratégie disponible.")).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(tr("Parcours et chrono")).navigationBarTitleDisplayMode(.inline)
        .disabled(working)
        .overlay { if working { ProgressView(tr("Préparation…")).padding().background(.regularMaterial, in: .rect(cornerRadius: 16)) } }
        .task {
            guard !initialized else { return }
            initialized = true
            let source = session
            let values = await Task.detached {
                (CourseStorage.library(), CourseStorage.active()?.plan, source.map(CoursePlan.trace) ?? [])
            }.value
            library = values.0
            active = values.1
            // Sans séance choisie, la carte s'ouvre sur le dernier lieu couru plutôt que sur le pays entier.
            if session == nil, draft.path.isEmpty, let place = model.digests.digests.lazy.compactMap({ $0.track?.coordinates.first }).first {
                camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), latitudinalMeters: 3000, longitudinalMeters: 3000))
            }
            if let session {
                draft.title = session.name ?? session.startDate.text(date: .abbreviated, time: .omitted)
                draft.km = max(0.1, session.distanceMeters / 1000)
                draft.seconds = max(1, session.activeDuration.rounded())
                if values.2.count > 1 {
                    replace(values.2)
                    draft.strategy = .past
                    if draft.plan == nil { draft.strategy = .even }
                }
            }
        }
        .onChange(of: draft) { download = nil }
        .sheet(isPresented: $buildingLoop) {
            if let start = draft.path.first {
                LoopBuilder(start: start, km: draft.km) { pins in
                    replace(pins)
                    draft.modeled = pins.allSatisfy { $0.elevation != nil }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            Task {
                working = true
                defer { working = false }
                let points = await Task.detached { () -> [CoursePin]? in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 16_000_000,
                          let data = try? Data(contentsOf: url) else { return nil }
                    if url.pathExtension.lowercased() == "fit" { return try? CourseFIT.read(data: data) }
                    return try? CourseFile.read(data: data)
                }.value
                guard let points else { message = tr("Choisis un GPX, FIT ou TCX de moins de 16 Mo avec un seul tracé continu."); return }
                replace(points)
                if points.allSatisfy({ $0.elapsed != nil }) { draft.strategy = .past; if draft.plan == nil { draft.strategy = .even } }
                draft.title = url.deletingPathExtension().lastPathComponent
            }
        }
        .alert(tr("Parcours et chrono"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var courseMap: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                if draft.path.count > 1 {
                    MapPolyline(coordinates: draft.path.map(\.coordinate)).stroke(IWTheme.accent, lineWidth: 4)
                }
                if let start = draft.path.first { Marker(tr("Départ"), coordinate: start.coordinate).tint(.green) }
                if draft.path.count > 1, let end = draft.path.last { Marker(tr("Arrivée"), coordinate: end.coordinate).tint(.orange) }
                ForEach(Array(draft.waypoints.indices.dropFirst().dropLast()), id: \.self) { i in
                    Marker("\(i + 1)", coordinate: draft.waypoints[i].coordinate)
                }
            }
            .onTapGesture { location in
                guard let value = proxy.convert(location, from: .local), !working else { return }
                add(CoursePin(value.latitude, value.longitude))
            }
        }
    }

    @ViewBuilder private var waypointTools: some View {
        DisclosureGroup(draft.waypoints.count == 1 ? tr("1 étape") : tr("\(draft.waypoints.count) étapes")) {
            ForEach(draft.waypoints.indices, id: \.self) { index in
                HStack {
                    Text(tr(grouped: "Point \(index + 1)"))
                    Spacer()
                    Button(tr("Déplacer")) { moveIndex = index }
                    Button(tr("Supprimer"), systemImage: "trash", role: .destructive) {
                        var steps = draft.waypoints
                        steps.remove(at: index)
                        replace(steps, editable: true)
                    }.labelStyle(.iconOnly)
                }.buttonStyle(.borderless)
            }
        }
        if draft.path.count > 1 {
            Button(tr("Inverser le parcours")) { rework(draft.path.reversed().map { CoursePin($0.latitude,$0.longitude,elevation: $0.elevation) }) }
            if draft.path.first != draft.path.last {
                Button(tr("Aller-retour")) {
                    let points = draft.path.map { CoursePin($0.latitude,$0.longitude,elevation: $0.elevation) }
                    rework(points + points.dropLast().reversed())
                }
                Button(tr("Fermer la boucle")) { rework(draft.path + draft.path.prefix(1)) }
            }
        } else {
            Button { buildingLoop = true } label: { Label(tr("Proposer une boucle depuis ce départ"), systemImage: "arrow.triangle.capsulepath") }
                .accessibilityIdentifier("build-loop")
        }
        if (2...20).contains(draft.waypoints.count) {
            Button(tr("Calculer l’itinéraire à pied avec Plans")) { Task { await route() } }
            Text(tr("Plans reçoit les étapes. La distance réelle peut différer de l’objectif.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func add(_ point: CoursePin) {
        if let moveIndex, draft.waypoints.indices.contains(moveIndex) {
            var steps = draft.waypoints
            steps[moveIndex] = point
            replace(steps, editable: true)
        } else if draft.path.count > draft.waypoints.count {
            replace(draft.path + [point])
        } else {
            replace(draft.waypoints + [point], editable: true)
        }
    }
    private func replace(_ pins: [CoursePin], editable: Bool = false) {
        draft.path = pins
        draft.modeled = false
        draft.waypoints = editable || pins.count < 3 ? pins : [pins[0], pins[pins.count-1]]
        draft.strategy = .even
        moveIndex = nil
        // Pendant la pose des étapes, la carte reste où l'utilisateur l'a cadrée.
        if !editable { camera = .automatic }
        weather = nil
        matched = []
    }
    /// Même tracé réarrangé : l'origine des altitudes ne change pas.
    private func rework(_ pins: [CoursePin]) {
        let modeled = draft.modeled
        replace(pins)
        draft.modeled = modeled
    }
    private func search() {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = locationSearch
        Task {
            working = true
            defer { working = false }
            guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { message = tr("Lieu introuvable."); return }
            camera = .region(MKCoordinateRegion(center: item.placemark.coordinate, latitudinalMeters: 2500, longitudinalMeters: 2500))
        }
    }
    private func route() async {
        working = true
        defer { working = false }
        let steps = draft.waypoints
        guard let path = await WalkingRoute.path(steps) else {
            message = tr("Plans n’a pas trouvé de chemin à pied. Le tracé précédent est conservé."); return
        }
        replace(path)
        draft.waypoints = steps
    }
    private func addTerrain() async {
        working = true
        defer { working = false }
        let path = draft.path
        guard let filled = await TerrainService.elevated(path) else {
            message = tr("Relief indisponible pour le moment. Vérifie la connexion puis réessaie."); return
        }
        guard draft.path == path else { return }
        draft.path = filled
        draft.modeled = true
    }
    private func save(_ plan: CoursePlan) {
        do { try CourseStorage.save(plan); library.append(plan); message = tr("Enregistré dans Mes parcours et objectifs.") }
        catch { message = error.localizedDescription }
    }
    private func activate(_ plan: CoursePlan?) {
        do {
            let queued = try model.selectCourse(plan)
            active = plan
            message = queued ? tr("Choix enregistré. Transfert en attente sur l’Apple Watch.") : tr("Choix enregistré sur iPhone. Montre indisponible, active à nouveau le plan lorsqu’elle est connectée.")
        } catch { message = error.localizedDescription }
    }
    private func load(_ plan: CoursePlan) {
        replace(plan.pins)
        draft.modeled = plan.modeledTerrain == true
        draft.title = plan.title
        draft.km = plan.total / 1000
        draft.seconds = plan.duration
        draft.strategy = plan.strategy
        if plan.strategy == .custom {
            draft.splits = (0..<Int(ceil(plan.total / 1000))).map { i in
                let start = Double(i) * 1000, end = min(start + 1000, plan.total)
                return (plan.time(at: end) - plan.time(at: start)) * 1000 / (end - start)
            }
        }
    }
    private func findMatches(_ plan: CoursePlan) {
        let history = model.digests.runs.filter { $0.id != session?.id }
        Task {
            working = true
            defer { working = false }
            let found = await Task.detached(priority: .userInitiated) {
                history.filter { run in
                    let pins = (run.track?.coordinates ?? []).map { CoursePin($0.latitude, $0.longitude) }
                    guard pins.count > 1, let other = CoursePlan(title: "", pins: pins, distance: 0, seconds: run.activeSeconds, strategy: .even) else { return false }
                    return plan.matches(other)
                }.map(\.id)
            }.value
            let ids = Set(found)
            matched = model.statistics_sessions.filter { ids.contains($0.id) }.sorted { $0.activeDuration < $1.activeDuration }
            if matched.isEmpty { message = tr("Aucun autre passage similaire parmi les parcours enregistrés localement.") }
        }
    }
    private func export(_ plan: CoursePlan, type: String) {
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + type)
            let raw: Data
            if type == "fit" { raw = try CourseFIT.write(plan) }
            else { raw = Data((type == "gpx" ? CourseFile.gpx(plan.pins) : CourseFile.tcx(plan)).utf8) }
            try raw.write(to: url, options: [.atomic, .completeFileProtection])
            download = url
        } catch { message = error.localizedDescription }
    }
}

private func duration(_ t: Double) -> String { Formatters.duration_string(seconds: t) }
private func distance(_ meters: Double) -> String { Formatters.distance_string(meters: meters) }

private struct CourseDraft: Equatable {
    var title = tr("Ma prochaine course")
    var path: [CoursePin] = []
    var waypoints: [CoursePin] = []
    var strategy: CoursePlan.Strategy = .even
    var km = 10.0
    var seconds = 3000.0
    var splits = [Double]()
    /// Altitudes lues sur un modèle de terrain.
    var modeled = false
    var plan: CoursePlan? {
        var plan = CoursePlan(title: title.isEmpty ? tr("Ma course") : title, pins: path, distance: km*1000,
                   seconds: seconds, strategy: strategy, splits: splits)
        if modeled { plan?.modeledTerrain = true }
        return plan
    }
}

private struct CourseGoalEditor: View {
    @Binding var draft: CourseDraft
    @Environment(PhoneAppModel.self) private var model
    private var length: Double {
        if draft.path.count <= 1 { return 1000 * draft.km }
        return zip(draft.path,draft.path.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
    }
    private func component(_ unit: Int, limit: Int) -> Binding<Int> {
        Binding(get: { Int(draft.seconds) / unit % limit }, set: { value in
            let previous = Int(draft.seconds) / unit % limit
            draft.seconds = max(0, draft.seconds + Double((value - previous) * unit))
        })
    }
    var body: some View {
        Section(tr("Objectif chronométrique")) {
            if draft.path.count <= 1 {
                HStack {
                    Text(tr("Distance (km)"))
                    Spacer()
                    TextField("km", value: $draft.km, format: .number.locale(.app).precision(.fractionLength(0...4)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Menu(tr("Objectifs rapides")) {
                    ForEach([5.0,10,15,21.0975,42.195], id: \.self) { km in
                        Button(distance(1000 * km)) { draft.km = km }
                    }
                }
            }
            Picker(tr("Stratégie"), selection: $draft.strategy) {
                ForEach(CoursePlan.Strategy.allCases.filter { strategy in
                    switch strategy {
                    case .grade: draft.path.count > 1 && draft.path.allSatisfy { $0.elevation != nil }
                    case .past: draft.path.count > 1 && draft.path.allSatisfy { $0.elapsed != nil }
                    default: true
                    }
                }, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) }
            }
            if draft.strategy == .custom {
                if length > 0 && length <= 1_000_000 {
                    Button(tr("Initialiser les allures par kilomètre")) {
                        draft.splits = Array(repeating: min(1200,max(90,draft.seconds * 1000 / length)), count: Int(ceil(length / 1000)))
                    }
                    ForEach(draft.splits.indices, id: \.self) { i in
                        Stepper("Km \(i+1) · " + Formatters.pace_string(sec_per_km: draft.splits[i]),
                                value: $draft.splits[i], in: 90...1200, step: 5)
                    }
                }
            } else if draft.strategy != .past {
                HStack {
                    unitPicker("h",3600,168)
                    unitPicker("min",60,60)
                    unitPicker("s",1,60)
                }
                if length > 0 && length <= 1_000_000, let pace = RunningMath.median(model.statistics_sessions.prefix(12).compactMap(\.avgPaceSecPerKm)) {
                    Button(tr("Appliquer mon allure médiane · ") + Formatters.pace_string(sec_per_km: pace)) {
                        draft.seconds = min(604799, (length * pace / 1000).rounded())
                    }
                }
                if let race = CourseNeeds(meters: length, equivalentMeters: nil, runs: [], projections: model.digests.athlete?.projections ?? []).raceSeconds {
                    Button(tr("Viser ma projection · ") + duration(race)) { draft.seconds = race.rounded() }
                }
                if draft.strategy == .grade {
                    Text(tr("Répartition indicative du chrono selon la pente locale, de −15 % à +60 % du poids de chaque mètre.")).font(.caption)
                }
                if draft.strategy == .faster || draft.strategy == .slower {
                    Text(tr("L’allure évolue de 5 % de part et d’autre de la moyenne.")).font(.caption)
                }
            } else {
                Text(tr("Le partenaire reprend les temps de passage GPS de cette séance, hors pauses enregistrées.")).font(.caption)
            }
        }
    }
    private func unitPicker(_ title: String, _ unit: Int, _ count: Int) -> some View {
        Picker(title, selection: component(unit, limit: count)) {
            ForEach(0..<count, id: \.self) { Text("\($0) " + title).tag($0) }
        }.pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity)
    }
}
