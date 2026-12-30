import SwiftUI
import MapKit
import Charts
import iWorkoutShared

/// Ce qu'il faut savoir d'un parcours avant de partir : relief, effort, vent, besoins et passages.
struct CourseInsights: View {
    let plan: CoursePlan
    let weather: WeatherSnapshot?
    /// Récupère les altitudes du modèle de terrain, à la demande.
    let addTerrain: () -> Void
    @Environment(PhoneAppModel.self) private var model
    @State private var profile: CourseProfile?
    @State private var meter: Double?

    var body: some View {
        let units = model.units
        Section {
            MetricRow(tr("Distance"), value: units.distance(plan.total))
            MetricRow(tr("Temps cible"), value: Formatters.duration_string(seconds: plan.duration))
            MetricRow(tr("Allure moyenne"), value: units.paceString(plan.duration * 1000 / plan.total))
            passages(units)
        } header: { Text(tr("Plan de course")) }
        if !plan.pins.isEmpty { relief(units) }
        effort(units)
        if let weather, let from = weather.windFromDegrees, let wind = CourseWind(plan, from: from) { windSection(wind, weather, units) }
    }

    // MARK: Relief

    @ViewBuilder private func relief(_ units: UnitText) -> some View {
        Section {
            if let profile {
                HStack {
                    figure(tr("D+"), units.height(profile.ascent), "arrow.up.right")
                    figure(tr("D−"), units.height(profile.descent), "arrow.down.right")
                    figure(tr("Pente max"), percent(profile.steepestClimb), "mountain.2")
                }
                ProfileChart(profile: profile, meter: $meter, units: units)
                VStack(spacing: 6) {
                    let shares = [(tr("Montée"), profile.uphillMeters, Color.orange), (tr("Plat"), profile.flatMeters, Color.secondary), (tr("Descente"), profile.downhillMeters, Color.cyan)]
                    GeometryReader { area in
                        HStack(spacing: 2) {
                            ForEach(shares, id: \.0) { item in
                                Capsule().fill(item.2.opacity(0.8)).frame(width: max(0, (area.size.width - 4) * item.1 / max(1, profile.total)))
                            }
                        }
                    }.frame(height: 8).accessibilityHidden(true)
                    ForEach(shares, id: \.0) { item in
                        LabeledContent { Text(units.distance(item.1)) } label: { Label(item.0, systemImage: "circle.fill").labelStyle(ShareLabel(tint: item.2)) }
                    }
                }.font(.subheadline)
                if profile.climbs.isEmpty {
                    Text(tr("Aucune montée d’au moins 15 m et 3 % sur ce parcours.")).font(.footnote).foregroundStyle(IWTheme.textSecondary)
                }
                ForEach(profile.climbs) { climb in
                    LabeledContent {
                        Text("+" + units.height(climb.gain)).monospacedDigit()
                    } label: {
                        Text(tr("Montée au km ") + units.number(climb.startMeters / 1000, 1))
                        Text(tr(grouped: "\(units.distance(climb.length)) à \(percent(climb.grade)), maximum \(percent(climb.steepest))"))
                    }
                }
                Text(plan.modeledTerrain == true
                     ? tr("Altitudes estimées par un modèle de terrain à mailles de 90 m : un pont, un tunnel ou une butte courte peuvent manquer.")
                     : tr("Altitudes du fichier ou du GPS, lissées sur une centaine de mètres."))
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary)
            } else {
                Text(tr("Ce tracé n’a pas d’altitude.")).foregroundStyle(IWTheme.textSecondary)
                Button(action: addTerrain) { Label(tr("Ajouter le relief"), systemImage: "mountain.2") }
                    .accessibilityIdentifier("course-terrain")
                Text(tr("Des positions du parcours sont envoyées à Open-Meteo pour lire l’altitude du terrain.")).font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }
        } header: { Text(tr("Relief")) }
        .task(id: plan.pins) {
            let source = plan
            profile = await Task.detached { CourseProfile(source) }.value
        }
    }

    private func figure(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) { Image(systemName: symbol); Text(title) }.font(.caption).foregroundStyle(IWTheme.textSecondary)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    // MARK: Effort et besoins

    @ViewBuilder private func effort(_ units: UnitText) -> some View {
        let needs = CourseNeeds(meters: plan.total, equivalentMeters: profile?.equivalentMeters, runs: model.statistics_sessions,
                                projections: model.digests.athlete?.projections ?? [])
        Section {
            if let profile, profile.equivalentMeters > plan.total * 1.005 {
                MetricRow(tr("Même effort sur plat"), value: units.distance(profile.equivalentMeters))
            }
            if let usual = needs.usualSeconds {
                MetricRow(tr("À ton rythme habituel"), value: Formatters.duration_string(seconds: usual))
            }
            if let race = needs.raceSeconds {
                MetricRow(tr("En course, d’après tes projections"), value: Formatters.duration_string(seconds: race))
                if plan.duration < race * 0.97 {
                    Label(tr("L’objectif est plus rapide que ta projection actuelle."), systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                }
            }
            if let kcal = needs.kilocalories {
                MetricRow(tr("Dépense active"), value: tr("environ \(units.number((kcal / 10).rounded() * 10)) kcal"))
            }
            if let water = CourseNeeds.water(seconds: plan.duration, temperature: weather?.temperatureCelsius) {
                MetricRow(tr("Eau pendant la course"), value: tr("\(units.number(water.lowerBound, 1)) à \(units.number(water.upperBound, 1)) L"))
            }
            if let carbs = CourseNeeds.carbohydrates(seconds: plan.duration) {
                MetricRow(tr("Glucides pendant la course"), value: tr("\(units.number(carbs.lowerBound)) à \(units.number(carbs.upperBound)) g"))
            }
            if needs.usualSeconds == nil, needs.raceSeconds == nil {
                Text(tr("Trois sorties d’au moins 2 km permettront d’estimer ton temps sur ce parcours.")).foregroundStyle(IWTheme.textSecondary)
            }
        } header: { Text(tr("Effort et besoins")) } footer: { Text(note(needs)) }
    }

    private func note(_ needs: CourseNeeds) -> String {
        var parts = [String]()
        if needs.usualSeconds != nil { parts.append(tr("Temps calculé sur l’allure médiane de tes \(needs.paceRuns) dernières sorties\(profile == nil ? "" : tr(", relief compris")).")) }
        if needs.kilocalories != nil { parts.append(tr("Dépense d’après tes \(needs.energyRuns) dernières sorties mesurées.")) }
        if plan.duration >= 45 * 60 { parts.append(tr("Eau et glucides : repères généraux pour les sports d’endurance, à ajuster à ta soif et à ce que tu supportes.")) }
        return parts.joined(separator: " ")
    }

    // MARK: Vent

    private func windSection(_ wind: CourseWind, _ weather: WeatherSnapshot, _ units: UnitText) -> some View {
        Section {
            ForEach([WindRelativeMath.Side.front, .back, .left, .right], id: \.self) { side in
                if let meters = wind.meters[side], meters >= 50 {
                    LabeledContent(side == .front ? tr("Vent de face") : side == .back ? tr("Vent de dos") : side == .left ? tr("Vent de gauche") : tr("Vent de droite"), value: units.distance(meters))
                }
            }
            if let stretch = wind.longestHeadwind, stretch.upperBound - stretch.lowerBound >= 200 {
                Text(tr(grouped: "Plus longue portion face au vent : du km \(units.number(stretch.lowerBound / 1000, 1)) au km \(units.number(stretch.upperBound / 1000, 1))."))
            }
            if (weather.windSpeedMs ?? 0) >= 3, wind.reversalHelps {
                Label(tr("Inverser le parcours te laisserait plus de vent de dos pour finir."), systemImage: "arrow.triangle.2.circlepath")
            }
        } header: { Text(tr("Vent sur le parcours")) } footer: {
            Text(tr("Direction prévue au départ, supposée stable. Les bâtiments et les arbres ne sont pas pris en compte."))
        }
    }

    // MARK: Passages

    private func passages(_ units: UnitText) -> some View {
        let step = units.imperial ? 1609.344 : 1000.0
        return DisclosureGroup(tr("Temps de passage")) {
            ForEach(1...max(1, Int(ceil(plan.total / step))), id: \.self) { index in
                let end = min(plan.total, Double(index) * step), start = Double(index - 1) * step
                let target = plan.time(at: end)
                if end > start {
                    LabeledContent(units.distance(end), value: Formatters.duration_string(seconds: target) + " · " + units.paceString((target - plan.time(at: start)) * 1000 / (end - start)))
                }
            }
        }
    }

    private func percent(_ grade: Double) -> String { Formatters.number_string(grade * 100, decimals: 1) + tr(" %") }
}

