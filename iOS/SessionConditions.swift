import SwiftUI
import iWorkoutShared

// Conditions de la séance : ciel, vent subi, air et pollens.

/// Icône du ciel sans pastille : chaque élément a sa couleur, assez foncée sur fond clair et
/// assez claire sur fond sombre pour se détacher seule.
struct WeatherGlyph: View {
    let symbol: String

    private static let sun = IWTheme.dynamic(light: 0xF59E0B, dark: 0xFFC53D)
    private static let cloud = IWTheme.dynamic(light: 0x7E90AA, dark: 0xD5DFEC)
    private static let water = IWTheme.dynamic(light: 0x2F80ED, dark: 0x64B5FF)
    private static let moon = IWTheme.dynamic(light: 0x6D6AD8, dark: 0xB9B7FF)

    /// Couleurs dans l'ordre des couches du symbole.
    private var layers: (Color, Color, Color) {
        switch symbol {
        case "sun.max.fill": (Self.sun, Self.sun, Self.sun)
        case "moon.stars.fill": (Self.moon, Self.sun, Self.moon)
        case "cloud.sun.fill": (Self.cloud, Self.sun, Self.sun)
        case "cloud.moon.fill": (Self.cloud, Self.moon, Self.moon)
        case "cloud.bolt.rain.fill": (Self.cloud, Self.sun, Self.water)
        case "thermometer.medium": (Self.water, Self.cloud, Self.cloud)
        default: (Self.cloud, Self.water, Self.water)
        }
    }

    var body: some View {
        Image(systemName: symbol).symbolRenderingMode(.palette)
            .foregroundStyle(layers.0, layers.1, layers.2)
            .accessibilityHidden(true)
    }
}

// MARK: - Vent

/// Temps couru avec le vent de face ou de côté, comparé au vent dans le dos.
struct WindExposureRow: View {
    let exposure: WindExposure
    static let facingColor = IWTheme.metricPace
    static let behindColor = IWTheme.metricElevation

    private func share(_ seconds: Double) -> String { Formatters.number_string(seconds / exposure.total * 100, decimals: 0) + tr(" %") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(tr("Vent de face ou en partie"), systemImage: "wind").foregroundStyle(IWTheme.textSecondary)
                Spacer(minLength: 8)
                Text(Formatters.duration_string(seconds: exposure.facing)).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .font(.subheadline)
            GeometryReader { area in
                HStack(spacing: 2) {
                    if exposure.facing > 0 {
                        Self.facingColor.frame(width: exposure.behind > 0 ? max(4, (area.size.width - 2) * exposure.facingShare) : nil)
                    }
                    if exposure.behind > 0 { Self.behindColor }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8).accessibilityHidden(true)
            HStack {
                key(tr("De face ou de côté"), share(exposure.facing), Self.facingColor)
                Spacer(minLength: 8)
                key(tr("Dans le dos"), share(exposure.behind), Self.behindColor)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wind-exposure")
    }

    private func key(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(title) \(value)").font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
        }
    }
}

// MARK: - Air et pollens

extension AirQualityLevel {
    var color: Color {
        switch self {
        case .good: IWTheme.metricElevation
        case .fair: IWTheme.metricCadence
        case .moderate: IWTheme.zoneColors[3]
        case .poor: IWTheme.metricPace
        case .veryPoor: IWTheme.metricHeartRate
        case .extremelyPoor: IWTheme.metricPower
        }
    }
}

extension PollenLevel {
    var color: Color {
        switch self {
        case .none: IWTheme.zoneColors[0]
        case .low: IWTheme.metricElevation
        case .moderate: IWTheme.zoneColors[3]
        case .high: IWTheme.metricHeartRate
        case .veryHigh: IWTheme.metricPower
        }
    }
}

extension AirSnapshot {
    /// Résumé d'une ligne, pour l'en-tête d'une séance.
    var headline: String? {
        let air = quality.map { tr("Air \($0.label.lowercased())") }
        let pollen = worstPollen.map { worst in
            worst.level == .none ? tr("pas de pollen") : tr("pollen \(worst.level.label.lowercased()) (\(worst.species.label.lowercased()))")
        }
        let parts = [air, pollen].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Niveau sur une échelle : autant de cases que de paliers, remplies jusqu'au palier atteint.
private struct LevelScale: View {
    let level: Int
    let count: Int
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index < level ? color : IWTheme.separator).frame(height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}

struct AirPanel: View {
    let air: AirSnapshot

    private var pollutants: [(String, String)] {
        [("PM2,5", air.fineParticles), ("PM10", air.coarseParticles), ("NO₂", air.nitrogenDioxide), (tr("Ozone"), air.ozone)].compactMap { name, value in
            value.map { (name, Formatters.number_string($0, decimals: 0)) }
        }
    }

    var body: some View {
        OverviewPanel {
            Label(tr("Air et pollens"), systemImage: "allergens").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                .accessibilityAddTraits(.isHeader)
            if let quality = air.quality, let index = air.europeanAQI {
                measure(tr("Qualité de l’air"), quality.label, tr("indice \(Formatters.number_string(index, decimals: 0))"),
                        level: quality.rawValue + 1, count: AirQualityLevel.allCases.count, color: quality.color)
            }
            if !pollutants.isEmpty {
                HStack(alignment: .top) {
                    ForEach(pollutants, id: \.0) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.1).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                            Text(item.0).font(.caption).foregroundStyle(IWTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(tr("microgrammes par mètre cube"))
                    }
                }
            }
            Divider()
            pollen
            Text(tr(grouped: "Estimations du modèle européen Copernicus, par Open-Meteo, à \(air.observedAt.text(date: .omitted, time: .shortened)). Polluants en µg/m³, pollens en grains/m³. Le niveau de pollen suit la moyenne du jour."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-card-air")
    }

    @ViewBuilder private var pollen: some View {
        let present = air.species.filter { $0.level != .none }, absent = air.species.filter { $0.level == .none }
        if !air.hasPollen {
            Text(tr("Pollens : aucune donnée pour cette date ou ce lieu.")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
        } else if present.isEmpty {
            Label(tr("Aucun pollen dans l’air ce jour-là"), systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(IWTheme.textPrimary)
        } else {
            ForEach(present, id: \.species) { item in
                measure(item.species.label, item.level.label, grains(item.pollen.hour), level: item.level.rawValue, count: 4, color: item.level.color, guide: .pollen)
            }
            if !absent.isEmpty {
                Text(tr(grouped: "Absents : \(absent.map { $0.species.label.lowercased() }.joined(separator: ", ")).")).font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private func grains(_ value: Double) -> String {
        value > 0 && value < 1 ? tr("< 1 grain/m³") : Formatters.number_string(value, decimals: 0) + tr(" grains/m³")
    }

    private func measure(_ title: String, _ label: String, _ value: String, level: Int, count: Int, color: Color, guide: MetricGuide? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(title).foregroundStyle(IWTheme.textSecondary)
                    GuideDot(title: title, value: label, guide: guide)
                }
                Spacer(minLength: 4)
                Text(label).fontWeight(.semibold).foregroundStyle(IWTheme.textPrimary)
                Text(value).font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
            .font(.subheadline)
            LevelScale(level: level, count: count, color: color).iw_draw()
        }
        .accessibilityElement(children: .combine)
    }
}
