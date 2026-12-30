import SwiftUI
import iWorkoutShared

/// Les cinq zones cardiaques pendant l'exercice : la zone en cours ressort, chacune porte son temps, et la
/// barre du dessous compare ces temps. Dessinée par la montre et par son aperçu dans les réglages de l'iPhone.
struct HeartZonesStrip: View {
    let zones: [HeartRateZone]
    /// Zone en cours, nil sans fréquence cardiaque.
    let current: Int?
    let heart: Double?
    let seconds: [Int: Double]
    let width: CGFloat
    let blockHeight: CGFloat

    nonisolated static func color(_ index: Int?) -> Color {
        switch index {
        case 1: Color(red: 0.24, green: 0.6, blue: 1)
        case 2: Color(red: 0.2, green: 0.86, blue: 0.86)
        case 3: Color(red: 0.5, green: 0.92, blue: 0.28)
        case 4: Color(red: 1, green: 0.62, blue: 0.1)
        case 5: Color(red: 1, green: 0.27, blue: 0.42)
        default: .gray
        }
    }

    /// Place de la FC dans sa zone, de 0 (entrée) à 1 (sortie).
    static func inside(_ zones: [HeartRateZone], heart: Double?, zone: Int?) -> Double? {
        guard let heart, let zone, let index = zones.firstIndex(where: { $0.index == zone }) else { return nil }
        let upper = zones[index].upperBoundBpm, lower = index > 0 ? zones[index - 1].upperBoundBpm : upper - 40
        return upper > lower ? min(1, max(0, (heart - lower) / (upper - lower))) : 0.5
    }

    private static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds)), minutes = total / 60 % 60, rest = total % 60
        return total >= 3_600 ? String(format: "%d:%02d:%02d", total / 3_600, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    private var total: Double { zones.reduce(0) { $0 + max(0, seconds[$1.index] ?? 0) } }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) { ForEach(zones, id: \.index) { block($0) } }.padding(.top, 9)
            shares
        }
        .frame(width: max(0, width))
    }

    private func block(_ zone: HeartRateZone) -> some View {
        let active = zone.index == current, time = seconds[zone.index] ?? 0
        return VStack(spacing: 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Self.color(zone.index).opacity(active ? 1 : 0.25))
                    .brightness(active ? 0.08 : 0)
                    .shadow(color: active ? Self.color(zone.index).opacity(0.8) : .clear, radius: 5)
                Text("Z\(zone.index)").font(.system(size: active ? 17 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(active ? .black : .white.opacity(0.6))
            }
            .frame(height: blockHeight)
            .overlay { if active { cursor } }
            Text(Self.clock(time))
                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(active ? .white : .white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(width: max(0, width - 12) * (active ? 0.32 : current == nil ? 0.2 : 0.17))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(grouped: "Zone \(zone.index)\(active ? tr(", actuelle") : "") : \(Formatters.duration_string(seconds: time))\(total > 0 ? tr(", \(Int((100 * time / total).rounded())) % du temps") : "")"))
    }

    /// Part de chaque zone dans le temps mesuré.
    private var shares: some View {
        let known = zones.filter { (seconds[$0.index] ?? 0) > 0 }, room = max(0, width - CGFloat(max(0, known.count - 1)) * 1.5)
        return HStack(spacing: 1.5) {
            if known.isEmpty { Rectangle().fill(.white.opacity(0.15)) }
            ForEach(known, id: \.index) { zone in
                Rectangle().fill(Self.color(zone.index)).frame(width: room * (seconds[zone.index] ?? 0) / max(1, total))
            }
        }
        .frame(height: 5).clipShape(Capsule()).accessibilityHidden(true)
    }

    /// Repère blanc au-dessus de la zone en cours ; il avance avec la FC, de l'entrée à la sortie de la zone.
    private var cursor: some View {
        let inside = Self.inside(zones, heart: heart, zone: current) ?? 0.5
        return GeometryReader { area in
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 11)).foregroundStyle(.white)
                .shadow(color: .black, radius: 1)
                .position(x: 6 + (area.size.width - 12) * inside, y: -4)
                .animation(.smooth, value: inside)
        }
    }
}
