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
        let live = engine.liveMetrics, session = engine.currentSession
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
        case .averageHeart: line(WatchTheme.number(session.flatMap { RunningMath.mean($0.heartRateSamples.map(\.value)) }), "BPM", tr("FC\nMOYENNE"))
        case .zoneTime:
            let seconds = live.zoneIndex.flatMap { index in session.map { Self.zone_seconds($0)[index] ?? 0 } }
            line(seconds.map { WorkoutClock.text($0, precise: false) } ?? "--:--", "",
                 live.zoneIndex.map { tr("DANS LA\nZONE \($0)") } ?? tr("HORS\nZONE"), WatchTheme.zone(live.zoneIndex))
        case .power: line(WatchTheme.number(live.powerWatts), "W", tr("PUISSANCE\nACTUELLE"), WatchTheme.power)
        case .averagePower: line(WatchTheme.number(session.flatMap(Self.average_power)), "W", tr("PUISSANCE\nMOYENNE"))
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
        }
    }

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