private struct ShareLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon.font(.system(size: 8)).foregroundStyle(tint); configuration.title }
    }
}

private struct ProfileChart: View {
    let profile: CourseProfile
    @Binding var meter: Double?
    let units: UnitText

    var body: some View {
        let step = max(1, profile.samples.count / 240)
        let shown = profile.samples.enumerated().filter { $0.offset % step == 0 || $0.offset == profile.samples.count - 1 }.map(\.element)
        let low = shown.map(\.altitude).min() ?? 0, high = shown.map(\.altitude).max() ?? 1
        let floor = low - max(5, (high - low) * 0.15), scale = units.imperial ? 1 / 0.3048 : 1
        VStack(alignment: .leading, spacing: 6) {
            Text(meter.map { "Km \(units.number($0 / 1000, 1)) · \(units.height(profile.altitude(at: $0)))" } ?? tr("De \(units.height(low)) à \(units.height(high))"))
                .font(.subheadline.weight(.medium)).monospacedDigit()
            Chart {
                ForEach(profile.climbs) { climb in
                    RectangleMark(xStart: .value(tr("Début"), units.length(climb.startMeters)), xEnd: .value(tr("Fin"), units.length(climb.endMeters)))
                        .foregroundStyle(.orange.opacity(0.16))
                }
                ForEach(shown, id: \.meters) { sample in
                    AreaMark(x: .value(tr("Distance"), units.length(sample.meters)), yStart: .value(tr("Base"), floor * scale), yEnd: .value(tr("Altitude"), sample.altitude * scale))
                        .foregroundStyle(LinearGradient(colors: [IWTheme.accent.opacity(0.45), IWTheme.accent.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value(tr("Distance"), units.length(sample.meters)), y: .value(tr("Altitude"), sample.altitude * scale))
                        .foregroundStyle(IWTheme.accent).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let meter { RuleMark(x: .value(tr("Repère"), units.length(meter))).foregroundStyle(.primary.opacity(0.6)) }
            }
            .chartYScale(domain: floor * scale...(high + max(3, (high - low) * 0.1)) * scale)
            .chartXScale(domain: 0...units.length(profile.total))
            .inspectChart(Binding(get: { meter.map(units.length) }, set: { meter = $0.map { $0 * (units.imperial ? 1609.344 : 1000) } }))
            .frame(height: 150)
            .accessibilityLabel(tr(grouped: "Profil altimétrique, dénivelé positif \(units.height(profile.ascent))"))
        }
    }
}

// MARK: - Boucles automatiques

/// Propose trois boucles qui suivent les chemins piétons de Plans, à partir d'une distance ou d'une durée.
struct LoopBuilder: View {
    struct Candidate: Identifiable {
        let id = UUID()
        let pins: [CoursePin]
        let meters: Double
        let profile: CourseProfile?
    }
    enum Terrain: String, CaseIterable { case any = "Indifférent", flat = "Le plus plat", hilly = "Le plus vallonné" }

    let start: CoursePin
    let choose: ([CoursePin]) -> Void
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var byDuration = false
    @State private var km: Double
    @State private var minutes = 45
    @State private var terrain = Terrain.any
    @State private var candidates: [Candidate] = []
    @State private var progress: Double?
    @State private var turn = 0.0
    @State private var problem: String?

    init(start: CoursePin, km: Double, choose: @escaping ([CoursePin]) -> Void) {
        self.start = start
        self.choose = choose
        _km = State(initialValue: min(40, max(1, km)))
    }

    private var pace: Double? { RunningMath.median(model.statistics_sessions.prefix(20).compactMap(\.avgPaceSecPerKm)) }
    private var target: Double {
        guard byDuration, let pace else { return km * 1000 }
        return Double(minutes) * 60 / pace * 1000
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    if pace != nil {
                        Picker(tr("Objectif"), selection: $byDuration) { Text(tr("Distance")).tag(false); Text(tr("Durée")).tag(true) }.pickerStyle(.segmented)
                    }
                    if byDuration {
                        Stepper(tr(grouped: "\(minutes) minutes"), value: $minutes, in: 10...240, step: 5)
                        if let pace { MetricRow(tr("À ton rythme habituel"), value: "\(model.units.distance(target)) · \(model.units.paceString(pace))") }
                    } else {
                        Stepper(model.units.distance(km * 1000), value: $km, in: 1...40, step: 0.5)
                    }
                    Picker(tr("Relief"), selection: $terrain) { ForEach(Terrain.allCases, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) } }
                    Button { Task { await search() } } label: {
                        if let progress { ProgressView(value: progress) { Text(tr("Recherche de boucles…")) } }
                        else { Label(candidates.isEmpty ? tr("Proposer des boucles") : tr("Proposer d’autres boucles"), systemImage: "arrow.triangle.capsulepath") }
                    }
                    .disabled(progress != nil).accessibilityIdentifier("find-loops")
                } footer: {
                    Text(tr(grouped: "Plans reçoit le départ et des étapes\(terrain == .any ? "" : tr(" ; Open-Meteo reçoit des positions du tracé pour lire le relief")). Le revêtement et l’éclairage ne sont pas connus : vérifie la boucle avant de partir."))
                }
                if let problem { Text(problem).foregroundStyle(IWTheme.textSecondary) }
                ForEach(candidates) { item in
                    Section {
                        Map(interactionModes: []) { MapPolyline(coordinates: item.pins.map(\.coordinate)).stroke(IWTheme.accent, lineWidth: 4) }
                            .frame(height: 170).listRowInsets(EdgeInsets()).allowsHitTesting(false)
                            .accessibilityLabel(tr(grouped: "Boucle de \(model.units.distance(item.meters))"))
                        LabeledContent(model.units.distance(item.meters), value: item.profile.map { tr("D+ ") + model.units.height($0.ascent) } ?? "")
                        Button(tr("Utiliser cette boucle")) { choose(item.pins); dismiss() }.accessibilityIdentifier("use-loop")
                    }
                }
            }
            .navigationTitle(tr("Boucle automatique")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { dismiss() } } }
        }
    }

    private func search() async {
        let wanted = target
        progress = 0
        problem = nil
        defer { progress = nil }
        var found: [Candidate] = []
        for index in 0..<3 {
            if let pins = await loop(wanted, heading: turn + Double(index) * 120) {
                let filled = terrain == .any ? nil : await TerrainService.elevated(pins)
                let path = filled ?? pins
                let plan = CoursePlan(title: "", pins: path, distance: 0, seconds: 1, strategy: .even)
                found.append(Candidate(pins: path, meters: LoopPlanner.length(path), profile: plan.flatMap(CourseProfile.init)))
            }
            progress = Double(index + 1) / 3
        }
        turn += 40
        switch terrain {
        case .any: found.sort { abs($0.meters - wanted) < abs($1.meters - wanted) }
        case .flat: found.sort { ($0.profile?.ascent ?? .infinity) < ($1.profile?.ascent ?? .infinity) }
        case .hilly: found.sort { ($0.profile?.ascent ?? -1) > ($1.profile?.ascent ?? -1) }
        }
        candidates = found
        if found.isEmpty { problem = tr("Plans n’a pas trouvé de boucle à pied depuis ce départ. Essaie une autre distance ou un autre point.") }
        else if terrain != .any, found.contains(where: { $0.profile == nil }) { problem = tr("Le relief n’a pas pu être lu pour toutes les boucles.") }
    }

    /// Deux essais : le premier mesure les détours des rues, le second corrige la taille.
    private func loop(_ meters: Double, heading: Double) async -> [CoursePin]? {
        var scale = 0.72, best: [CoursePin]?
        for _ in 0..<2 {
            guard let steps = LoopPlanner.waypoints(from: start, meters: meters, heading: heading, scale: scale),
                  let path = await WalkingRoute.path(steps) else { break }
            let clean = LoopPlanner.withoutSpurs(path), length = LoopPlanner.length(clean)
            guard length > 0 else { break }
            if best.map({ abs(LoopPlanner.length($0) - meters) > abs(length - meters) }) ?? true { best = clean }
            if abs(length - meters) < meters * 0.06 { break }
            scale = min(1.4, max(0.25, scale * meters / length))
        }
        return best
    }
}

