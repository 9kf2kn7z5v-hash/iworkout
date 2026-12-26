import SwiftUI

/// Tokens graphiques centralisés de l'identité iWorkout (IW-UI-01).
/// Les couleurs viennent du thème choisi (`AppPalette`).
/// Toutes les couleurs sont dynamiques (modes clair et sombre) et les
/// dimensions/typographies font référence à la charte IW-UI-01.
enum IWTheme {

    // MARK: - Palette

    /// Couleur dynamique construite à partir de deux valeurs hexa (clair/sombre).
    static func dynamic(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return hex(dark)
            }
            return hex(light)
        })
    }

    private static func hex(_ value: UInt) -> UIColor {
        // Gamut large des écrans d'iPhone : les teintes vives y gardent toute leur force.
        UIColor(
            displayP3Red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    /// Fond des blocs posés dans une carte, et de l'écran en design simple.
    static var background: Color { choice(colors.background, Glass.block) }
    /// Surface des cartes.
    static var surface: Color { isUnifiedInk ? inkCard : choice(colors.surface, Glass.surface) }
    /// Ligne d'une liste ou d'un formulaire.
    static var row: Color { isUnifiedInk ? inkCard : choice(colors.surface, Glass.row) }
    static var textPrimary: Color { colors.text }
    /// Sur le verre, le texte secondaire reste plus dense pour garder son contraste.
    static var textSecondary: Color { choice(colors.secondary, colors.glassSecondary) }
    static var accent: Color { colors.accent }
    /// Texte posé sur l'accent.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x10131A)
    static var separator: Color { choice(colors.separator, colors.glassSeparator) }
    /// Formes très arrondies, liseré et ombre légère : design liquide et thème Orchidée.
    static var isSoft: Bool { isLiquid || AppLook.shared.palette == .orchidee }

    /// Thème Encre : lettres à empattements, lignes de relief et quadrillage.
    static var isEditorial: Bool { AppLook.shared.palette == .encre }
    /// Dessin des chiffres mis en avant.
    static var numbers: Font.Design { isEditorial ? .serif : .rounded }
    /// Le fond est un dessin, pas une couleur unie.
    static var hasBackdrop: Bool { isLiquid || isEditorial || colors.wash != nil }

    // Couleurs sémantiques des métriques (contrastes adaptés aux deux modes).

    /// Distance : l'accent du thème.
    static var metricDistance: Color { accent }
    /// Allure : orange.
    static let metricPace = dynamic(light: 0xC2620A, dark: 0xFFB454)
    /// Fréquence cardiaque : rouge.
    static let metricHeartRate = dynamic(light: 0xDC2626, dark: 0xF87171)
    /// Puissance : violet.
    static let metricPower = dynamic(light: 0x7C3AED, dark: 0xA78BFA)
    /// Cadence : turquoise.
    static let metricCadence = dynamic(light: 0x0D9488, dark: 0x2DD4BF)
    /// Altimétrie : vert.
    static let metricRain = dynamic(light: 0x2563EB, dark: 0x60A5FA)
    static let metricElevation = dynamic(light: 0x16A34A, dark: 0x4ADE80)

    /// Couleurs des zones cardiaques Z1→Z5, communes à tous les écrans. Écarts vérifiés en
    /// vision normale et daltonienne ; le libellé « Z1…Z5 » accompagne toujours la couleur.
    static let zoneColors: [Color] = [
        dynamic(light: 0x6B7280, dark: 0x9CA3AF),
        dynamic(light: 0x2F7CF0, dark: 0x4C8DF5),
        dynamic(light: 0x0F9D7A, dark: 0x17A98A),
        dynamic(light: 0xD98A00, dark: 0xD08A12),
        dynamic(light: 0xC62839, dark: 0xE5535F)
    ]

    /// Séries comparées : fond (42 jours) et fatigue (7 jours).
    static var seriesFitness: Color { metricDistance }
    static let seriesFatigue = dynamic(light: 0xC2620A, dark: 0xD98828)
    /// Répartition d'intensité : facile, modérée, élevée.
    static let intensityColors: [Color] = [zoneColors[1], zoneColors[3], zoneColors[4]]

    // MARK: - Dimensions (densité IW-UI-01-C02 : interface plus compacte)

    /// Marges horizontales des écrans.
    static let marginH: CGFloat = 14
    /// Espacement entre sections.
    static let sectionSpacing: CGFloat = 14
    /// Espacement entre éléments (cartes, colonnes, blocs internes).
    static let cardSpacing: CGFloat = 8
    /// Padding interne des cartes.
    static var cardPadding: CGFloat { isSoft ? 14 : 12 }
    /// Arrondi des cartes.
    static var cardCornerRadius: CGFloat { isSoft ? 20 : 12 }
    /// Arrondi d'un bloc posé dans une carte.
    static var tileCornerRadius: CGFloat { isSoft ? 12 : 10 }
    /// Arrondi des panneaux de la page de séance.
    static var panelCornerRadius: CGFloat { isSoft ? 20 : 16 }
    /// Arrondi des boutons.
    static let buttonCornerRadius: CGFloat = 12
    /// Zone tactile minimale (conservée quelle que soit la densité).
    static let touchTarget: CGFloat = 44

    // MARK: - Typographie
    // Styles de texte du système : mêmes tailles que la charte au réglage par
    // défaut, et elles suivent la taille de texte choisie dans Réglages.

    /// Valeur principale.
    static func heroValue() -> Font {
        Font.system(.title, design: IWTheme.numbers, weight: .bold).monospacedDigit()
    }

    /// Valeur d'une carte métrique.
    static func cardValue() -> Font {
        Font.system(.title3, design: IWTheme.numbers, weight: .semibold).monospacedDigit()
    }

    /// Valeur secondaire.
    static func secondaryValue() -> Font {
        Font.system(.title3, design: IWTheme.numbers, weight: .medium).monospacedDigit()
    }

    /// Titre de section.
    static func sectionTitle() -> Font {
        Font.callout.weight(.semibold)
    }

    /// Libellé.
    static func label() -> Font {
        Font.caption
    }

    /// Libellé appuyé.
    static func labelMedium() -> Font {
        Font.footnote.weight(.medium)
    }
}

/// Arrière-plan standard d'un écran (fond général + respect des safe areas).
extension View {
    /// Applique le fond général de l'application sur toute la surface.
    func screen_background() -> some View {
        background { if IWTheme.hasBackdrop { LiquidBackdrop() } else { IWTheme.background.ignoresSafeArea() } }
    }
}

/// Retour tactile des cartes ouvrant une page.
struct IWCardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: configuration.isPressed)
    }
}
