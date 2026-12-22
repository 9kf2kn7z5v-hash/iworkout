import SwiftUI

/// Tokens graphiques centralisés de l'identité iWorkout (IW-UI-01).
/// Palette sportive premium sobre : fond aéré, surfaces nettes, accent bleu.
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
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    /// Fond général de l'application (#F4F6F9 / #0D1117).
    static let background = dynamic(light: 0xF4F6F9, dark: 0x0D1117)
    /// Surface des cartes (#FFFFFF / #171D27).
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x171D27)
    /// Texte principal (#172033 / #F5F7FA).
    static let textPrimary = dynamic(light: 0x172033, dark: 0xF5F7FA)
    /// Texte secondaire (#627086 / #A6B0C0).
    static let textSecondary = dynamic(light: 0x627086, dark: 0xA6B0C0)
    /// Accent principal (#245EE8 / #7199FF).
    static let accent = dynamic(light: 0x245EE8, dark: 0x7199FF)
    /// Séparateurs (#E2E7EF / #2A3443).
    static let separator = dynamic(light: 0xE2E7EF, dark: 0x2A3443)

    // Couleurs sémantiques des métriques (contrastes adaptés aux deux modes).

    /// Distance : bleu.
    static let metricDistance = dynamic(light: 0x245EE8, dark: 0x7199FF)
    /// Allure : orange.
    static let metricPace = dynamic(light: 0xC2620A, dark: 0xFFB454)
    /// Fréquence cardiaque : rouge.
    static let metricHeartRate = dynamic(light: 0xDC2626, dark: 0xF87171)
    /// Puissance : violet.
    static let metricPower = dynamic(light: 0x7C3AED, dark: 0xA78BFA)
    /// Cadence : turquoise.
    static let metricCadence = dynamic(light: 0x0D9488, dark: 0x2DD4BF)
    /// Altimétrie : vert.
    static let metricElevation = dynamic(light: 0x16A34A, dark: 0x4ADE80)

    /// Couleurs des zones cardiaques Z1→Z5 (bleu → rouge).
    static let zoneColors: [Color] = [
        dynamic(light: 0x3B82F6, dark: 0x60A5FA),
        dynamic(light: 0x16A34A, dark: 0x4ADE80),
        dynamic(light: 0xCA8A04, dark: 0xFACC15),
        dynamic(light: 0xEA580C, dark: 0xFB923C),
        dynamic(light: 0xDC2626, dark: 0xF87171)
    ]

    /// Couleurs de la carte Zones (IW-UI-01-C04 §6) : Z1 gris, Z2 bleu,
    /// Z3 vert, Z4 orange, Z5 rouge — distinctes de `zoneColors` (histogrammes).
    static let zoneCardColors: [Color] = [
        dynamic(light: 0x6B7280, dark: 0x9CA3AF),
        dynamic(light: 0x3B82F6, dark: 0x60A5FA),
        dynamic(light: 0x16A34A, dark: 0x4ADE80),
        dynamic(light: 0xEA580C, dark: 0xFB923C),
        dynamic(light: 0xDC2626, dark: 0xF87171)
    ]

    // MARK: - Dimensions (densité IW-UI-01-C02 : interface plus compacte)

    /// Marges horizontales des écrans.
    static let marginH: CGFloat = 14
    /// Espacement entre sections.
    static let sectionSpacing: CGFloat = 14
    /// Espacement entre éléments (cartes, colonnes, blocs internes).
    static let cardSpacing: CGFloat = 8
    /// Padding interne des cartes.
    static let cardPadding: CGFloat = 12
    /// Arrondi des cartes.
    static let cardCornerRadius: CGFloat = 12
    /// Arrondi des boutons.
    static let buttonCornerRadius: CGFloat = 12
    /// Zone tactile minimale (conservée quelle que soit la densité).
    static let touchTarget: CGFloat = 44

    // MARK: - Typographie (échelles IW-UI-01-C02 ; Dynamic Type conservé
    // sur les éléments système : titres de navigation, onglets, contrôles)

    /// Valeur principale (30–32 pt), au lieu de 40 pt avant C02.
    static func heroValue() -> Font {
        Font.system(size: 31, weight: .bold, design: .rounded).monospacedDigit()
    }

    /// Valeur d'une carte métrique (19–22 pt).
    static func cardValue() -> Font {
        Font.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit()
    }

    /// Valeur secondaire (19–22 pt).
    static func secondaryValue() -> Font {
        Font.system(size: 20, weight: .medium, design: .rounded).monospacedDigit()
    }

    /// Titre de section (16–17 pt semibold).
    static func sectionTitle() -> Font {
        Font.system(size: 16, weight: .semibold)
    }

    /// Libellé (12–13 pt).
    static func label() -> Font {
        Font.system(size: 12, weight: .regular)
    }

    /// Libellé appuyé (12–13 pt).
    static func labelMedium() -> Font {
        Font.system(size: 13, weight: .medium)
    }
}

/// Arrière-plan standard d'un écran (fond général + respect des safe areas).
extension View {
    /// Applique le fond général de l'application sur toute la surface.
    func screen_background() -> some View {
        self
            .background(IWTheme.background.ignoresSafeArea())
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