/// Itinéraire piéton de Plans passant par des étapes.
enum WalkingRoute {
    @MainActor static func path(_ steps: [CoursePin]) async -> [CoursePin]? {
        var path = [CoursePin]()
        for (start, end) in zip(steps, steps.dropFirst()) {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: start.coordinate))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end.coordinate))
            request.transportType = .walking
            guard let route = try? await MKDirections(request: request).calculate().routes.first else { return nil }
            for step in route.steps {
                let polyline = step.polyline
                for i in 0..<polyline.pointCount {
                    let c = polyline.points()[i].coordinate
                    let cue = i == 0 && !step.instructions.isEmpty ? step.instructions : nil
                    let pin = CoursePin(c.latitude, c.longitude, cue: cue)
                    if let last = path.last, last.distance(to: pin) < 0.1 {
                        if let cue { path[path.count - 1].cue = cue }
                    } else { path.append(pin) }
                }
            }
        }
        return path.count > 1 ? path : nil
    }
}

// MARK: - Bibliothèque

/// Parcours et objectifs enregistrés : ouvrir, renommer, dupliquer, supprimer.
struct CourseLibraryPage: View {
    @Binding var library: [CoursePlan]
    let activeID: UUID?
    let open: (CoursePlan) -> Void
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var renamed: CoursePlan?
    @State private var name = ""
    @State private var condemned: CoursePlan?
    @State private var problem: String?

