import SwiftUI
import WatchKit
import HealthKit
import Charts
import iWorkoutShared

/// Pages de séance, avec commandes à gauche et mesures accessibles par balayage.
struct LiveWorkoutView: View {
    @Environment(WorkoutEngine.self) private var engine
    @State private var page: Page = .run
    @State private var confirmation: Confirmation?
    @State private var lastSplit: SessionSplit?

    private enum Page: Hashable {
        case controls, run, splits, zones, dynamics, power, elevation, wind, music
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
            } else {
                TabView(selection: $page) {
                    controls.tag(Page.controls)
                    run.tag(Page.run)
                    splits.tag(Page.splits)
                    zones.tag(Page.zones)
                    dynamics.tag(Page.dynamics)
                    power.tag(Page.power)
                    elevation.tag(Page.elevation)
                    wind.tag(Page.wind)
                    NowPlayingView().tag(Page.music)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .task(id: Int(live.distanceMeters / 1000)) { update_last_split() }
            }
        }
        .background(Color.white)
        .foregroundStyle(Color.black)
        .preferredColorScheme(.light)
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

    private func metric(_ label: String, _ value: String, color: Color = .black, icon: String? = nil) -> some View {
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
        return HStack(spacing: 3) {
            ForEach(1...3, id: \.self) { bar in
                Capsule().fill(bar <= signal.2 ? signal.1 : Color.gray.opacity(0.22))
                    .frame(width: 4, height: CGFloat(4 + bar * 3))
            }
            Text(signal.0).font(.system(size: 10, weight: .semibold))
        }
        .accessibilityLabel(signal.0)
    }

    private var run: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("Course", systemImage: "figure.run").foregroundStyle(.green)
                Spacer(minLength: 0)
                gpsIndicator
            }
            .font(.system(size: 13, weight: .semibold))
            Text(Formatters.duration_string(seconds: live.elapsedActiveSeconds))
                .font(.system(size: 32, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(live.isPaused ? .orange : .black)
            HStack(alignment: .top, spacing: 10) {
                metric("Distance", Formatters.distance_string(meters: live.distanceMeters), color: .green)
                metric("Allure", Formatters.pace_string(sec_per_km: live.currentPaceSecPerKm))
            }
            HStack {
                metric("Fréquence", number(live.heartRateBpm, "bpm"), color: zoneColor, icon: "heart.fill")
                if let zone = live.zoneIndex {
                    Text("Z\(zone)").font(.headline.bold()).padding(7)
                        .background(zoneColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(zoneColor)
                }
            }
            if live.isPaused { Text("En pause").font(.caption.bold()).foregroundStyle(.orange) }
        }
        .padding(.horizontal, 12)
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
        VStack(alignment: .leading, spacing: 6) {
            metric("Fréquence cardiaque", number(live.heartRateBpm, "bpm"), color: zoneColor, icon: "heart.fill")
            if let session {
                let seconds = ZoneCalculator.accumulate_zone_seconds(
                    heart_rate_samples: session.heartRateSamples, zones: session.heartRateZones,
                    end: Date(), start: session.startDate, pauses: session.pauses)
                ForEach(session.heartRateZones.zones, id: \.index) { zone in
                    HStack {
                        Text("Z\(zone.index) · \(zone.name)").foregroundStyle(zoneColorFor(zone.index))
                        Spacer()
                        Text(Formatters.duration_string(seconds: seconds[zone.index] ?? 0)).monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .medium))
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func zoneColorFor(_ zone: Int) -> Color {
        switch zone {
        case 1: return .blue
        case 2: return .green
        case 3: return .orange
        case 4: return .orange
        case 5: return .red
        default: return .gray
        }
    }

    private var dynamics: some View {
        VStack(alignment: .leading, spacing: 7) {
            metric("Cadence", number(live.cadenceSpm, "pas/min"), color: .teal)
            HStack(alignment: .top) {
                metric("Longueur de pas", number(session?.strideLengthSamples.last?.value, "m", decimals: 2))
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
                metric("Énergie active", number(live.activeEnergyKcal, "kcal"), color: .orange)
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
        let observation = session?.weather.first { $0.windFromDegrees?.isFinite == true && ($0.windSpeedMs ?? 0) > 0 }
        let heading = live.isPaused ? nil : WindRelativeMath.recent_runner_heading(points: session?.gpsPoints ?? [], now: Date())
        let relative = observation?.windFromDegrees.flatMap { from in
            heading.flatMap { WindRelativeMath.relative_from_degrees(wind_from: from, runner_heading: $0) }
        }
        return VStack(spacing: 6) {
            Text("Vent au départ").font(.headline)
            ZStack {
                Circle().stroke(Color.gray.opacity(0.35), lineWidth: 2)
                Image(systemName: "location.north.fill").foregroundStyle(.green)
                    .offset(y: -31)
                if let relative {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 32, weight: .bold))
                        .rotationEffect(.degrees(relative))
                        .foregroundStyle(.blue)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .frame(width: 90, height: 90)
            if let observation {
                Label(number(observation.windSpeedMs.map { WindMath.kmh(from_ms: $0) }, "km/h"), systemImage: "wind")
                if let from = observation.windFromDegrees {
                    Text("De \(WindMath.cardinal_name(from))").font(.caption)
                }
            } else {
                Text("Météo indisponible").font(.caption).foregroundStyle(.secondary)
            }
            if relative == nil { Text("Direction relative indisponible").font(.caption2).foregroundStyle(.secondary) }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 8)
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
            Button { confirmation = .end } label: { Label("Terminer", systemImage: "stop.fill") }
                .tint(.red)
            Button(role: .destructive) { confirmation = .discard } label: {
                Label("Abandonner", systemImage: "xmark")
            }
        }
        .buttonStyle(.bordered)
        .font(.system(size: 14, weight: .semibold))
        .padding(.horizontal, 10)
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
                        if let speed = weather.windSpeedMs {
                            Label(Formatters.number_string(WindMath.kmh(from_ms: speed), decimals: 0) + " km/h", systemImage: "wind")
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
