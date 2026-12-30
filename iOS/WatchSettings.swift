import SwiftUI
import iWorkoutShared

/// Réglages › Apple Watch : les écrans de chaque exercice et les séances guidées.
struct WatchSettingsView: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedForm {
            Section {
                ForEach(WorkoutSport.allCases, id: \.self) { sport in
                    NavigationLink { WatchScreensView(sport: sport) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sport.title)
                                Text(summary(sport)).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            }
                        } icon: { Image(systemName: sport.symbol) }
                    }
                    .accessibilityIdentifier("watch-sport-" + sport.rawValue)
                }
            } header: {
                Text(tr("Écrans pendant l’exercice"))
            } footer: {
                Text(tr("Choisis les écrans, leur ordre et leurs données. Les changements partent vers la montre dès qu’elle est à portée, même pendant une séance."))
            }
            Section {
                Toggle(tr("Annonces vocales"), isOn: guided(\.guidedVoice, default: false))
                Toggle(tr("Alerte hors de la cible"), isOn: guided(\.guidedAlerts, default: true))
            } header: {
                Text(tr("Séances guidées"))
            } footer: {
                Text(tr("La montre vibre à chaque changement d’étape. La voix passe par tes écouteurs ou par le haut-parleur de la montre."))
            }
        }
        .navigationTitle("Apple Watch").navigationBarTitleDisplayMode(.inline)
    }

    private func summary(_ sport: WorkoutSport) -> String {
        let layouts = model.settings.watchLayouts ?? WatchLayouts()
        return Plural.text(layouts.shown(for: sport).count, "écran") + (layouts.isCustom(sport) ? tr(" · personnalisé") : tr(" · affichage d’origine"))
    }

    private func guided(_ key: WritableKeyPath<AppSettings, Bool?>, default value: Bool) -> Binding<Bool> {
        Binding(get: { model.settings[keyPath: key] ?? value }, set: { on in
            var settings = model.settings
            settings[keyPath: key] = on
            model.save_settings(settings)
        })
    }
}

extension PhoneAppModel {
    /// Écrans d'un sport, enregistrés et envoyés à la montre à chaque changement.
    func watch_screens(_ sport: WorkoutSport) -> [WatchScreen] { (settings.watchLayouts ?? WatchLayouts())[sport] }

    /// `nil` rétablit l'affichage d'origine.
    func save_watch_screens(_ screens: [WatchScreen]?, for sport: WorkoutSport) {
        var changed = settings, layouts = settings.watchLayouts ?? WatchLayouts()
        if let screens { layouts[sport] = screens } else { layouts.reset(sport) }
        guard layouts != settings.watchLayouts else { return }
        changed.watchLayouts = layouts
        save_settings(changed)
    }
}

/// Liste des écrans d'un sport : montrer, masquer, déplacer, ajouter.
private struct WatchScreensView: View {
    @Environment(PhoneAppModel.self) private var model
    let sport: WorkoutSport
    @State private var confirmsReset = false
    /// Écran tout juste ajouté, ouvert aussitôt.
    @State private var added: String?

    private var screens: [WatchScreen] { model.watch_screens(sport) }

