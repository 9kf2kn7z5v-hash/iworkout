import SwiftUI
import WatchKit
import HealthKit
import Charts
import iWorkoutShared

/// Pages de séance, avec commandes à gauche et mesures accessibles par balayage.
struct LiveWorkoutView: View {
    @Environment(WorkoutEngine.self) private var engine
    @State private var panel: WorkoutPanel = .metrics
    private var mapShown: Bool { panel == .map }
    @State private var addMedia = false
    @State private var confirmation: Confirmation?
    @State private var lastSplit: SessionSplit?

    private enum MetricPage: String { case run, splits, zones, dynamics, power, elevation, wind }
    @State private var metricPage: MetricPage = .run

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--watch-preview-panel"), index + 1 < args.count {
            let name = args[index + 1]
            _panel = State(initialValue: WorkoutPanel(rawValue: name) ?? .metrics)
            _metricPage = State(initialValue: MetricPage(rawValue: name) ?? .run)
        }
        #endif
    }

    private enum Confirmation: String, Identifiable {
        case end, discard
        var id: String { rawValue }
    }

    private var live: LiveMetrics { engine.liveMetrics }
    private var session: RunningSession? { engine.currentSession }
    private var terminal: Bool {
        if case .error = engine.state { return true }
        return engine.state == .completed || engine.state == .interrupted
    }

    var body: some View {
        Group {
            if terminal {
                WorkoutFinishView(session: engine.lastCompletedSession) { engine.reset() }
            } else if mapShown {
                mapPanel
            } else {
                Group {
                    switch panel {
                    case .metrics: metricsPanel
                    case .controls: controls
                    case .music: music
                    case .map: mapPanel
                    }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                    withAnimation(.easeInOut(duration: 0.22)) {
                        panel = panel.horizontal_swipe(width: value.translation.width, height: value.translation.height)
                    }
                })
            }
        }
        .background(panel == .controls ? Color.white : Color.black)
        .foregroundStyle(panel == .controls ? Color.black : Color.white)
        .preferredColorScheme(panel == .controls ? .light : .dark)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $addMedia) { MediaEntryView { title, kind in
            engine.record_media(title: title, kind: kind)
        } }
        .task(id: Int(live.distanceMeters / 1000)) { update_last_split() }
        .confirmationDialog(confirmation == .discard ? "Abandonner la séance ?" : "Terminer la séance ?",
                            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                            titleVisibility: .visible) {
            if confirmation == .discard {
                Button("Abandonner", role: .destructive) {
                    Task {
                        await engine.discard_session()
                        engine.reset()
                    }
                }
            } else {
                Button("Terminer et enregistrer") { Task { await engine.end_session() } }
            }
            Button("Annuler", role: .cancel) { confirmation = nil }
        } message: {
            Text(confirmation == .discard
                 ? "La séance ne sera pas enregistrée. Les mesures déjà présentes dans Santé restent disponibles."
                 : "Les données disponibles seront enregistrées dans Santé.")
        }
    }

    private var metricsPanel: some View {
        TabView(selection: $metricPage) {
            run.tag(MetricPage.run)
            splits.tag(MetricPage.splits)
            zones.tag(MetricPage.zones)
            dynamics.tag(MetricPage.dynamics)
            power.tag(MetricPage.power)
            elevation.tag(MetricPage.elevation)
            wind.tag(MetricPage.wind)
        }
        .tabViewStyle(.verticalPage(transitionStyle: .identity))
        .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation { panel = panel.double_tap() } })
    }

    private var mapPanel: some View {
        ZStack {
            TrackMapView(points: session?.gpsPoints ?? [], showUserMarker: true,
                         region: GPSMath.bounding_region(points: session?.gpsPoints ?? []))
                .ignoresSafeArea()
            Color.clear.contentShape(Rectangle())
                .onTapGesture(count: 2) { withAnimation { panel = panel.double_tap() } }
                .accessibilityLabel("Carte. Touchez deux fois pour revenir aux métriques.")
            VStack {
                HStack {
                    Image(systemName: "location.fill")
                    Spacer()
                    Button { panel = .metrics } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(8)
        }
    }

    private var music: some View {
        NowPlayingView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var zoneColor: Color {
        switch live.zoneIndex {
        case 1: return .blue
        case 2: return .green
        case 3: return .yellow
        case 4: return .orange
        case 5: return .red
        default: return .gray
        }
    }

    private func number(_ value: Double?, _ unit: String, decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "—" }
        return Formatters.number_string(value, decimals: decimals) + " " + unit
    }

    private func metric(_ label: String, _ value: String, color: Color = .white, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                if let icon { Image(systemName: icon) }
                Text(label)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var gps: (String, Color, Int) {
        guard !live.isPaused, let p = live.lastPosition, p.horizontalAccuracy > 0,
              Date().timeIntervalSince(p.timestamp) >= 0,
              Date().timeIntervalSince(p.timestamp) <= 15 else { return ("GPS —", .gray, 0) }
        if p.horizontalAccuracy <= 10 { return ("GPS fort", .green, 3) }
        if p.horizontalAccuracy <= 25 { return ("GPS moyen", .orange, 2) }
        return ("GPS faible", .red, 1)
    }

    private var gpsIndicator: some View {
        let signal = gps
        return Image(systemName: "location.fill")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(signal.1)
            .accessibilityLabel(signal.0)
    }

    private var run: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "figure.run").foregroundStyle(.green)
                gpsIndicator
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .semibold))
            Text(Formatters.duration_string(seconds: live.elapsedActiveSeconds))
                .font(.system(size: 26, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.yellow)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Formatters.distance_string(meters: live.distanceMeters))
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Formatters.pace_string(sec_per_km: live.currentPaceSecPerKm))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.cyan)
                    Text("Actuelle").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Formatters.pace_string(sec_per_km: live.avgPaceSecPerKm))
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.cyan.opacity(0.8))
                    Text("Moyenne").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "heart.fill").foregroundStyle(.red)
                Text(number(live.heartRateBpm, ""))
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                    .foregroundStyle(.red)
                Spacer(minLength: 0)
                if let zone = live.zoneIndex {
                    Text("Z\(zone)").font(.headline.bold()).foregroundStyle(zoneColor)
                }
            }
            .monospacedDigit()
            if live.isPaused { Text("En pause").font(.caption.bold()).foregroundStyle(.orange) }
        }
        .padding(.horizontal, 7)
        .accessibilityHint("Balayez verticalement pour les autres mesures. Touchez deux fois pour la carte.")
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

    private var splits: some View {
        VStack(alignment: .leading, spacing: 6) {
            metric("Kilomètre", String(Int(live.distanceMeters / 1000) + 1), color: .green)
            HStack(alignment: .top) {
                metric("Allure moy.", Formatters.pace_string(sec_per_km: live.avgPaceSecPerKm))
                metric("Dernier km", Formatters.pace_string(sec_per_km: lastSplit?.paceSecPerKm))
            }
            metric("Vitesse actuelle", number(live.currentPaceSecPerKm.flatMap { $0 > 0 ? 3600 / $0 : nil }, "km/h", decimals: 1))
        }
        .padding(.horizontal, 12)
    }

    private var zones: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Zones cardiaques").font(.headline)
            if let session {
                let seconds = ZoneCalculator.accumulate_zone_seconds(
                    heart_rate_samples: session.heartRateSamples, zones: session.heartRateZones,
                    end: Date(), start: session.startDate, pauses: session.pauses)
                let maximum = max(1, seconds.values.max() ?? 1)
                ForEach(session.heartRateZones.zones, id: \.index) { zone in
                    VStack(spacing: 2) {
                        HStack {
                            Text("Z\(zone.index)").foregroundStyle(zoneColorFor(zone.index))
                            Spacer()
                            Text(Formatters.duration_string(seconds: seconds[zone.index] ?? 0)).monospacedDigit()
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.gray.opacity(0.3))
                                Capsule().fill(zoneColorFor(zone.index))
                                    .frame(width: geometry.size.width * (seconds[zone.index] ?? 0) / maximum)
                            }
                        }.frame(height: 5)
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private func zoneColorFor(_ zone: Int) -> Color {
        switch zone {
        case 1: return .blue
        case 2: return .green
        case 3: return .yellow
        case 4: return .orange
        case 5: return .red
        default: return .gray
        }
    }

    private var dynamics: some View {
        VStack(alignment: .leading, spacing: 7) {
            metric("Cadence", number(live.cadenceSpm, "pas/min"), color: .teal)
            HStack(alignment: .top) {
                metric("Foulée", number(session?.strideLengthSamples.last?.value, "m", decimals: 2))
                metric("Contact sol", number(session?.groundContactTimeMsSamples.last?.value, "ms"))
            }
            metric("Oscillation verticale", number(session?.verticalOscillationCmSamples.last?.value, "cm", decimals: 1))
        }
        .padding(.horizontal, 12)
    }

    private var power: some View {
        VStack(alignment: .leading, spacing: 6) {
            metric("Puissance", number(live.powerWatts, "W"), color: .purple, icon: "bolt.fill")
            HStack {
                metric("Allure moy.", Formatters.pace_string(sec_per_km: live.avgPaceSecPerKm))
                metric("Énergie", number(live.activeEnergyKcal, "kcal"), color: .orange)
            }
            metric("Vitesse moy.", number(live.avgPaceSecPerKm.flatMap { $0 > 0 ? 3600 / $0 : nil }, "km/h", decimals: 1))
        }
        .padding(.horizontal, 12)
    }

    private var elevation: some View {
        VStack(alignment: .leading, spacing: 6) {
            metric("Dénivelé positif", number(live.elevationGainMeters, "m"), color: .green, icon: "mountain.2.fill")
            if let points = session?.gpsPoints {
                let recent = points.filter { $0.hasValidAltitude && $0.timestamp >= Date().addingTimeInterval(-1800) }
                if recent.count > 1 {
                    Chart(Array(recent.enumerated()), id: \.offset) { _, point in
                        LineMark(x: .value("Temps", point.timestamp), y: .value("Altitude", point.altitude))
                            .foregroundStyle(.green)
                    }
                    .chartYAxis(.hidden)
                    .chartXAxis(.hidden)
                    .frame(height: 52)
                    .accessibilityLabel("Profil d’altitude des 30 dernières minutes")
                }
            }
            metric("Altitude actuelle", number(live.lastPosition.flatMap { $0.hasValidAltitude ? $0.altitude : nil }, "m"))
        }
        .padding(.horizontal, 12)
    }

    private var wind: some View {
        // Le premier relevé conserve les conditions de départ pendant toute la séance.
        let observation = session?.weather.first { $0.windGustMs != nil }
            ?? session?.weather.first { $0.windFromDegrees != nil }
        let heading = live.isPaused ? nil : live.headingDegrees
        let relative = observation?.windFromDegrees.flatMap { from in
            heading.flatMap { WindRelativeMath.relative_from_degrees(wind_from: from, runner_heading: $0) }
        }
        return WorkoutCompassDial(heading: heading, windRelative: relative,
                                  windDescription: relative.map(windDescription),
                                  altitude: live.lastPosition.flatMap { $0.hasValidAltitude ? $0.altitude : nil },
                                  gustKmh: observation?.windGustMs.map { WindMath.kmh(from_ms: $0) })
    }

    private func windDescription(_ degrees: Double) -> String {
        let angle = WindMath.normalized_degrees(degrees)
        if angle < 45 || angle >= 315 { return "Vent de face" }
        if angle < 135 { return "Vent de droite" }
        if angle < 225 { return "Vent de dos" }
        return "Vent de gauche"
    }

    private var controls: some View {
        VStack(spacing: 6) {
            Button {
                if engine.state == .running { engine.pause_session() }
                else if engine.state == .paused { engine.resume_session() }
            } label: {
                Label(engine.state == .paused ? "Reprendre" : "Pause",
                      systemImage: engine.state == .paused ? "play.fill" : "pause.fill")
            }
            .tint(engine.state == .paused ? .green : .orange)
            Button { confirmation = .end } label: { Label("Arrêter et enregistrer", systemImage: "stop.fill") }
                .tint(.red)
            Button(role: .destructive) { confirmation = .discard } label: {
                Label("Abandonner", systemImage: "xmark")
            }
            Button { addMedia = true } label: {
                Label("Noter un média", systemImage: "bookmark")
            }
        }
        .buttonStyle(.bordered)
        .foregroundStyle(.black)
        .font(.system(size: 14, weight: .semibold))
        .padding(.horizontal, 10)
    }
}

