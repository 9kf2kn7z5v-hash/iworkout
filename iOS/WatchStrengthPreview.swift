import SwiftUI
import iWorkoutShared

/// Aperçu des deux écrans de musculation de la montre, avec des valeurs d'exemple.
struct WatchStrengthPreview: View {
    @Environment(PhoneAppModel.self) private var model
    @AppStorage(Mannequin.key) private var stored = ""
    let screen: WatchScreen
    /// Zones de l'utilisateur : la FC d'exemple tombe dans la sienne.
    let zones: HeartRateZones

    private static let heart = 128.0
    private static let red = Color(red: 0.98, green: 0.15, blue: 0.36)
    private var zone: Int { zones.zone_index(for_bpm: Self.heart) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: WorkoutSport.strength.symbol).foregroundStyle(.green)
                Spacer()
                Text("10:09").foregroundStyle(.white)
            }
            .font(.system(size: 13, weight: .semibold))
            if screen.kind == .sets { sets } else { intensity }
        }
        .foregroundStyle(.white)
        .padding(16).frame(width: 178, height: 216)
        .background(.black, in: RoundedRectangle(cornerRadius: 40))
        .overlay(RoundedRectangle(cornerRadius: 40).strokeBorder(Color(white: 0.35), lineWidth: 5))
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr(grouped: "Aperçu de l’écran « \(screen.title) »"))
        .accessibilityValue((screen.metrics.map(\.title) + screen.kind.parts.filter(screen.shows).map(\.title)).joined(separator: ", "))
        .accessibilityIdentifier("watch-preview")
    }

    // MARK: - Séries

    @ViewBuilder private var sets: some View {
        HStack(spacing: 4) {
            Text(Muscle.chest.title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(Muscle.chest.color).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if let first = screen.metrics.first { chip(first, 14).fixedSize() }
        }
        if screen.metrics.count > 1 {
            HStack(spacing: 4) {
                ForEach(Array(screen.metrics.dropFirst().enumerated()), id: \.element) { index, metric in
                    if index > 0 { Spacer(minLength: 0) }
                    chip(metric, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr(grouped: "\(10) rép."))
                Text("50 kg")
            }
            .font(.system(size: 20, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.leading, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 12))
            if screen.shows(.figure) { figure }
        }
        Text(tr("Lancer la série \("4/5")")).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 34).background(.green, in: Capsule())
    }

    /// Buste, muscle du jour en rouge, comme sur la montre.
    private var figure: some View {
        GeometryReader { area in
            let whole = area.size.height / 0.45
            MannequinView(view: .init(kind: MuscleFigure.kind(stored, model.settings), back: false), muscles: [.chest: 1])
                .frame(width: whole * MannequinArt.aspect, height: whole)
        }
        .aspectRatio(MannequinArt.aspect / 0.45, contentMode: .fit).frame(maxWidth: 52).clipped()
    }

    // MARK: - Intensité

    @ViewBuilder private var intensity: some View {
        let others = screen.metrics.dropFirst()
        if let first = screen.metrics.first { chip(first, 30) }
        HStack(spacing: 10) {
            if screen.shows(.rings) { rings(64) }
            VStack(alignment: .leading, spacing: 6) { ForEach(Array(others), id: \.self) { chip($0, 21) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        if screen.shows(.gauge) {
            HStack(spacing: 3) {
                ForEach(zones.zones, id: \.index) { item in
                    Capsule().fill(HeartZonesStrip.color(item.index).opacity(item.index == zone ? 1 : 0.35)).frame(height: 8)
                }
            }
        }
    }

    private func rings(_ side: CGFloat) -> some View {
        let width = side * 0.12
        return ZStack {
            ForEach(Array([(Self.red, 0.68), (.green, 1), (.cyan, 0.58)].enumerated()), id: \.offset) { index, ring in
                let size = side - width - CGFloat(index) * width * 2.4
                Circle().stroke(ring.0.opacity(0.25), lineWidth: width).frame(width: size, height: size)
                Circle().trim(from: 0, to: ring.1).rotation(.degrees(-90)).stroke(ring.0, style: StrokeStyle(lineWidth: width, lineCap: .round)).frame(width: size, height: size)
            }
        }
        .frame(width: side, height: side)
    }

    /// Une donnée et le signe qui la nomme.
    @ViewBuilder private func chip(_ metric: WatchMetric, _ size: CGFloat) -> some View {
        let value = metric == .heart ? "128" : metric == .averageHeart ? "119" : metric == .moveRing ? "68 %" : WatchScreenPreview.sample(metric).0
        if metric == .rings { rings(size * 1.4) } else {
            HStack(spacing: 3) {
                if metric == .moveRing { Circle().strokeBorder(Self.red, lineWidth: 2.5).frame(width: size * 0.7, height: size * 0.7) }
                Text(value + (metric == .volume ? " kg" : "")).font(.system(size: size, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(metric == .elapsed ? .yellow : metric == .moveRing ? Self.red : .white)
                switch metric {
                case .heart, .averageHeart: Image(systemName: "heart.fill").font(.system(size: size * 0.6)).foregroundStyle(.red)
                case .calories: Image(systemName: "flame.fill").font(.system(size: size * 0.6)).foregroundStyle(.orange)
                case .sets, .reps: Image(systemName: metric.symbol).font(.system(size: size * 0.6, weight: .semibold)).foregroundStyle(metric == .sets ? .green : .cyan)
                case .zoneTime:
                    Text("Z\(zone)").font(.system(size: size * 0.55, weight: .bold, design: .rounded)).foregroundStyle(.black)
                        .padding(.horizontal, 4).background(HeartZonesStrip.color(zone), in: Capsule())
                default: EmptyView()
                }
            }
            .lineLimit(1)
        }
    }
}
