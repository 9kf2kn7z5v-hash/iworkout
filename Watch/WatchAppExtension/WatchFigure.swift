import SwiftUI
import iWorkoutShared

/// Mannequin choisi sur l'iPhone, muscles travaillés en couleur.
struct WatchFigure: View {
    @Environment(WorkoutEngine.self) private var engine
    let muscles: [Muscle]
    var back = false
    /// Ne montre que la moitié du corps qui porte les muscles, pour qu'ils restent lisibles.
    var isZoomed = false

    /// Muscles qui se voient mieux de dos.
    static func isBack(_ muscle: Muscle) -> Bool { [.back, .triceps, .glutes, .hamstrings, .calves].contains(muscle) }

    /// Zone du dessin, dans le repère du mannequin : corps entier, buste ou jambes.
    private var frame: CGRect {
        guard isZoomed else { return CGRect(x: -43, y: -5, width: 86, height: 248) }
        let isLower = !muscles.isEmpty && muscles.allSatisfy { Muscle.lower.contains($0) }
        return isLower ? CGRect(x: -43, y: 96, width: 86, height: 146) : CGRect(x: -43, y: -5, width: 86, height: 128)
    }

    var body: some View {
        let kind = Mannequin(rawValue: engine.mannequin) ?? .male, frame = self.frame
        Canvas { context, size in
            let scale = CGAffineTransform(scaleX: size.width / frame.width, y: size.height / frame.height).translatedBy(x: -frame.minX, y: -frame.minY)
            context.fill(MannequinShapes.body(kind).applying(scale), with: .color(Color(white: 0.24)))
            context.fill(MannequinShapes.head(kind).applying(scale), with: .color(Color(white: 0.34)))
            context.fill(MannequinShapes.hair(kind, back: back).applying(scale), with: .color(Color(white: 0.6)))
            for region in MannequinShapes.regions(kind, back: back) {
                let color = region.muscle.flatMap { muscles.contains($0) ? $0.color : nil } ?? Color(white: 0.34)
                context.fill(region.path.applying(scale), with: .color(color))
            }
        }
        .aspectRatio(frame.width / frame.height, contentMode: .fit)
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
