import SwiftUI
import iWorkoutShared

/// Une donnée choisie dans les réglages, avec sa valeur du moment.
struct MetricRow: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(ActivitySummaryReader.self) private var rings: ActivitySummaryReader?
    let metric: WatchMetric
    let size: CGFloat
    /// Dernier kilomètre complet.
    var last: SessionSplit?
    /// La FC porte sa zone, sauf sur l'écran des zones qui la montre déjà.
    var showsZone = true
    /// Ouvre les zones cardiaques ; nil si cet écran est masqué.
    var openZones: (() -> Void)?

    var body: some View {
        let live = engine.liveMetrics
        switch metric {
        case .elapsed: WorkoutClock(size: size)
        case .distance: line(WatchTheme.number(live.distanceMeters / 1_000, decimals: 2), "KM")
        case .pace: line(WatchTheme.pace(live.currentPaceSecPerKm), "/KM", tr("ALL.\u{A0}ACTU"))
        case .averagePace: line(WatchTheme.pace(live.avgPaceSecPerKm), "/KM", tr("ALL.\u{A0}MOY"))
        case .lastKilometer: line(WatchTheme.pace(last?.paceSecPerKm), "/KM", tr("DERNIER\nKM"))
        case .kilometer: line("\(Int(live.distanceMeters / 1_000) + 1)", "", tr("KILOMÈTRE\nEN COURS"), WatchTheme.lime)
        case .speed: line(speed(live.currentPaceSecPerKm), "KM/H", tr("VITESSE\nACTUELLE"))
        case .averageSpeed: line(speed(live.avgPaceSecPerKm), "KM/H", tr("VITESSE\nMOYENNE"))
        case .heart:
            if showsZone {
                ViewThatFits(in: .horizontal) {
                    heart("BPM", size)
                    heart("", size)
                    heart("", size * 0.8)
                    heart("", size * 0.65)
                }
            } else {
                MetricLine(value: WatchTheme.number(live.heartRateBpm), unit: "BPM", heart: true, size: size)
            }
        case .averageHeart:
            SessionReading { RunningMath.mean($0.heartRateSamples.map(\.value)) } content: { line(WatchTheme.number($0 ?? nil), "BPM", tr("FC\nMOYENNE")) }
        case .zoneTime:
            SessionReading(read: Self.zone_seconds) { zones in
                let seconds = live.zoneIndex.flatMap { index in zones.map { $0[index] ?? 0 } }
                line(seconds.map { WorkoutClock.text($0, precise: false) } ?? "--:--", "",
                     live.zoneIndex.map { tr("DANS LA\nZONE \($0)") } ?? tr("HORS\nZONE"), WatchTheme.zone(live.zoneIndex))
            }
        case .power: line(WatchTheme.number(live.powerWatts), "W", tr("PUISSANCE\nACTUELLE"), WatchTheme.power)
        case .averagePower:
            SessionReading(read: Self.average_power) { line(WatchTheme.number($0 ?? nil), "W", tr("PUISSANCE\nMOYENNE")) }
        case .cadence: line(WatchTheme.number(live.cadenceSpm), tr("PPM"), tr("CADENCE"), WatchTheme.wind)
        case .stride: line(WatchTheme.number(session?.strideLengthSamples.last?.value, decimals: 2), "M", tr("LONGUEUR\nDE FOULÉE"))
        case .contact: line(WatchTheme.number(session?.groundContactTimeMsSamples.last?.value), "MS", tr("CONTACT\nAU SOL"))
        case .oscillation: line(WatchTheme.number(session?.verticalOscillationCmSamples.last?.value, decimals: 1), "CM", tr("OSCILLATION\nVERTICALE"))
        case .calories: line(WatchTheme.number(live.activeEnergyKcal), "", tr("CAL\nACTIVES"))
        case .moveRing:
            ViewThatFits(in: .horizontal) {
                MoveRingLine(move: rings?.move, size: size)
                MoveRingLine(move: rings?.move, size: size * 0.8)
                MoveRingLine(move: rings?.move, size: size * 0.62)
                MoveRingLine(move: rings?.move, size: size * 0.52)
                MoveRingLine(move: rings?.move, size: size * 0.42)
            }
        case .rings: ActivityRingsRow(summary: rings?.summary)
        case .climb: line(WatchTheme.number(live.elevationGainMeters), "M", tr("DÉNIVELÉ\nPOSITIF"), WatchTheme.elevation)
        case .altitude: line(WatchTheme.number(live.lastPosition.flatMap { $0.hasValidAltitude ? $0.altitude : nil }), "M", tr("ALTITUDE\nACTUELLE"))
        case .wind: line(WatchTheme.number(weather?.windSpeedMs.map { WindMath.kmh(from_ms: $0) }), "KM/H", tr("VENT"), WatchTheme.wind)
        case .temperature: line(WatchTheme.number(weather?.temperatureCelsius) + "°", "", tr("TEMPÉ-\nRATURE"))
        case .sets: line("\(engine.strength?.sets.count ?? 0)", "", tr("SÉRIES\nFAITES"), WatchTheme.lime)
        case .reps: line(engine.strength?.totalReps.map(String.init) ?? "--", "", tr("RÉPÉ-\nTITIONS"))
        case .volume: line(WatchTheme.number(engine.strength?.totalVolume), "KG", tr("POIDS\nSOULEVÉ"))
        }
    }

    private var session: RunningSession? { engine.currentSession }
    private var weather: WeatherSnapshot? { engine.liveMetrics.latestWeather ?? engine.currentSession?.weather.last }

    private func line(_ value: String, _ unit: String, _ label: String = "", _ color: Color = .white) -> some View {
        // À côté de la boussole, la place manque : l'unité cède d'abord, puis le nom s'abrège. Il ne disparaît
        // jamais, car lui seul distingue l'allure actuelle de l'allure moyenne.
        let short = label.replacingOccurrences(of: tr("ACTUELLE"), with: tr("ACT.")).replacingOccurrences(of: tr("MOYENNE"), with: tr("MOY."))
        let kept = label.isEmpty ? unit : ""
        return ViewThatFits(in: .horizontal) {
            MetricLine(value: value, unit: unit, label: label, color: color, size: size)
            MetricLine(value: value, unit: kept, label: label, color: color, size: size)
            MetricLine(value: value, unit: kept, label: short, color: color, size: size)
            MetricLine(value: value, unit: kept, label: short, color: color, size: size * 0.85)
            MetricLine(value: value, unit: kept, label: short, color: color, size: size * 0.7)
        }
    }

    private func heart(_ unit: String, _ size: CGFloat) -> some View {
        HStack(spacing: 4) {
            MetricLine(value: WatchTheme.number(engine.liveMetrics.heartRateBpm), unit: unit, heart: true, size: size)
            Button { openZones?() } label: {
                // Zone tactile plus grande que la pastille, sans décaler la ligne.
                ZoneBadge(zone: engine.liveMetrics.zoneIndex, size: size).padding(10).contentShape(Rectangle()).padding(-10)
            }
            .buttonStyle(.plain).allowsHitTesting(openZones != nil).accessibilityHint(tr("Ouvre les zones cardiaques"))
            .accessibilityIdentifier("zone-badge")
        }
    }

    private func speed(_ pace: Double?) -> String {
        WatchTheme.number(pace.flatMap { $0 > 0 ? 3_600 / $0 : nil }, decimals: 1)
    }

    static func zone_seconds(_ session: RunningSession) -> [Int: Double] {
        ZoneCalculator.accumulate_zone_seconds(heart_rate_samples: session.heartRateSamples, zones: session.heartRateZones,
                                               end: Date(), start: session.startDate, pauses: session.pauses)
    }

    static func average_power(_ session: RunningSession) -> Double? {
        RunningMath.covered_statistics(samples: session.powerSamples, start: session.startDate, end: Date(), pauses: session.pauses).mean
            ?? RunningMath.mean(session.powerSamples.map(\.value))
    }
}