/// Cadran fixe avec une rose tournante et une interpolation par le chemin angulaire le plus court.
private struct WorkoutCompassDial: View {
    let heading: Double?
    let windRelative: Double?
    let windDescription: String?
    let altitude: Double?
    let gustKmh: Double?
    @State private var rotation = 0.0
    @State private var previous: Double?

    var body: some View {
        GeometryReader { geometry in
            let diameter = max(80, min(geometry.size.width - 12, geometry.size.height - 36))
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(Color(white: 0.92))
                    ZStack {
                        Canvas { context, size in
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            for tick in 0..<180 {
                                let angle = Double(tick) * .pi / 90
                                let outer = diameter * 0.485
                                let inner = diameter * (tick % 5 == 0 ? 0.43 : 0.457)
                                var path = Path()
                                path.move(to: CGPoint(x: center.x + sin(angle) * inner, y: center.y - cos(angle) * inner))
                                path.addLine(to: CGPoint(x: center.x + sin(angle) * outer, y: center.y - cos(angle) * outer))
                                context.stroke(path, with: .color(.orange), lineWidth: tick % 5 == 0 ? 1.4 : 0.7)
                            }
                        }
                        .frame(width: diameter, height: diameter)
                        ForEach(0..<12) { index in
                            Text(index == 0 ? "N" : index == 3 ? "E" : index == 6 ? "S" : index == 9 ? "O" : "\(index * 30)")
                                .font(.system(size: diameter * (index % 3 == 0 ? 0.105 : 0.067), weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .rotationEffect(.degrees(Double(index) * 30))
                                .offset(x: sin(Double(index) * .pi / 6) * diameter * 0.375,
                                        y: -cos(Double(index) * .pi / 6) * diameter * 0.375)
                        }
                    }
                    .rotationEffect(.degrees(-rotation))
                    Circle().fill(Color(white: 0.12)).frame(width: diameter * 0.65)
                    Circle().fill(Color(white: 0.92)).frame(width: diameter * 0.54)
                    if let heading {
                        VStack(spacing: -2) {
                            Text(cardinal(heading)).font(.system(size: diameter * 0.19, weight: .bold))
                            Text("\(Int(heading.rounded()) % 360)°")
                                .font(.system(size: diameter * 0.15, weight: .medium, design: .rounded))
                        }.foregroundStyle(.black).monospacedDigit()
                    } else {
                        Text("—").foregroundStyle(.black)
                    }
                    if let windRelative {
                        Circle().fill(.cyan)
                            .frame(width: 7, height: 7)
                            .offset(y: -diameter * 0.30)
                            .rotationEffect(.degrees(windRelative + (heading ?? 0) - rotation))
                    }
                }
                .frame(width: diameter, height: diameter)
                .overlay(alignment: .top) {
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 10)).foregroundStyle(.orange).offset(y: -5)
                }
                HStack(spacing: 5) {
                    Text(altitude.map { "▲  \(Int($0.rounded())) m" } ?? "Altitude —")
                        .font(.system(size: 12, weight: .semibold))
                    if let windDescription {
                        Text(windDescription).font(.system(size: 10, weight: .semibold)).foregroundStyle(.cyan)
                    }
                }
                Text(gustKmh.map { "Rafales \(Int($0.rounded())) km/h" } ?? "Rafales —")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .onAppear { updateHeading(heading) }
        .onChange(of: heading) { _, value in updateHeading(value) }
        .accessibilityElement(children: .combine)
    }

