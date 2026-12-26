import Charts
import SwiftUI
import iWorkoutShared

/// Cadran de la musculation : le temps, les anneaux du jour et l'intensité du moment.
struct StrengthPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let reader: ActivitySummaryReader
    var openZones: (() -> Void)?

    var body: some View {
        let live = engine.liveMetrics
        GeometryReader { area in
            let size = min(area.size.height / 5, area.size.width / 4.6), ring = min(area.size.height * 0.46, area.size.width * 0.42)
            VStack(alignment: .leading, spacing: 4) {
                WorkoutClock(size: size * 1.25)
                HStack(spacing: 8) {
                    ActivityRing(summary: reader.summary).frame(width: ring, height: ring).accessibilityLabel("Anneaux d’activité du jour")
                    VStack(alignment: .leading, spacing: 2) {
                        MetricLine(value: WatchTheme.number(live.heartRateBpm), heart: true, size: size)
                        MetricLine(value: WatchTheme.number(live.activeEnergyKcal), unit: "CAL", size: size * 0.8)
                    }
                }
                .frame(maxHeight: .infinity)
                Button { openZones?() } label: {
                    IntensityGauge(zones: engine.currentSession?.heartRateZones.zones ?? [], heart: live.heartRateBpm, zone: live.zoneIndex)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).allowsHitTesting(openZones != nil).accessibilityHint("Ouvre les zones cardiaques")
            }
        }
    }
}

/// Intensité du moment, d'après la zone cardiaque : cinq segments et un repère à la FC actuelle.
struct IntensityGauge: View {
    let zones: [HeartRateZone]
    let heart: Double?
    let zone: Int?

    static func name(_ zone: Int?) -> String {
        switch zone {
        case 1: "Légère"
        case 2: "Modérée"
        case 3: "Soutenue"
        case 4: "Élevée"
        case 5: "Maximale"
        default: "--"
        }
    }

    /// Position de la FC sur la jauge, de 0 à 1 : chaque zone occupe un cinquième.
    private var position: Double? {
        guard let index = zones.firstIndex(where: { $0.index == zone }), let inside = Self.inside(zones, heart: heart, zone: zone) else { return nil }
        return (Double(index) + inside) / Double(zones.count)
    }

    /// Place de la FC dans sa zone, de 0 (entrée) à 1 (sortie).
    static func inside(_ zones: [HeartRateZone], heart: Double?, zone: Int?) -> Double? {
        guard let heart, let zone, let index = zones.firstIndex(where: { $0.index == zone }) else { return nil }
        let upper = zones[index].upperBoundBpm, lower = index > 0 ? zones[index - 1].upperBoundBpm : upper - 40
        return upper > lower ? min(1, max(0, (heart - lower) / (upper - lower))) : 0.5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("INTENSITÉ").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(Self.name(zone)).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(WatchTheme.zone(zone))
            }
            GeometryReader { area in
                HStack(spacing: 3) {
                    ForEach(zones, id: \.index) { item in
                        Capsule().fill(WatchTheme.zone(item.index).opacity(item.index == zone ? 1 : 0.35))
                    }
                }
                .frame(height: 9).frame(maxHeight: .infinity)
                if let position {
                    Circle().fill(.white).stroke(.black, lineWidth: 2).frame(width: 15, height: 15)
                        .position(x: min(area.size.width - 7.5, max(7.5, area.size.width * position)), y: area.size.height / 2)
                        .animation(.smooth, value: position)
                }
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(zone.map { "Intensité \(Self.name($0).lowercased()), zone \($0)" } ?? "Intensité en attente de la fréquence cardiaque")
    }
}

struct ZoneBadge: View {
    let zone: Int?
    let size: CGFloat
    var body: some View {
        if let zone {
            Text("Z\(zone)").font(.system(size: size * 0.6, weight: .bold, design: .rounded)).foregroundStyle(.black)
                .padding(.horizontal, size * 0.26).frame(height: size * 0.84)
                .background(WatchTheme.zone(zone), in: Capsule())
                .accessibilityLabel("Zone cardiaque \(zone)")
        }
    }
}

/// Les cinq zones et le temps passé dans chacune, puis les données choisies.
struct HeartZonesPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let metrics: [WatchMetric]
    var last: SessionSplit?

    var body: some View {
        let live = engine.liveMetrics, session = engine.currentSession
        let zones = session?.heartRateZones.zones ?? []
        let seconds = session.map(MetricRow.zone_seconds) ?? [:]
        GeometryReader { area in
            let size = min(area.size.height / 5.2, area.size.width / 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    ForEach(zones, id: \.index) { zone in
                        let active = zone.index == live.zoneIndex
                        VStack(spacing: 2) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7).fill(WatchTheme.zone(zone.index).opacity(active ? 1 : 0.25))
                                    .brightness(active ? 0.08 : 0)
                                    .shadow(color: active ? WatchTheme.zone(zone.index).opacity(0.8) : .clear, radius: 5)
                                Text("Z\(zone.index)").font(.system(size: active ? 17 : 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(active ? .black : .white.opacity(0.6))
                            }
                            .frame(height: area.size.height * 0.2)
                            .overlay { if active { cursor(zones) } }
                            Text(WorkoutClock.text(seconds[zone.index] ?? 0, precise: false))
                                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(active ? .white : .white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(width: max(0, area.size.width - 12) * (active ? 0.32 : live.zoneIndex == nil ? 0.2 : 0.17))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Zone \(zone.index)\(active ? ", actuelle" : "") : \(Formatters.duration_string(seconds: seconds[zone.index] ?? 0))")
                    }
                }
                .padding(.top, 9)
                ForEach(metrics) { MetricRow(metric: $0, size: size, last: last, showsZone: false).frame(maxHeight: .infinity) }
            }
        }
    }

    /// Repère blanc au-dessus de la zone en cours ; il avance avec la FC, de l'entrée à la sortie de la zone.
    private func cursor(_ zones: [HeartRateZone]) -> some View {
        let live = engine.liveMetrics
        let inside = IntensityGauge.inside(zones, heart: live.heartRateBpm, zone: live.zoneIndex) ?? 0.5
        return GeometryReader { area in
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 11)).foregroundStyle(.white)
                .shadow(color: .black, radius: 1)
                .position(x: 6 + (area.size.width - 12) * inside, y: -4)
                .animation(.smooth, value: inside)
        }
    }
}