    var body: some View {
        ThemedForm {
            Section {
                ForEach(screens) { screen in row(screen).deleteDisabled(!isAdded(screen)) }
                    .onMove { from, to in edit { $0.move(fromOffsets: from, toOffset: to) } }
                    .onDelete { offsets in edit { $0.remove(atOffsets: offsets) } }
            } footer: {
                Text(tr("Le premier écran coché s’affiche au départ. Touche « Modifier », ou garde le doigt sur une ligne, pour changer l’ordre.")
                     + (sport.isRun ? tr(" Le partenaire virtuel n’apparaît qu’avec un parcours actif. Une séance guidée ajoute sa page en premier.") : sport == .strength ? tr(" Les séries se notent sur l’écran « Séries » : masqué, la séance ne garde que sa durée et ton cœur.") : ""))
            }
            Section {
                Button { add() } label: { Label(tr("Ajouter un écran de mesures"), systemImage: "plus") }
                    .disabled(screens.count >= WatchLayouts.maximum).accessibilityIdentifier("watch-add")
                Button(tr("Rétablir l’affichage d’origine"), systemImage: "arrow.counterclockwise", role: .destructive) { confirmsReset = true }
                    .disabled(!(model.settings.watchLayouts?.isCustom(sport) ?? false)).accessibilityIdentifier("watch-reset")
            }
        }
        .navigationTitle(sport.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .navigationDestination(item: $added) { WatchScreenEditor(sport: sport, id: $0) }
        .confirmationDialog(tr("Rétablir l’affichage d’origine ?"), isPresented: $confirmsReset, titleVisibility: .visible) {
            Button(tr("Rétablir"), role: .destructive) { model.save_watch_screens(nil, for: sport) }
            Button(tr("Annuler"), role: .cancel) {}
        } message: { Text(tr(grouped: "Tes choix pour « \(sport.title) » seront perdus.")) }
    }

    private func row(_ screen: WatchScreen) -> some View {
        // Le dernier écran montré ne peut pas être masqué.
        let locked = screen.isShown && screens.filter(\.isShown).count == 1
        return HStack(spacing: 12) {
            Button { edit { list in if let index = list.firstIndex(where: { $0.id == screen.id }) { list[index].isShown.toggle() } } } label: {
                Image(systemName: screen.isShown ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(screen.isShown ? IWTheme.accent : IWTheme.textSecondary).frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).disabled(locked)
            .accessibilityLabel(screen.title).accessibilityValue(screen.isShown ? tr("Affiché") : tr("Masqué")).accessibilityIdentifier("watch-show-" + screen.id)
            NavigationLink { WatchScreenEditor(sport: sport, id: screen.id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: screen.kind.symbol).foregroundStyle(IWTheme.textPrimary).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(screen.title).foregroundStyle(IWTheme.textPrimary)
                        if !screen.metrics.isEmpty {
                            Text(screen.metrics.map(\.title).joined(separator: ", ")).font(.caption).foregroundStyle(IWTheme.textSecondary).lineLimit(2)
                        }
                    }
                }
                .opacity(screen.isShown ? 1 : 0.55)
            }
            .accessibilityIdentifier("watch-screen-" + screen.id)
        }
    }

    private func isAdded(_ screen: WatchScreen) -> Bool { !WatchLayouts.standard(for: sport).contains { $0.id == screen.id } }

    private func edit(_ change: (inout [WatchScreen]) -> Void) {
        var list = screens
        change(&list)
        model.save_watch_screens(list, for: sport)
    }

    private func add() {
        let used = Set(screens.filter(\.isShown).flatMap(\.metrics)), free = WatchMetric.available(for: sport).filter { !used.contains($0) }
        let id = UUID().uuidString
        edit { $0.append(.init(id: id, kind: .metrics, name: "Mesures \($0.filter { $0.kind == .metrics }.count + 1)",
                               metrics: [.elapsed] + free.filter { $0 != .elapsed }.prefix(2))) }
        added = id
    }
}