    var body: some View {
        ThemedList {
            if library.isEmpty { ContentUnavailableView(tr("Aucun parcours enregistré"), systemImage: "bookmark", description: Text(tr("Prépare un parcours, puis touche « Enregistrer dans mes parcours »."))) }
            ForEach(library) { course in
                Button { open(course); dismiss() } label: {
                    HStack(spacing: 12) {
                        Group {
                            if let shape = CourseSketch(course) { shape } else { Image(systemName: "stopwatch").font(.title2).foregroundStyle(IWTheme.accent) }
                        }
                        .frame(width: 54, height: 54).background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(course.title).font(.headline)
                            Text("\(model.units.distance(course.total)) · \(Formatters.duration_string(seconds: course.duration)) · \(tr(stored: course.strategy.rawValue))")
                                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                            if course.id == activeID { Label(tr("Partenaire actif"), systemImage: "figure.run").font(.caption).foregroundStyle(.green) }
                        }
                    }
                }
                .foregroundStyle(.primary).accessibilityIdentifier("course-item")
                .swipeActions(allowsFullSwipe: false) {
                    SwipeButton(tr("Supprimer"), "trash", .delete) { condemned = course }
                    SwipeButton(tr("Renommer"), "pencil", .edit) { name = course.title; renamed = course }
                }
                .contextMenu {
                    Button(tr("Renommer"), systemImage: "pencil") { name = course.title; renamed = course }
                    Button(tr("Dupliquer"), systemImage: "plus.square.on.square") { run { library.append(try CourseStorage.duplicate(course)) } }
                    Button(tr("Supprimer"), systemImage: "trash", role: .destructive) { condemned = course }
                }
            }
        }
        .navigationTitle(tr("Mes parcours")).navigationBarTitleDisplayMode(.inline)
        .alert(tr("Renommer"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
            TextField(tr("Nom"), text: $name)
            Button(tr("Annuler"), role: .cancel) {}
            Button(tr("Enregistrer")) {
                guard var course = renamed, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                course.title = name.trimmingCharacters(in: .whitespaces)
                run {
                    try CourseStorage.save(course)
                    if let index = library.firstIndex(where: { $0.id == course.id }) { library[index] = course }
                }
            }
        }
        .confirmationDialog(tr(grouped: "Supprimer définitivement « \(condemned?.title ?? "") » ?"), isPresented: Binding(get: { condemned != nil }, set: { if !$0 { condemned = nil } }),
                            titleVisibility: .visible, presenting: condemned) { course in
            Button(tr("Supprimer le parcours"), role: .destructive) { run { try CourseStorage.delete(course.id); library.removeAll { $0.id == course.id } } }
            Button(tr("Annuler"), role: .cancel) {}
        }
        .alert(tr("Parcours"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
    }

    private func run(_ work: () throws -> Void) { do { try work() } catch { problem = error.localizedDescription } }
}

/// Silhouette du tracé, sans fond de carte.
private struct CourseSketch: View {
    let points: [CGPoint]

    init?(_ course: CoursePlan) {
        let step = max(1, course.pins.count / 80)
        let pins = course.pins.enumerated().filter { $0.offset % step == 0 || $0.offset == course.pins.count - 1 }.map(\.element)
        guard pins.count > 1, let first = pins.first else { return nil }
        let scale = cos(first.latitude * .pi / 180)
        let raw = pins.map { CGPoint(x: $0.longitude * scale, y: -$0.latitude) }
        let left = raw.map(\.x).min()!, right = raw.map(\.x).max()!, top = raw.map(\.y).min()!, bottom = raw.map(\.y).max()!
        let size = max(right - left, bottom - top, 1e-7)
        points = raw.map { CGPoint(x: ($0.x - (left + right) / 2) / size + 0.5, y: ($0.y - (top + bottom) / 2) / size + 0.5) }
    }

    var body: some View {
        GeometryReader { area in
            Path { path in path.addLines(points.map { CGPoint(x: 7 + $0.x * (area.size.width - 14), y: 7 + $0.y * (area.size.height - 14)) }) }
                .stroke(IWTheme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }.accessibilityHidden(true)
    }
}
