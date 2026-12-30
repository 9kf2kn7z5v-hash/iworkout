import SwiftUI
import iWorkoutShared

/// Mannequin de face et de dos. Les muscles travaillés passent au rouge, plus soutenu quand ils
/// ont reçu plus de séries. Il montre le travail noté, pas une fatigue mesurée.
struct MuscleFigure: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @AppStorage(Mannequin.key) private var stored = ""
    let sets: [Muscle: Int]
    /// Muscles déclarés sans série notée : colorés de la même façon entre eux.
    var muscles: [Muscle] = []
    var height: CGFloat = 290
    /// Toucher un muscle le choisit.
    var select: ((Muscle) -> Void)? = nil
    /// Muscles déjà allumés : ils s'allument l'un après l'autre quand le mannequin arrive à l'écran.
    @State private var lit = 0

    /// Sans choix, le mannequin suit le sexe du profil.
    static func kind(_ stored: String, _ settings: AppSettings) -> Mannequin {
        Mannequin(rawValue: stored) ?? (settings.trimpGender == .female ? .female : .male)
    }

    var body: some View {
        let kind = Self.kind(stored, model.settings), shown = self.shown
        HStack(spacing: 28) {
            side(tr("Face"), MannequinArt.View(kind: kind, back: false), shown)
            side(tr("Dos"), MannequinArt.View(kind: kind, back: true), shown)
        }
        .frame(maxWidth: .infinity)
        .on_sight { light_up(shown.count) }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: muscles) { _, _ in select != nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Mannequin de face et de dos"))
        .accessibilityValue(shown.isEmpty ? tr("Aucun muscle") : shown.map { muscle in muscle.title + (sets[muscle].map { ", " + StrengthText.sets($0) } ?? "") }.joined(separator: ". "))
        .accessibilityIdentifier("mannequin-" + kind.rawValue)
    }

    private var shown: [Muscle] { Muscle.allCases.filter { (sets[$0] ?? 0) > 0 || muscles.contains($0) } }

    private func light_up(_ count: Int) {
        guard !reduceMotion, count > 0 else { lit = Muscle.allCases.count; return }
        for rank in 1...count {
            withAnimation(.bouncy(duration: 0.5, extraBounce: 0.12).delay(0.08 * Double(rank))) { lit = rank == count ? Muscle.allCases.count : rank }
        }
    }

    private func side(_ title: String, _ view: MannequinArt.View, _ shown: [Muscle]) -> some View {
        let most = max(1, sets.values.max() ?? 1), visible = isPrinted || reduceMotion ? shown : Array(shown.prefix(lit))
        let strength = Dictionary(uniqueKeysWithValues: visible.map { muscle in (muscle, sets[muscle].map { 0.6 + 0.4 * Double($0) / Double(most) } ?? 1) })
        let size = CGSize(width: height * MannequinArt.aspect, height: height)
        return VStack(spacing: 8) {
            MannequinView(view: view, muscles: strength)
                .frame(width: size.width, height: size.height)
                .animation(reduceMotion ? nil : .bouncy(duration: 0.45), value: strength)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    if let muscle = MannequinArt.muscle(at: CGPoint(x: tap.location.x / size.width, y: tap.location.y / size.height), view) { select?(muscle) }
                }, including: select == nil ? .subviews : .all)
            Text(title).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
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