/// Données d'un écran, avec un aperçu de la montre.
private struct WatchScreenEditor: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sport: WorkoutSport
    let id: String
    @State private var name = ""

    private var screen: WatchScreen? { model.watch_screens(sport).first { $0.id == id } }

    var body: some View {
        ThemedForm {
            if let screen {
                Section {
                    Group {
                        if screen.kind == .sets || screen.kind == .strength { WatchStrengthPreview(screen: screen, zones: model.settings.heartRateZones) }
                        else { WatchScreenPreview(screen: screen, sport: sport, zones: model.settings.heartRateZones) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
                Section {
                    Toggle(tr("Afficher cet écran"), isOn: Binding(get: { screen.isShown }, set: { on in edit { $0.isShown = on } }))
                        .disabled(screen.isShown && model.watch_screens(sport).filter(\.isShown).count == 1)
                    if screen.kind == .metrics {
                        TextField(tr("Nom de l’écran"), text: $name).submitLabel(.done).onSubmit(rename).accessibilityIdentifier("watch-name")
                    }
                }
                if screen.kind.capacity > 0 { metrics(screen) } else {
                    Section { Text(explanation(screen.kind)).font(.subheadline).foregroundStyle(IWTheme.textSecondary) }
                }
                if !screen.kind.parts.isEmpty {
                    Section {
                        ForEach(screen.kind.parts) { part in
                            Toggle(part.title, isOn: Binding(get: { screen.shows(part) }, set: { on in edit { $0.show(part, on) } }))
                                .accessibilityIdentifier("watch-part-" + part.rawValue)
                        }
                    } header: { Text(tr("Dessins")) }
                }
                if screen.kind == .metrics, sport.isOutdoor {
                    Section {
                        Picker(tr("Boussole"), selection: Binding(get: { screen.compass }, set: { style in edit { $0.compass = style } })) {
                            ForEach(WatchCompassStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).accessibilityIdentifier("watch-compass")
                    } header: { Text(tr("Mini boussole")) } footer: {
                        Text(tr("Le repère blanc, en haut, est ta direction de course ; N indique le nord. « Vent » ajoute sa vitesse et le côté d’où il vient : orange de face, vert de dos, bleu de côté."))
                    }
                }
            } else { ContentUnavailableView(tr("Cet écran n’existe plus"), systemImage: "applewatch.slash") }
        }
        .navigationTitle(screen?.title ?? tr("Écran")).navigationBarTitleDisplayMode(.inline)
        .toolbar { if (screen?.metrics.count ?? 0) > 1 { EditButton() } }
        .onAppear { name = tr(stored: screen?.name ?? "") }
        .onDisappear(perform: rename)
    }

    private func metrics(_ screen: WatchScreen) -> some View {
        let free = WatchMetric.available(for: sport).filter { screen.kind.accepts($0, for: sport) && !screen.metrics.contains($0) }
        return Section {
            ForEach(Array(screen.metrics.enumerated()), id: \.element) { index, metric in
                Menu {
                    choices(free) { new in edit { if $0.metrics.indices.contains(index) { $0.metrics[index] = new } } }
                } label: {
                    HStack {
                        Label { Text(metric.title).foregroundStyle(IWTheme.textPrimary) } icon: { Image(systemName: metric.symbol).foregroundStyle(IWTheme.accent) }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(IWTheme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("watch-metric-\(index)").accessibilityHint(tr("Remplace cette donnée"))
                .deleteDisabled(screen.metrics.count == 1 && screen.kind != .sets)
            }
            .onMove { from, to in edit { $0.metrics.move(fromOffsets: from, toOffset: to) } }
            .onDelete { offsets in edit { $0.metrics.remove(atOffsets: offsets) } }
            if screen.metrics.count < screen.kind.capacity {
                Menu {
                    choices(free) { new in edit { $0.metrics.append(new) } }
                } label: { Label(tr("Ajouter une donnée"), systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                .accessibilityIdentifier("watch-metric-add")
            }
        } header: {
            Text(tr(grouped: "Données · \(screen.metrics.count) sur \(screen.kind.capacity)"))
        } footer: {
            Text(tr("Touche une donnée pour la remplacer. Fais-la glisser vers la gauche pour la retirer.")
                 + (screen.kind == .sets ? tr(" La première se place à côté du muscle, les autres dessous.") : screen.kind == .strength ? tr(" La première s’affiche en grand.") : ""))
        }
    }

    private func choices(_ free: [WatchMetric], _ pick: @escaping (WatchMetric) -> Void) -> some View {
        ForEach(free) { metric in Button { pick(metric) } label: { Label(metric.title, systemImage: metric.symbol) } }
    }

    private func explanation(_ kind: WatchScreen.Kind) -> String {
        switch kind {
        case .rings: tr("Tes anneaux Bouger, M’entraîner et Me lever du jour. Cet écran a une composition fixe.")
        case .compass: tr("Grande boussole avec le cap, les rafales de vent, la température et l’altitude. Cet écran a une composition fixe.")
        case .partner: tr("Ton avance ou ton retard sur l’objectif. Cet écran n’apparaît que si un parcours est actif sur la montre.")
        case .map: tr("Ton tracé et le chemin du retour. Deux touchers sur n’importe quel écran ouvrent aussi la carte des rues.")
        case .metrics, .sets, .strength, .zones, .elevation, .power: ""
        }
    }

    private func rename() {
        guard let screen, screen.kind == .metrics, name != tr(stored: screen.name ?? "") else { return }
        edit { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func edit(_ change: (inout WatchScreen) -> Void) {
        var list = model.watch_screens(sport)
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        model.save_watch_screens(list, for: sport)
    }
}

/// Aperçu de l'écran de la montre, avec des valeurs d'exemple.
struct WatchScreenPreview: View {
    let screen: WatchScreen
    let sport: WorkoutSport
    /// Zones de l'utilisateur : la FC d'exemple tombe dans la sienne.
    let zones: HeartRateZones

    private static let heart = 157.0
    private var zone: Int { zones.zone_index(for_bpm: Self.heart) }
    /// Temps d'exemple, 20 min 3 s en tout. La zone en cours porte les 8 min 12 s affichées plus bas.
    private var zoneSeconds: [Int: Double] {
        let others = zones.zones.map(\.index).filter { $0 != zone }
        return Dictionary(uniqueKeysWithValues: zip(others, [48.0, 155, 320, 188])).merging([zone: 492]) { a, _ in a }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: sport.symbol).foregroundStyle(.green)
                Spacer()
                Text("10:09").foregroundStyle(.white)
            }
            .font(.system(size: 13, weight: .semibold))
            if screen.kind == .zones {
                HeartZonesStrip(zones: zones.zones, current: zone, heart: Self.heart, seconds: zoneSeconds, width: 146, blockHeight: 32)
            } else if screen.kind != .metrics, !showsChart {
                Image(systemName: screen.kind.symbol).font(.system(size: screen.metrics.isEmpty ? 60 : 36)).foregroundStyle(tint(screen.kind))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(screen.metrics) { metric in
                let (value, unit) = sample(metric)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    if metric == .rings {
                        HStack(spacing: 8) {
                            rings
                            VStack(alignment: .leading, spacing: 1) {
                                Text("412/600").foregroundStyle(.red)
                                Text("34/30").foregroundStyle(.green)
                                Text("7/12").foregroundStyle(.cyan)
                            }
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                    }
                    if metric == .heart { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(.red) }
                    Text(value).font(.system(size: 23, weight: .medium, design: .rounded)).foregroundStyle(color(metric)).fixedSize()
                    Text(unit).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(color(metric)).fixedSize()
                    if ![.heart, .moveRing, .rings].contains(metric), screen.compass == .hidden || !screen.metrics.prefix(2).contains(metric) {
                        Text(metric == .zoneTime ? tr("DANS LA\nZONE \(zone)") : metric == .pace ? tr("ALL. ACTU") : metric == .averagePace ? tr("ALL. MOY") : metric.title.uppercased()).font(.system(size: 8, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                            .lineLimit(2).minimumScaleFactor(0.7)
                    }
                    if metric == .heart, screen.kind != .zones {
                        Text("Z\(zone)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(.black)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(HeartZonesStrip.color(zone), in: Capsule())
                    }
                }
                .padding(.trailing, screen.compass != .hidden && screen.metrics.prefix(2).contains(metric) ? 60 : 0)
                .lineLimit(1).frame(maxHeight: showsChart ? nil : .infinity)
            }
            if showsChart { chart.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .overlay(alignment: .topTrailing) { if screen.compass != .hidden { compass.padding(.top, 20) } }
        .padding(16).frame(width: 178, height: 216)
        .background(.black, in: RoundedRectangle(cornerRadius: 40))
        .overlay(RoundedRectangle(cornerRadius: 40).strokeBorder(Color(white: 0.35), lineWidth: 5))
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr(grouped: "Aperçu de l’écran « \(screen.title) »"))
        .accessibilityValue(((screen.kind == .zones ? [tr("Zone \(zone) en cours"), tr("Temps par zone")] : showsChart ? [tr("Graphique")] : []) + screen.metrics.map(\.title)).joined(separator: ", "))
        .accessibilityIdentifier("watch-preview")
    }

    private var showsChart: Bool { screen.kind == .elevation || screen.kind == .power }

    /// Vingt minutes d'exemple, jusqu'à l'heure affichée en haut de l'aperçu.
    private var chart: some View {
        let now = Calendar.current.date(bySettingHour: 10, minute: 9, second: 0, of: Date()) ?? Date(), climbs = screen.kind == .elevation
        let samples = (0...60).map { step in
            let x = Double(step) / 60
            return (now.addingTimeInterval((x - 1) * 1_200),
                    climbs ? 5 + 9 * pow(sin(x * 4.4), 2) + 2 * x : 241 + 16 * sin(x * 19) + 9 * sin(x * 47))
        }
        return RecentChart(samples, color: tint(screen.kind), span: climbs ? 10 : 40, unit: climbs ? tr("mètres") : tr("watts"), empty: "", now: now)
    }

    private var rings: some View {
        ZStack {
            ForEach(Array([(Color.red, 0.68), (.green, 1), (.cyan, 0.58)].enumerated()), id: \.offset) { index, ring in
                let side = 58 - CGFloat(index) * 17
                Circle().stroke(ring.0.opacity(0.25), lineWidth: 7).frame(width: side, height: side)
                Circle().trim(from: 0, to: ring.1).rotation(.degrees(-90)).stroke(ring.0, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .frame(width: side, height: side)
            }
        }
        .frame(width: 65, height: 65)
    }

    private var compass: some View {
        ZStack {
            Circle().fill(Color(white: 0.16))
            Circle().strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 4, dash: [1.5, 12]))
            Text("N").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(.orange).offset(x: -17, y: 12)
            if screen.compass == .wind {
                Circle().trim(from: 0, to: 0.16).rotation(.degrees(-65)).stroke(.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round)).padding(2)
            }
            VStack(spacing: -2) {
                Text(screen.compass == .wind ? "23" : "NE").font(.system(size: 17, weight: .bold, design: .rounded))
                Text(screen.compass == .wind ? tr("RAFALES") : "48°").font(.system(size: 7, weight: .bold, design: .rounded)).opacity(0.75)
            }
            .foregroundStyle(.white)
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 7)).foregroundStyle(.white).offset(y: -26)
        }
        .frame(width: 56, height: 56)
    }

    private func tint(_ kind: WatchScreen.Kind) -> Color {
        switch kind {
        case .zones, .rings: .red
        case .elevation: .green
        case .power: .purple
        case .compass: .orange
        case .metrics, .sets, .strength, .partner, .map: .mint
        }
    }

    private func color(_ metric: WatchMetric) -> Color {
        switch metric {
        case .elapsed: .yellow
        case .sets: .green
        case .zoneTime: HeartZonesStrip.color(zone)
        case .kilometer, .climb: .green
        case .power: Color(red: 0.73, green: 0.55, blue: 1)
        case .moveRing: Color(red: 0.98, green: 0.15, blue: 0.36)
        case .cadence, .wind: .cyan
        default: .white
        }
    }

    private func sample(_ metric: WatchMetric) -> (String, String) { Self.sample(metric) }

    /// Valeur et unité d'exemple.
    static func sample(_ metric: WatchMetric) -> (String, String) {
        switch metric {
        case .elapsed: ("20:03", "")
        case .distance: ("4,20", "KM")
        case .pace: ("4'40\"", "/KM")
        case .averagePace: ("4'46\"", "/KM")
        case .lastKilometer: ("4'43\"", "/KM")
        case .kilometer: ("5", "")
        case .speed: ("12,9", "KM/H")
        case .averageSpeed: ("12,6", "KM/H")
        case .heart: ("157", "BPM")
        case .averageHeart: ("150", "BPM")
        case .zoneTime: ("8:12", "")
        case .power: ("246", "W")
        case .averagePower: ("241", "W")
        case .cadence: ("173", tr("PPM"))
        case .stride: ("1,21", "M")
        case .contact: ("238", "MS")
        case .oscillation: ("8,4", "CM")
        case .calories: ("260", "")
        case .moveRing: ("412/600", "(68 %)")
        case .rings: ("", "")
        case .climb: ("12", "M")
        case .altitude: ("11", "M")
        case .wind: ("14", "KM/H")
        case .temperature: ("12°", "")
        case .sets: ("4", "")
        case .reps: ("38", "")
        case .volume: ("1 860", "KG")
        }
    }
}
