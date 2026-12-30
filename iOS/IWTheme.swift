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

    static var colors: AppPalette.Colors { AppLook.shared.palette.colors }
    static var isLiquid: Bool { AppLook.shared.design == .liquid }
    /// Bloc posé dans une carte : un voile du texte, juste assez pour délimiter une zone.
    static var tile: Color { colors.text.opacity(0.045) }
    /// Rail d'une jauge ou d'un choix.
    static var track: Color { colors.text.opacity(0.08) }
    /// Surface des cartes, lignes d'une liste ou d'un formulaire.
    static var surface: Color { colors.surface }
    static var row: Color { isLiquid ? colors.surface.opacity(0.72) : colors.surface }
    static var textPrimary: Color { colors.text }
    static var textSecondary: Color { colors.secondary }
    /// Repères facultatifs (« i », flèches) : présents, jamais au premier plan.
    static var textFaint: Color { colors.secondary.opacity(0.7) }
    static var accent: Color { colors.accent }
    /// Texte posé sur l'accent.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x10131A)
    static var separator: Color { colors.separator }
    /// Lettres à empattements.
    static var isEditorial: Bool { AppLook.shared.palette == .encre }
    /// Dessin des chiffres mis en avant.
    static var numbers: Font.Design { isEditorial ? .serif : .rounded }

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
    static let marginH: CGFloat = 16
    /// Espacement entre sections.
    static let sectionSpacing: CGFloat = 16
    /// Espacement entre éléments (cartes, colonnes, blocs internes).
    static let cardSpacing: CGFloat = 10
    /// Padding interne des cartes.
    static let cardPadding: CGFloat = 16
    /// Arrondi des cartes et des panneaux.
    static let cardCornerRadius: CGFloat = 24
    /// Arrondi d'un bloc posé dans une carte : concentrique avec elle.
    static let tileCornerRadius: CGFloat = 14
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

extension View {
    /// Fond général de l'app, sur toute la surface de l'écran.
    func screen_background() -> some View { background { Backdrop() } }
}