/// Une donnée en tout petit, à côté des séries : la valeur, et un signe qui la nomme.
struct MetricChip: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(ActivitySummaryReader.self) private var rings: ActivitySummaryReader?
    let metric: WatchMetric
    var size: CGFloat = 18

    var body: some View {
        let live = engine.liveMetrics, log = engine.strength
        Group {
            switch metric {
            case .elapsed:
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    chip(WorkoutClock.text(engine.active_elapsed(now: context.date), precise: false), color: WatchTheme.time)
                }
            case .heart: HStack(spacing: 3) { text(WatchTheme.number(live.heartRateBpm)); BeatingHeart(size: size * 0.66) }
            case .averageHeart:
                SessionReading { RunningMath.mean($0.heartRateSamples.map(\.value)) } content: { value in
                    HStack(spacing: 3) { text(WatchTheme.number(value ?? nil)); Text(tr("MOY.")).font(.system(size: size * 0.55, weight: .semibold, design: .rounded)).foregroundStyle(WatchTheme.heart) }
                }
            case .zoneTime:
                SessionReading(read: MetricRow.zone_seconds) { zones in
                    HStack(spacing: 3) {
                        text(live.zoneIndex.flatMap { index in zones.map { WorkoutClock.text($0[index] ?? 0, precise: false) } } ?? "--:--")
                        ZoneBadge(zone: live.zoneIndex, size: size * 0.85)
                    }
                }
            case .calories: chip(WatchTheme.number(live.activeEnergyKcal), "flame.fill", .orange)
            case .moveRing:
                let part = rings?.move.map { $0.done / $0.goal }
                HStack(spacing: 4) {
                    ZStack {
                        Circle().stroke(ActivityRingsPage.move.opacity(0.28), lineWidth: 3)
                        Circle().trim(from: 0, to: min(1, part ?? 0)).rotation(.degrees(-90)).stroke(ActivityRingsPage.move, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    .frame(width: size * 0.7, height: size * 0.7)
                    text(part.map { "\(Int(($0 * 100).rounded(.down))) %" } ?? "--", ActivityRingsPage.move)
                }
            case .rings: ActivityRing(summary: rings?.summary).frame(width: size * 1.4, height: size * 1.4)
            case .sets: chip("\(log?.sets.count ?? 0)", metric.symbol, WatchTheme.lime)
            case .reps: chip(log?.totalReps.map(String.init) ?? "--", metric.symbol, WatchTheme.wind)
            case .volume: chip(WatchTheme.number(log?.totalVolume) + " kg")
            // Jamais proposées en musculation.
            case .distance, .pace, .averagePace, .lastKilometer, .kilometer, .speed, .averageSpeed, .power, .averagePower, .cadence, .stride, .contact, .oscillation,
                 .climb, .altitude, .wind, .temperature: EmptyView()
            }
        }
        .accessibilityElement(children: .combine).accessibilityLabel(metric.title)
        .accessibilityIdentifier("chip-" + metric.rawValue)
    }

    private func text(_ value: String, _ color: Color = .white) -> some View {
        Text(value).font(.system(size: size, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(color).lineLimit(1)
    }

    private func chip(_ value: String, _ symbol: String? = nil, _ tint: Color = .white, color: Color = .white) -> some View {
        HStack(spacing: 3) {
            text(value, color)
            if let symbol { Image(systemName: symbol).font(.system(size: size * 0.66, weight: .semibold)).foregroundStyle(tint) }
        }
    }
}

/// Une valeur tirée de toute la séance, relue à intervalle fixe. Le calcul parcourt des milliers de mesures :
/// le refaire à chaque nouvelle donnée fatiguerait la montre pour un chiffre qui bouge une fois par seconde.
struct SessionReading<Value: Equatable, Content: View>: View {
    @Environment(WorkoutEngine.self) private var engine
    var every: Duration = .seconds(1)
    let read: (RunningSession) -> Value
    @ViewBuilder let content: (Value?) -> Content
    @State private var value: Value?

    var body: some View {
        content(value ?? engine.currentSession.map(read)).task {
            while !Task.isCancelled {
                let fresh = engine.currentSession.map(read)
                if fresh != value { value = fresh }
                try? await Task.sleep(for: every)
            }
        }
    }
}

/// Écran de mesures : une à cinq données, dans l'ordre choisi, et la mini boussole en haut à droite.
struct MetricsPage: View {
    let screen: WatchScreen
    var last: SessionSplit?
    /// Ouvre la grande boussole ; nil si cet écran est masqué.
    var openCompass: (() -> Void)?
    var openZones: (() -> Void)?

    var body: some View {
        GeometryReader { area in
            // Les trois anneaux occupent la hauteur de deux données.
            let hasRings = screen.metrics.contains(.rings)
            let count = CGFloat(max(1, screen.metrics.count)) + (hasRings ? 1 : 0), row = area.size.height / count
            // Moins de données : chiffres plus grands, comme dans l'app Exercice.
            let size = min(area.size.height / (max(count, 2) + 0.6), area.size.width / (count > 3 ? 5 : count > 2 ? 4.6 : 4))
            let compass = screen.compass == .hidden ? 0 : min(area.size.width * 0.385, area.size.height * 0.42)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(screen.metrics.enumerated()), id: \.element) { index, metric in
                    MetricRow(metric: metric, size: size, last: last, openZones: openZones)
                        .padding(.trailing, (CGFloat(index) + 0.5) * row - size * 0.4 < compass ? compass + 2 : 0)
                        .frame(height: metric == .rings ? row * 2 - 4 : row)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                if compass > 0 {
                    Button { openCompass?() } label: { MiniCompass(size: compass, style: screen.compass) }
                        .buttonStyle(.plain).allowsHitTesting(openCompass != nil).accessibilityIdentifier("mini-compass")
                }
            }
        }
    }
}
