import SwiftUI
import WatchKit
import HealthKit
import iWorkoutShared

/// Séance en cours, organisée comme l'app Exercice d'Apple : commandes à gauche,
/// mesures au centre (balayage vertical ou couronne), musique à droite.
struct LiveWorkoutView: View {
    @Environment(WorkoutEngine.self) private var engine

    private enum Panel: String { case controls, metrics, music }
    /// Page de la séance guidée, ajoutée devant les écrans choisis.
    private static let guide = "guide"
    private enum Confirmation: String, Identifiable {
        case end, discard
        var id: String { rawValue }
    }

    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var panel: Panel = .metrics
    /// Identifiant de l'écran affiché ; vide : le premier.
    @State private var page = ""
    @State private var showsMap = false
    @State private var confirmation: Confirmation?
    @State private var options: WorkoutOptionsSheet?
    @State private var notice: WorkoutNotice?
    @State private var lastSplit: SessionSplit?
    @State private var course: CoursePlan?
    @State private var partner: CoursePlan.Progress?
    @State private var partnerLog = PartnerLog()
    @State private var courseProfile: CourseProfile?
    @State private var offCourse = false
    @State private var lastCue: String?
    @State private var rings = ActivitySummaryReader()

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--watch-preview-panel"), index + 1 < args.count {
            _panel = State(initialValue: Panel(rawValue: args[index + 1]) ?? .metrics)
            _page = State(initialValue: args[index + 1])
            _showsMap = State(initialValue: args[index + 1] == "guidemap")
        }
        #endif
    }

    private var live: LiveMetrics { engine.liveMetrics }
    private var session: RunningSession? { engine.currentSession }
    private var failure: String? {
        if case .error(let message) = engine.state { return message }
        return nil
    }
    private var terminal: Bool { failure != nil || engine.state == .completed || engine.state == .interrupted }

    var body: some View {
        Group {
            if terminal {
                WorkoutFinishView(session: engine.lastCompletedSession, failure: failure, climb: live.elevationGainMeters, sport: engine.sport) { engine.reset() }
            } else if showsMap, !engine.isIndoor {
                // À la place des pages, pas par-dessus : la couronne n'agit alors que sur le zoom.
                GuideMap(last: live.lastPosition, course: course) { toggle_map() }
            } else {
                TabView(selection: $panel) {
                    controls.tag(Panel.controls)
                    pages.tag(Panel.metrics)
                    NowPlayingView().tag(Panel.music)
                }
                .tabViewStyle(.page(indexDisplayMode: panel == .metrics ? .never : .automatic))
                .overlay { if dimmed, panel == .metrics, SessionAlert.largeDimmed.isOn { DimmedMetrics().ignoresSafeArea(edges: .bottom) } }
            }
        }
        .overlay(alignment: .bottom) {
            if let notice, !terminal { NoticeBanner(notice: notice).onTapGesture { self.notice = nil }.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .task(id: engine.notice?.id) {
            guard let new = engine.notice else { return }
            withAnimation { notice = new }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            withAnimation { notice = nil }
        }
        .sheet(item: $options) { WorkoutOptionsView(sheet: $0, sport: engine.sport) }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--watch-preview") && page == "partner" {
                course = Self.previewCourse(session?.gpsPoints ?? [], meters: live.distanceMeters)
                updatePartner()
                return
            }
            #endif
            course = await Task.detached { CourseStorage.active()?.plan }.value
            updatePartner()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(ActiveCourse.key))) { _ in
            course = CourseStorage.active()?.plan
            updatePartner()
        }
        .task(id: course) {
            partnerLog = PartnerLog()
            let plan = course
            courseProfile = await Task.detached { plan.flatMap(CourseProfile.init) }.value
        }
        .task { await rings.follow() }
        .task(id: panel == .music && !dimmed) { if panel == .music, !dimmed { await follow_music() } }
        .onChange(of: engine.guided == nil, initial: true) { _, none in
            if !none { page = Self.guide } else if page == Self.guide { page = "" }
        }
        // Comme dans l'app Exercice : une pause ou une reprise ramène aux mesures.
        .background { WorkoutPulse(second: updatePartner, kilometer: update_last_split) { withAnimation { panel = .metrics } } }
        .confirmationDialog(confirmation == .discard ? tr("Abandonner la séance ?") : tr("Terminer la séance ?"),
                            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                            titleVisibility: .visible) {
            if confirmation == .discard {
                Button(tr("Abandonner"), role: .destructive) {
                    Task {
                        await engine.discard_session()
                        engine.reset()
                    }
                }
            } else {
                Button(tr("Terminer et enregistrer")) { Task { await engine.end_session() } }
            }
            Button(tr("Annuler"), role: .cancel) { confirmation = nil }
        } message: {
            Text(confirmation == .discard
                 ? tr("La séance ne sera pas enregistrée. Les mesures déjà présentes dans Santé restent disponibles.")
                 : tr("Les données disponibles seront enregistrées dans Santé."))
        }
    }

    // MARK: - Mesures

    /// Écrans choisis dans les réglages. Le partenaire attend un parcours actif.
    private var screens: [WatchScreen] {
        engine.screens(for: engine.sport).filter { $0.kind != .partner || (course != nil && partner != nil) }
    }

    /// Un écran retiré pendant la séance laisse la place au premier.
    private func selection(_ screens: [WatchScreen]) -> Binding<String> {
        let ids = (engine.guided == nil ? [] : [Self.guide]) + screens.map(\.id)
        return Binding(get: { ids.contains(page) ? page : ids.first ?? "" }, set: { page = $0 })
    }

    @ViewBuilder private func content(_ screen: WatchScreen, compass: String?, zones: String?) -> some View {
        let openZones = zones.map { id in { withAnimation { page = id } } }
        switch screen.kind {
        case .metrics: metrics { MetricsPage(screen: screen, last: lastSplit, openCompass: compass.map { id in { withAnimation { page = id } } }, openZones: openZones) }
        case .sets: metrics { StrengthSetsPage(screen: screen) }
        case .strength: metrics { StrengthPage(screen: screen, reader: rings, openZones: openZones) }
        case .zones: metrics { HeartZonesPage(metrics: screen.metrics, last: lastSplit) }
        case .rings: metrics { ActivityRingsPage(reader: rings) }
        case .elevation: metrics { ElevationPage(metrics: screen.metrics, last: lastSplit) }
        case .power: metrics { PowerPage(metrics: screen.metrics, last: lastSplit) }
        case .compass: WorkoutCompassPage()
        case .partner: if let course, let partner { metrics { partnerPanel(course, partner) } }
        case .map:
            RunMapPage(course: course)
        }
    }

    private var pages: some View {
        let screens = self.screens, selected = selection(screens), compass = screens.first { $0.kind == .compass }?.id
        let zones = screens.first { $0.kind == .zones }?.id
        let onCompass = compass != nil && selected.wrappedValue == compass
        return TabView(selection: selected) {
            if let guided = engine.guided { metrics { GuidedPanel(run: guided) }.tag(Self.guide) }
            ForEach(screens) { content($0, compass: compass, zones: zones).tag($0.id) }
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: selected.wrappedValue) { if SessionAlert.touch.isOn { StrongHaptic.page() } }
        .environment(rings)
        // Deux touches sur l'écran, sur n'importe quelle page : la carte des rues autour de soi.
        .simultaneousGesture(TapGesture(count: 2).onEnded { if !showsMap { toggle_map() } }, including: engine.isIndoor ? .subviews : .all)
        .accessibilityAction(named: tr("Carte")) { if !engine.isIndoor { toggle_map() } }
        .overlay(alignment: .topLeading) {
            WorkoutBadge().padding(.leading, onCompass ? 12 : 16).padding(.top, onCompass ? 12 : 16)
                .ignoresSafeArea()
        }
    }

    /// L'écran « À l'écoute » appartient à Apple et ne transmet pas ses touches : la montre vibre
    /// quand le son démarre ou s'arrête vraiment, tant que cet écran est affiché.
    private func follow_music() async {
        let opened = Date()
        var known: Bool?, tick = 0
        while !Task.isCancelled {
            // Le son de l'iPhone se demande chaque seconde ; celui de la montre se lit sur place.
            if tick % 4 == 0 { engine.request_phone_media?() }
            tick += 1
            let playing = engine.isMusicPlaying
            // L'état de départ n'est sûr qu'après la première réponse de l'iPhone, s'il est à portée.
            if engine.phoneMediaDate.map({ $0 > opened }) ?? false || Date().timeIntervalSince(opened) > 1.5 {
                if let known, known != playing { StrongHaptic.tap.play() }
                known = playing
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func toggle_map() {
        withAnimation(.easeOut(duration: 0.2)) { showsMap.toggle() }
        if SessionAlert.touch.isOn { StrongHaptic.page() }
    }

    private func metrics(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Parcours simulé avec une côte, pour les captures d'écran uniquement.
    private static func previewCourse(_ run: [GPSSample], meters: Double) -> CoursePlan? {
        // Suit le tracé simulé, puis continue vers le nord avec une côte.
        let done = GPSMath.display_segments(run, maxSpeed: 12).flatMap { $0 }.map { CoursePin($0.latitude, $0.longitude, elevation: 12) }
        guard let first = done.first, let last = done.last else { return nil }
        // La distance simulée dépasse le tracé simulé : une approche par le sud les accorde.
        let missing = max(0, meters - LoopPlanner.length(done))
        let approach = missing > 1 ? [CoursePin(first.latitude - missing / 111_195, first.longitude, elevation: 12)] : []
        let rest = (1...55).map { (index: Int) -> CoursePin in
            let i = Double(index)
            var height = 12.0
            if i >= 6, i < 23 { height = 12 + (i - 6) * 5 } else if i >= 23 { height = max(12, 97 - (i - 23) * 3) }
            return CoursePin(last.latitude + i / 1000, last.longitude, elevation: height)
        }
        let pins = approach + done + rest
        return CoursePlan(title: "10 km du port", pins: pins, distance: 0, seconds: 2900, strategy: .even)
    }

    private func updatePartner() {
        guard engine.sport.isRun, let course else { partner = nil; return }
        let location = live.lastPosition.flatMap { sample -> CoursePin? in
            guard (0...40).contains(sample.horizontalAccuracy), sample.hasValidCoordinate else { return nil }
            return CoursePin(sample.latitude, sample.longitude)
        }
        let progress = course.progress(distance: live.distanceMeters, elapsed: live.elapsedActiveSeconds, location: location)
        partner = progress
        partnerLog.add(along: progress.along, lead: progress.leadSeconds)
        guard !live.isPaused else { return }
        if let deviation = progress.deviation {
            if deviation > 50 && !offCourse {
                offCourse = true
                WKInterfaceDevice.current().play(.notification)
            } else if deviation < 30 { offCourse = false }
        }
        if let cue = progress.nextCue, let meters = Int(cue.prefix(while: { $0.isNumber })),
           meters <= 55, let text = cue.components(separatedBy: " · ").last, text != lastCue {
            lastCue = text
            WKInterfaceDevice.current().play(.directionUp)
        } else if progress.nextCue == nil { lastCue = nil }
    }

    private func partnerPanel(_ plan: CoursePlan, _ progress: CoursePlan.Progress) -> some View {
        PartnerPanel(plan: plan, progress: progress, profile: courseProfile, lastKilometer: partnerLog.lastKilometer,
                     elapsed: live.elapsedActiveSeconds, offCourse: offCourse)
    }

    private func update_last_split() {
        guard let session, live.distanceMeters >= 1000 else { lastSplit = nil; return }
        let input = SplitCalculator.Input(
            startDate: session.startDate, endDate: Date(), pauses: session.pauses,
            distanceSamples: session.distanceSamples, stepCountSamples: [],
            heartRateSamples: [], cadenceSamples: [], powerSamples: [], gpsPoints: [],
            totalDistanceMeters: live.distanceMeters, activeDuration: live.elapsedActiveSeconds)
        lastSplit = SplitCalculator.compute_kilometer_splits(input).last { $0.distanceM >= 999 }
    }

    // MARK: - Commandes

    private var controls: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                control(tr("Terminer"), "xmark", WatchTheme.heart) { StrongHaptic.tap.play(); confirmation = .end }
                    .accessibilityIdentifier("workout-end")
                if live.isPaused {
                    control(tr("Reprendre"), "arrow.clockwise", .green) { engine.resume_session() }
                        .disabled(engine.state == .resuming).accessibilityIdentifier("workout-resume")
                } else {
                    control(tr("Pause"), "pause.fill", WatchTheme.time) { engine.pause_session() }
                        .accessibilityIdentifier("workout-pause")
                }
                control(tr("Verrouiller"), "drop.fill", WatchTheme.wind) {
                    WKInterfaceDevice.current().enableWaterLock()
                }
                if engine.guided != nil {
                    control(tr("Quitter le programme"), "list.bullet.rectangle", WatchTheme.lime) { engine.leave_guided() }
                }
                control(tr("Abandonner"), "trash.fill", .gray) { StrongHaptic.tap.play(); confirmation = .discard }
            }
            // Laisse un vide sous les réglages du coin.
            .padding(.horizontal, 6).padding(.top, 10)
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 8) {
                corner("bell.fill", tr("Vibrations et alertes")) { options = .alerts }
                corner("rectangle.stack", tr("Écrans")) { options = .screens }
            }
            .padding(.leading, 16).padding(.top, 6).ignoresSafeArea()
        }
    }

    /// Réglage dans le coin de l'écran, à hauteur de l'heure.
    private func corner(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchTheme.lime)
                .frame(width: 32, height: 32).background(WatchTheme.card, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func control(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(color)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(color.opacity(0.24), in: Capsule())
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct WorkoutFinishView: View {
    let session: RunningSession?
    let failure: String?
    let climb: Double?
    let sport: WorkoutSport
    let done: () -> Void
    @State private var vo2: VO2maxInfo?

    private func summary(_ name: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(name).font(.system(size: 14, weight: .medium))
            MetricLine(value: value, unit: unit, color: color, size: 30)
        }
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                if let failure {
                    Label(tr("Séance interrompue"), systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.orange)
                    Text(failure).font(.footnote)
                } else {
                    Label(session == nil ? tr("Séance arrêtée") : tr("Séance terminée"), systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(.green)
                }
                if let session {
                    if sport.hasDistance { summary(tr("Distance"), WatchTheme.number(session.distanceMeters / 1_000, decimals: 2), "KM", WatchTheme.wind) }
                    summary(tr("Temps"), Formatters.duration_string(seconds: session.activeDuration), "", WatchTheme.time)
                    if let log = session.strength { StrengthSummary(log: log) }
                    if sport.hasDistance { summary(tr("Allure moyenne"), WatchTheme.pace(session.avgPaceSecPerKm), "/KM", .white) }
                    summary(tr("FC moyenne"), WatchTheme.number(session.avgHeartRate), "BPM", WatchTheme.heart)
                    if session.avgPower != nil { summary(tr("Puissance moyenne"), WatchTheme.number(session.avgPower), "W", WatchTheme.power) }
                    if sport.isOutdoor, let gain = session.hkElevationAscendedMeters ?? climb {
                        summary(tr("Dénivelé positif"), WatchTheme.number(gain), "M", WatchTheme.elevation)
                    }
                    if session.activeEnergyKcal != nil { summary(tr("Calories actives"), WatchTheme.number(session.activeEnergyKcal), "KCAL", .white) }
                    if let guided = session.guided {
                        let done = guided.laps.filter { !$0.isCut }.count
                        let measured = guided.laps.reduce(0) { $0 + $1.measuredSeconds }
                        Label(tr(grouped: "\(done) sur \(guided.steps.count) étapes"), systemImage: "list.bullet.rectangle")
                        if measured > 0 {
                            let share = guided.laps.reduce(0) { $0 + $1.targetSeconds } / measured
                            Text(tr(grouped: "Dans la cible \(share.formatted(.percent.locale(.app).precision(.fractionLength(0)))) du temps")).font(.caption)
                        }
                    }
                    if let weather = session.weather.last {
                        Label {
                            Text([weather.condition?.label, WatchTheme.number(weather.temperatureCelsius) + " °C",
                                  weather.windSpeedMs.map { tr("vent \(WatchTheme.number(WindMath.kmh(from_ms: $0))) km/h") },
                                  weather.windGustMs.map { tr("rafales \(WatchTheme.number(WindMath.kmh(from_ms: $0))) km/h") }]
                                .compactMap { $0 }.joined(separator: " · "))
                        } icon: { Image(systemName: weather.displaySymbol).symbolRenderingMode(.multicolor) }
                            .font(.footnote)
                    }
                    if let vo2 { summary(tr("VO₂ max"), WatchTheme.number(vo2.valueMlPerKgMin, decimals: 1), "ML/KG/MIN", .white) }
                }
                Button("OK", action: done).buttonStyle(.bordered).tint(WatchTheme.lime)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .navigationTitle(tr("Résumé"))
        .task {
            guard let session, let type = HKQuantityType.quantityType(forIdentifier: .vo2Max) else { return }
            if let existing = session.vo2maxAtDate { vo2 = existing; return }
            let start = session.endDate.addingTimeInterval(-120)
            let end = session.endDate.addingTimeInterval(120)
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
            let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
                predicates: [.quantitySample(type: type, predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
            if let sample = try? await descriptor.result(for: HKHealthStore()).first,
               let value = HealthKitSafeUnits.double_value(sample.quantity, in: HKUnit(from: "mL/(kg*min)")) {
                vo2 = VO2maxInfo(valueMlPerKgMin: value, sampleDate: sample.startDate, source: "healthkit")
            }
        }
    }
}

/// Suit les mesures à la place de la séance entière : elles changent plusieurs fois par seconde, et les lire
/// dans `LiveWorkoutView` recalculerait toutes ses pages à chaque fois.
private struct WorkoutPulse: View {
    @Environment(WorkoutEngine.self) private var engine
    let second: () -> Void
    let kilometer: () -> Void
    let pause: () -> Void

    var body: some View {
        let live = engine.liveMetrics
        Color.clear
            .onChange(of: Int(live.elapsedActiveSeconds)) { second() }
            .onChange(of: Int(live.distanceMeters / 1_000), initial: true) { kilometer() }
            .onChange(of: live.isPaused) { pause() }
    }
}
