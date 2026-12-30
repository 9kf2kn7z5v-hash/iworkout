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
                    ActivityRing(summary: reader.summary).frame(width: ring, height: ring).accessibilityLabel(tr("Anneaux d’activité du jour"))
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
                .buttonStyle(.plain).allowsHitTesting(openZones != nil).accessibilityHint(tr("Ouvre les zones cardiaques"))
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
        case 1: tr("Légère")
        case 2: tr("Modérée")
        case 3: tr("Soutenue")
        case 4: tr("Élevée")
        case 5: tr("Maximale")
        default: "--"
        }
    }

    /// Position de la FC sur la jauge, de 0 à 1 : chaque zone occupe un cinquième.
    private var position: Double? {
        guard let index = zones.firstIndex(where: { $0.index == zone }), let inside = HeartZonesStrip.inside(zones, heart: heart, zone: zone) else { return nil }
        return (Double(index) + inside) / Double(zones.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("INTENSITÉ")).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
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
        .accessibilityLabel(zone.map { tr("Intensité \(Self.name($0).lowercased()), zone \($0)") } ?? tr("Intensité en attente de la fréquence cardiaque"))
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
                .accessibilityLabel(tr(grouped: "Zone cardiaque \(zone)"))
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
                HeartZonesStrip(zones: zones, current: live.zoneIndex, heart: live.heartRateBpm, seconds: seconds,
                                width: area.size.width, blockHeight: area.size.height * 0.2)
                ForEach(metrics) { MetricRow(metric: $0, size: size, last: last, showsZone: false).frame(maxHeight: .infinity) }
            }
        }
    }
}

/// Les données choisies en haut, puis le profil du terrain sur le reste de l'écran.
struct ElevationPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let metrics: [WatchMetric]
    var last: SessionSplit?

    var body: some View {
        MetricsOverChart(metrics: metrics, last: last) {
            RecentChart((engine.currentSession?.gpsPoints ?? []).filter(\.hasValidAltitude).map { ($0.timestamp, $0.altitude) },
                        color: WatchTheme.elevation, span: 10, unit: tr("mètres"), empty: tr("Le profil apparaît dès que l’altitude est mesurée."))
        }
    }
}

/// Les données choisies en haut, puis la courbe de puissance.
struct PowerPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let metrics: [WatchMetric]
    var last: SessionSplit?

    var body: some View {
        MetricsOverChart(metrics: metrics, last: last) {
            RecentChart((engine.currentSession?.powerSamples ?? []).map { ($0.timestamp, $0.value) }, color: WatchTheme.power, span: 40, unit: tr("watts"),
                        empty: engine.isIndoor ? tr("Aucune puissance mesurée sur tapis pour l’instant.") : tr("La puissance apparaît après quelques foulées."))
        }
    }
}

/// Lignes serrées en haut, graphique dans toute la place restante.
private struct MetricsOverChart<Graph: View>: View {
    let metrics: [WatchMetric]
    var last: SessionSplit?
    @ViewBuilder let chart: Graph

    var body: some View {
        GeometryReader { area in
            let size = min(area.size.height / 5.2, area.size.width / 5)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(metrics) { MetricRow(metric: $0, size: size, last: last).frame(height: size * 1.12) }
                chart.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 5)
            }
        }
    }
}