    private func updateHeading(_ value: Double?) {
        guard let value else { previous = nil; return }
        guard let previous else {
            rotation = value
            self.previous = value
            return
        }
        var delta = value - previous
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        withAnimation(.linear(duration: 0.19)) { rotation += delta }
        self.previous = value
    }

    private func cardinal(_ value: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
        return names[Int(((value + 22.5).truncatingRemainder(dividingBy: 360)) / 45) % 8]
    }
}

private struct MediaEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = "music"
    let save: (String, String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Titre", text: $title)
                Picker("Type", selection: $kind) {
                    Text("Musique").tag("music")
                    Text("Podcast").tag("podcast")
                    Text("Autre").tag("unknown")
                }
                Button("Enregistrer") {
                    save(title.trimmingCharacters(in: .whitespacesAndNewlines), kind)
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .navigationTitle("Noter un média")
        }
    }
}

private struct WorkoutFinishView: View {
    let session: RunningSession?
    let done: () -> Void
    @State private var vo2: VO2maxInfo?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Label(session == nil ? "Séance arrêtée" : "Séance terminée", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(.green)
                if let session {
                    Text(Formatters.distance_string(meters: session.distanceMeters))
                        .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.green)
                    Text(Formatters.duration_string(seconds: session.activeDuration))
                    Text("Allure \(Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm))")
                    if let weather = session.weather.last {
                        Label(Formatters.number_string(weather.temperatureCelsius, decimals: 0) + " °C",
                              systemImage: weather.symbolName)
                        if let speed = weather.windGustMs {
                            Label("Rafales " + Formatters.number_string(WindMath.kmh(from_ms: speed), decimals: 0) + " km/h", systemImage: "wind")
                        }
                        Text(weather.observedAt.formatted(date: .omitted, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    } else { Label("Météo indisponible", systemImage: "cloud") }
                    if let vo2 {
                        Label("VO₂ max", systemImage: "lungs.fill")
                        Text(Formatters.number_string(vo2.valueMlPerKgMin, decimals: 1) + " mL/kg/min")
                        Text(vo2.sampleDate.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Label("VO₂ max indisponible", systemImage: "lungs")
                    }
                }
                Button("Retour", action: done).buttonStyle(.borderedProminent).tint(.green)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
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