/// Courbe des trente dernières minutes, axe des valeurs à droite comme dans l'app Exercice.
private struct RecentChart: View {
    struct Dot: Identifiable { let id: Int; let date: Date; let value: Double; let run: Int }
    let dots: [Dot]
    let color: Color
    /// Écart minimal affiché, pour ne pas transformer un terrain plat en montagne.
    let span: Double
    let unit: String
    let empty: String

    /// Au plus une centaine de points, avec une coupure à chaque interruption de la mesure.
    static func dots(_ samples: [(Date, Double)], gap: TimeInterval = 60) -> [Dot] {
        let recent = samples.filter { $0.0 >= Date().addingTimeInterval(-1_800) }, step = max(1, recent.count / 100)
        var result: [Dot] = [], run = 0, last: Date?
        for index in recent.indices where index % step == 0 || index == recent.count - 1 {
            if let last, recent[index].0.timeIntervalSince(last) > gap + Double(step) * 5 { run += 1 }
            last = recent[index].0
            result.append(Dot(id: index, date: recent[index].0, value: recent[index].1, run: run))
        }
        return result
    }

    var body: some View {
        if dots.count > 1, let low = dots.map(\.value).min(), let high = dots.map(\.value).max() {
            let middle = (low + high) / 2, half = max(span, high - low) * 0.6
            Chart(dots) { dot in
                AreaMark(x: .value("Heure", dot.date), yStart: .value("Base", middle - half), yEnd: .value(unit, dot.value),
                         series: .value("Partie", dot.run))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.55), color.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Heure", dot.date), y: .value(unit, dot.value), series: .value("Partie", dot.run))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .chartYScale(domain: (middle - half)...(middle + half))
            .chartXAxis {
                // En dessous de dix minutes, les heures affichées se répéteraient.
                AxisMarks(values: .automatic(desiredCount: dots[dots.count - 1].date.timeIntervalSince(dots[0].date) < 600 ? 0 : 3)) {
                    AxisValueLabel(format: .dateTime.hour().minute()).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: low == high ? [low] : [low, high]) { mark in
                    AxisGridLine().foregroundStyle(.white.opacity(0.2))
                    AxisValueLabel { if let value = mark.as(Double.self) { Text(WatchTheme.number(value)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.8)) } }
                }
            }
            .accessibilityLabel("Trente dernières minutes, de \(WatchTheme.number(low)) à \(WatchTheme.number(high)) \(unit)")
        } else {
            Text(empty).font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    init(_ samples: [(Date, Double)], color: Color, span: Double, unit: String, empty: String) {
        dots = Self.dots(samples)
        self.color = color; self.span = span; self.unit = unit; self.empty = empty
    }
}

/// Profil du terrain, puis les données choisies.
struct ElevationPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let metrics: [WatchMetric]
    var last: SessionSplit?

    var body: some View {
        GeometryReader { area in
            let size = min(area.size.height / 5.2, area.size.width / 5)
            VStack(alignment: .leading, spacing: 2) {
                RecentChart((engine.currentSession?.gpsPoints ?? []).filter(\.hasValidAltitude).map { ($0.timestamp, $0.altitude) },
                            color: WatchTheme.elevation, span: 10, unit: "mètres", empty: "Le profil apparaît dès que l’altitude est mesurée.")
                    .frame(height: area.size.height * 0.5)
                ForEach(metrics) { MetricRow(metric: $0, size: size, last: last).frame(maxHeight: .infinity) }
            }
        }
    }
}

/// Courbe de puissance, puis les données choisies.
struct PowerPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let metrics: [WatchMetric]
    var last: SessionSplit?

    var body: some View {
        let samples = engine.currentSession?.powerSamples ?? []
        GeometryReader { area in
            let size = min(area.size.height / 5.2, area.size.width / 5)
            VStack(alignment: .leading, spacing: 2) {
                RecentChart(samples.map { ($0.timestamp, $0.value) }, color: WatchTheme.power, span: 40, unit: "watts",
                            empty: engine.isIndoor ? "Aucune puissance mesurée sur tapis pour l’instant." : "La puissance apparaît après quelques foulées.")
                    .frame(height: area.size.height * 0.5)
                ForEach(metrics) { MetricRow(metric: $0, size: size, last: last).frame(maxHeight: .infinity) }
            }
        }
    }
}
