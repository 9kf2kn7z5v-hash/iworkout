import SwiftUI
import iWorkoutShared

/// Mannequin choisi sur l'iPhone, muscles travaillés en rouge.
struct WatchFigure: View {
    @Environment(WorkoutEngine.self) private var engine
    let muscles: [Muscle]
    var back = false
    /// Ne montre que la moitié du corps qui porte les muscles, pour qu'ils restent lisibles.
    var isZoomed = false

    /// Muscles qui se voient mieux de dos.
    static func isBack(_ muscle: Muscle) -> Bool { [.back, .triceps, .glutes, .hamstrings, .calves].contains(muscle) }

    /// Part du mannequin affichée, de 0 à 1 en hauteur : corps entier, buste ou jambes.
    private var span: ClosedRange<Double> {
        guard isZoomed else { return 0...1 }
        return !muscles.isEmpty && muscles.allSatisfy { Muscle.lower.contains($0) } ? 0.4...0.86 : 0...0.45
    }

    var body: some View {
        let kind = Mannequin(rawValue: engine.mannequin) ?? .male, span = self.span, part = span.upperBound - span.lowerBound
        GeometryReader { area in
            let whole = area.size.height / part
            MannequinView(view: .init(kind: kind, back: back), muscles: Dictionary(uniqueKeysWithValues: Set(muscles).map { ($0, 1) }))
                .frame(width: whole * MannequinArt.aspect, height: whole)
                .offset(y: -whole * span.lowerBound)
        }
        .aspectRatio(MannequinArt.aspect / part, contentMode: .fit)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Muscle en gros plan, du côté où il se voit.
struct MuscleCloseUp: View {
    let muscle: Muscle
    var body: some View { WatchFigure(muscles: [muscle], back: WatchFigure.isBack(muscle), isZoomed: true) }
}

/// Force du signal GPS, en barres comme un réseau mobile.
struct SignalBars: View {
    /// De 0, en recherche, à 3.
    let level: Int
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...3, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 2).fill(bar <= level ? color : Color(white: 0.25)).frame(width: 6, height: 6 + CGFloat(bar) * 5)
            }
        }
        .accessibilityHidden(true)
    }
}
