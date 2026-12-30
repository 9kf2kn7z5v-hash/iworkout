import SwiftUI
import iWorkoutShared

/// Mannequin de face et de dos. Les muscles travaillés prennent leur couleur, plus soutenue quand ils
/// ont reçu plus de séries. Il montre le travail noté, pas une fatigue mesurée.
struct MuscleFigure: View {
    @Environment(PhoneAppModel.self) private var model
    @AppStorage(Mannequin.key) private var stored = ""
    let sets: [Muscle: Int]
    /// Muscles déclarés sans série notée : colorés de la même façon entre eux.
    var muscles: [Muscle] = []
    var height: CGFloat = 270
    /// Toucher un muscle le choisit.
    var select: ((Muscle) -> Void)? = nil

    /// Sans choix, le mannequin suit le sexe du profil.
    static func kind(_ stored: String, _ settings: AppSettings) -> Mannequin {
        Mannequin(rawValue: stored) ?? (settings.trimpGender == .female ? .female : .male)
    }

    var body: some View {
        let kind = Self.kind(stored, model.settings)
        HStack(spacing: 24) {
            side(tr("Face"), kind, back: false)
            side(tr("Dos"), kind, back: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Mannequin de face et de dos"))
        .accessibilityValue(shown.isEmpty ? tr("Aucun muscle") : shown.map { muscle in muscle.title + (sets[muscle].map { ", " + StrengthText.sets($0) } ?? "") }.joined(separator: ". "))
        .accessibilityIdentifier("mannequin-" + kind.rawValue)
    }

    private var shown: [Muscle] { Muscle.allCases.filter { (sets[$0] ?? 0) > 0 || muscles.contains($0) } }

    private static func transform(_ size: CGSize) -> CGAffineTransform {
        CGAffineTransform(scaleX: size.width / MannequinShapes.size.width, y: size.height / (MannequinShapes.size.height + 6))
            .translatedBy(x: MannequinShapes.size.width / 2, y: 5)
    }

    private func side(_ title: String, _ kind: Mannequin, back: Bool) -> some View {
        let most = max(1, sets.values.max() ?? 1), worked = Set(shown)
        let size = CGSize(width: height * MannequinShapes.size.width / (MannequinShapes.size.height + 6), height: height)
        return VStack(spacing: 6) {
            Canvas { context, size in
                let scale = Self.transform(size), skin = IWTheme.textSecondary
                context.fill(MannequinShapes.body(kind).applying(scale), with: .color(skin.opacity(0.24)))
                // La tête recouvre le cou : un fond opaque évite une zone plus foncée.
                let head = MannequinShapes.head(kind).applying(scale)
                context.fill(head, with: .color(IWTheme.surface))
                context.fill(head, with: .color(skin.opacity(0.32)))
                context.fill(MannequinShapes.hair(kind, back: back).applying(scale), with: .color(skin.opacity(0.75)))
                for region in MannequinShapes.regions(kind, back: back) {
                    var color = skin.opacity(0.26)
                    if let muscle = region.muscle, worked.contains(muscle) {
                        color = muscle.color.opacity(sets[muscle].map { 0.55 + 0.45 * Double($0) / Double(most) } ?? 1)
                    }
                    context.fill(region.path.applying(scale), with: .color(color))
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                if let muscle = Self.muscle(at: tap.location, size, kind, back: back) { select?(muscle) }
            }, including: select == nil ? .subviews : .all)
            Text(title).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }

    /// Muscle touché, ou le plus proche à portée de doigt.
    static func muscle(at point: CGPoint, _ size: CGSize, _ kind: Mannequin, back: Bool) -> Muscle? {
        let place = point.applying(transform(size).inverted())
        let regions = MannequinShapes.regions(kind, back: back).filter { $0.muscle != nil }
        if let hit = regions.first(where: { $0.path.contains(place) }) { return hit.muscle }
        func distance(_ path: Path) -> Double {
            let box = path.boundingRect
            return hypot(max(box.minX - place.x, 0, place.x - box.maxX), max(box.minY - place.y, 0, place.y - box.maxY))
        }
        return regions.map { ($0.muscle, distance($0.path)) }.filter { $0.1 < 8 }.min { $0.1 < $1.1 }?.0
    }
}

/// Réglages : mannequin homme ou femme.
struct MannequinPicker: View {
    @Environment(PhoneAppModel.self) private var model
    @AppStorage(Mannequin.key) private var stored = ""

    var body: some View {
        Picker(tr("Mannequin"), selection: Binding(get: { MuscleFigure.kind(stored, model.settings) }, set: { kind in
            stored = kind.rawValue
            var settings = model.settings
            settings.mannequin = kind.rawValue
            model.save_settings(settings)
        })) {
            ForEach(Mannequin.allCases) { Text($0.title).tag($0) }
        }
        .accessibilityIdentifier("mannequin")
    }
}
