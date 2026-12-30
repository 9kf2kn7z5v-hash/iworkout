import SwiftUI
import UIKit
import iWorkoutShared

/// Dessin de l'app. « Simple » : cartes pleines sur un fond calme. « Liquide » : cartes translucides
/// sur une lumière à deux teintes. Formes, espacements et mouvements sont les mêmes.
enum AppDesign: String, CaseIterable, Identifiable {
    case simple, liquid
    var id: String { rawValue }
    var title: String { self == .simple ? tr("Simple") : tr("Liquide") }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: tr("Système")
        case .light: tr("Clair")
        case .dark: tr("Sombre")
        }
    }
    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Une couleur et son équivalent en mode sombre.
struct Tone: Sendable {
    let light: UInt
    let dark: UInt
    init(_ light: UInt, _ dark: UInt) { self.light = light; self.dark = dark }
    var color: Color { IWTheme.dynamic(light: light, dark: dark) }
}

/// Thèmes de couleur. Les couleurs des mesures (allure, cœur, zones…) ne changent jamais :
/// seuls l'accent, les fonds, les textes et le tracé suivent le thème.
enum AppPalette: String, CaseIterable, Identifiable, Sendable {
    case classique, crepuscule, cerisier, boreale, dune, or, graphite, orchidee, lagon, menthe, foret, citron, corail, indigo, encre
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classique: tr("Classique")
        case .crepuscule: tr("Crépuscule")
        case .cerisier: tr("Cerisier")
        case .boreale: tr("Boréale")
        case .dune: tr("Dune")
        case .or: tr("Or")
        case .graphite: tr("Graphite")
        case .orchidee: tr("Orchidée")
        case .lagon: tr("Lagon")
        case .menthe: tr("Menthe")
        case .foret: tr("Forêt")
        case .citron: tr("Citron vert")
        case .corail: tr("Corail")
        case .indigo: tr("Indigo")
        case .encre: tr("Encre")
        }
    }

    /// Couleurs prêtes à l'emploi, construites une seule fois.
    struct Colors: Sendable {
        let accent, background, surface, text, secondary, separator, route: Color
        /// Lumière posée en haut du fond, et seconde teinte du fond liquide.
        let glow, aura: Color
        let routeTone: Tone
        /// Thème à deux teintes : le fond montre toujours ses deux lumières.
        let isDuo: Bool

        init(accent: Tone, background: Tone, surface: Tone, text: Tone, secondary: Tone, separator: Tone, route: Tone, glow: Tone, aura: Tone, isDuo: Bool = false) {
            self.accent = accent.color; self.background = background.color; self.surface = surface.color
            self.text = text.color; self.secondary = secondary.color; self.separator = separator.color
            self.routeTone = route; self.route = route.color
            self.glow = glow.color; self.aura = aura.color
            self.isDuo = isDuo
        }
    }

    var colors: Colors { Self.table[self]! }

    /// Valeurs calculées par `scripts/palettes.py` : une ou deux teintes par thème, des clartés proches partout.
    /// « Encre » est réglé à la main : crème, bleu nuit et bleu pâle.
    private static let table: [AppPalette: Colors] = [
        .classique: Colors(
            accent: Tone(0x3564E4, 0x9FBDFE), background: Tone(0xF4F6FA, 0x090B10), surface: Tone(0xFFFFFF, 0x16191F), text: Tone(0x171C27, 0xF4F6F9),
            secondary: Tone(0x5E636F, 0xA4A9B4), separator: Tone(0xE3E5EA, 0x2A2E35), route: Tone(0xF05938, 0xFF6B4A), glow: Tone(0xD7E3FE, 0x1F2E53), aura: Tone(0xCCEDFE, 0x022B3C)),
        .orchidee: Colors(
            accent: Tone(0x923FB3, 0xD9A3F3), background: Tone(0xF7F5F8, 0x0D0A0E), surface: Tone(0xFFFFFF, 0x1B171D), text: Tone(0x1F1823, 0xF7F5F8),
            secondary: Tone(0x67606B, 0xADA6B0), separator: Tone(0xE7E4E8, 0x302C32), route: Tone(0xAF50D6, 0xD58AF7), glow: Tone(0xEED9F9, 0x3C2446), aura: Tone(0xE3E3FE, 0x232142)),
        .lagon: Colors(
            accent: Tone(0x0F789B, 0x77CCF1), background: Tone(0xF3F7F8, 0x070C0E), surface: Tone(0xFFFFFF, 0x131A1D), text: Tone(0x121E23, 0xF3F6F8),
            secondary: Tone(0x59666C, 0xA0ACB1), separator: Tone(0xE1E6E9, 0x282F33), route: Tone(0x0095C2, 0x00C4FE), glow: Tone(0xC5EBFB, 0x013649), aura: Tone(0xCBF0ED, 0x002F2D)),
        .menthe: Colors(
            accent: Tone(0x277B6A, 0x72D6BF), background: Tone(0xF3F7F6, 0x070D0B), surface: Tone(0xFFFFFF, 0x131B19), text: Tone(0x121F1C, 0xF3F7F6),
            secondary: Tone(0x5A6763, 0xA1ADA9), separator: Tone(0xE1E7E5, 0x28302E), route: Tone(0x04A087, 0x00D2B2), glow: Tone(0xC7EEE3, 0x033B31), aura: Tone(0xCBEEFA, 0x002D39)),
        .foret: Colors(
            accent: Tone(0x337D46, 0x85D795), background: Tone(0xF4F7F4, 0x080D09), surface: Tone(0xFFFFFF, 0x151B16), text: Tone(0x151F17, 0xF4F7F4),
            secondary: Tone(0x5D675E, 0xA3ACA5), separator: Tone(0xE2E7E3, 0x2A302B), route: Tone(0x00A649, 0x63CF7D), glow: Tone(0xD0EDD4, 0x183A20), aura: Tone(0xCBF0EA, 0x002F2A)),
        .citron: Colors(
            accent: Tone(0x61730F, 0xB1CE45), background: Tone(0xF5F6F2, 0x0B0C07), surface: Tone(0xFFFFFF, 0x181A13), text: Tone(0x1A1E12, 0xF5F6F3),
            secondary: Tone(0x626559, 0xA8ABA0), separator: Tone(0xE4E6E1, 0x2D2F28), route: Tone(0x7C9404, 0xA5C135), glow: Tone(0xDFE9C5, 0x2C350A), aura: Tone(0xD6EFD7, 0x142E17)),
        .corail: Colors(
            accent: Tone(0xC04718, 0xFBA181), background: Tone(0xF9F5F3, 0x0F0A08), surface: Tone(0xFFFFFF, 0x1E1714), text: Tone(0x241814, 0xF8F5F3),
            secondary: Tone(0x6C605B, 0xB2A6A2), separator: Tone(0xE9E4E2, 0x332C29), route: Tone(0xDC4902, 0xFF885D), glow: Tone(0xFED9CB, 0x492315), aura: Tone(0xFFDBDE, 0x3B191E)),
        .indigo: Colors(
            accent: Tone(0x604BDB, 0xB4B4FF), background: Tone(0xF5F5F9, 0x0A0B10), surface: Tone(0xFFFFFF, 0x18181F), text: Tone(0x1A1A26, 0xF5F5F9),
            secondary: Tone(0x61626F, 0xA8A8B3), separator: Tone(0xE4E5EA, 0x2D2D35), route: Tone(0x7966FF, 0xA6A4FE), glow: Tone(0xDFE0FE, 0x2C2A52), aura: Tone(0xD7E8FE, 0x112742)),
        .crepuscule: Colors(
            accent: Tone(0x7447BD, 0xC8B0FF), background: Tone(0xF6F3FA, 0x0E0A13), surface: Tone(0xFEFDFF, 0x1D1824), text: Tone(0x1D1924, 0xF6F5F8),
            secondary: Tone(0x625E69, 0xAEAAB4), separator: Tone(0xE4E1E9, 0x312D37), route: Tone(0xDC5208, 0xF8875A), glow: Tone(0xFFD5B9, 0x532600), aura: Tone(0xE3D8FE, 0x331F54), isDuo: true),
        .cerisier: Colors(
            accent: Tone(0xB23B70, 0xF2A4C0), background: Tone(0xFBF1F4, 0x13080C), surface: Tone(0xFEFDFE, 0x23161A), text: Tone(0x24171B, 0xF8F4F5),
            secondary: Tone(0x695C60, 0xB4A8AC), separator: Tone(0xE9E0E2, 0x372B2E), route: Tone(0xD94777, 0xF67F9F), glow: Tone(0xFFCFE1, 0x4F2237), aura: Tone(0xF5DBBA, 0x412700), isDuo: true),
        .boreale: Colors(
            accent: Tone(0x21755D, 0x74DBB9), background: Tone(0xF0F5FC, 0x070C15), surface: Tone(0xFDFEFE, 0x151B26), text: Tone(0x161C26, 0xF4F6F9),
            secondary: Tone(0x5B616A, 0xA7ADB6), separator: Tone(0xDFE3EA, 0x292F39), route: Tone(0x06A671, 0x49CD95), glow: Tone(0xBEEED5, 0x0A412C), aura: Tone(0xE0D9FF, 0x2F2351), isDuo: true),
        .dune: Colors(
            accent: Tone(0x9A4F26, 0xEFAF8E), background: Tone(0xF9F3EC, 0x120A03), surface: Tone(0xFFFDFC, 0x22190D), text: Tone(0x231A0F, 0xF8F5F2),
            secondary: Tone(0x675F54, 0xB3ABA1), separator: Tone(0xE8E2DA, 0x362D23), route: Tone(0xDC5208, 0xF8875A), glow: Tone(0xF0DCC1, 0x433117), aura: Tone(0xF5D8CC, 0x41251A), isDuo: true),
        .or: Colors(
            accent: Tone(0x82631A, 0xE1BA69), background: Tone(0xF6F4EF, 0x0F0C06), surface: Tone(0xFEFEFC, 0x1E1B13), text: Tone(0x1F1B14, 0xF6F6F4),
            secondary: Tone(0x636059, 0xAFACA5), separator: Tone(0xE5E3DE, 0x322F28), route: Tone(0xB47B03, 0xE29D09), glow: Tone(0xECDEC0, 0x403316), aura: Tone(0xECDCCE, 0x392A1C), isDuo: true),
        .graphite: Colors(
            accent: Tone(0x2B2E33, 0xEDEEF1), background: Tone(0xF4F4F6, 0x000000), surface: Tone(0xFDFEFE, 0x16171A), text: Tone(0x1B1C1E, 0xF5F6F6),
            secondary: Tone(0x5F6063, 0xABACAF), separator: Tone(0xE2E3E5, 0x2E2F32), route: Tone(0xF05938, 0xFF6B4A), glow: Tone(0xDCE0E7, 0x0C0E14), aura: Tone(0xDEDFE3, 0x050608), isDuo: true),
        .encre: Colors(
            accent: Tone(0x2B5C87, 0xD3E7F7), background: Tone(0xE3ECF1, 0x122436), surface: Tone(0xFFFCF6, 0x1E3A55), text: Tone(0x122436, 0xFFFFFF),
            secondary: Tone(0x4C6074, 0xB0C6D9), separator: Tone(0xE8DDC8, 0x2C4862), route: Tone(0x2B5C87, 0x8CC4EE), glow: Tone(0xD9E8F2, 0x1D3C58), aura: Tone(0xBAD4E6, 0x0D1B2A))
    ]
}

/// Choix d'apparence, mémorisés. Les couleurs lisent cet objet : un changement redessine
/// l'app sur place, sans perdre l'écran ouvert.
@Observable
final class AppLook: @unchecked Sendable {
    static let shared = AppLook()

    var design: AppDesign { didSet { UserDefaults.standard.set(design.rawValue, forKey: Key.design) } }
    /// Thème choisi ; nil tant que la personne n'a rien choisi.
    var chosenPalette: AppPalette? { didSet { UserDefaults.standard.set(chosenPalette?.rawValue, forKey: Key.palette) } }
    var appearance: AppAppearance { didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Key.appearance) } }

    var palette: AppPalette { chosenPalette ?? (design == .liquid ? .lagon : .classique) }

    private enum Key {
        static let design = "appDesign", palette = "appPalette", appearance = "appAppearance"
    }

    private init() {
        func stored<Choice: RawRepresentable>(_ key: String, _ argument: String) -> Choice? where Choice.RawValue == String {
            #if DEBUG
            if let forced = LaunchArguments.value(argument).flatMap(Choice.init) { return forced }
            #endif
            return UserDefaults.standard.string(forKey: key).flatMap(Choice.init)
        }
        design = stored(Key.design, "--demo-design") ?? .simple
        chosenPalette = stored(Key.palette, "--demo-palette")
        appearance = stored(Key.appearance, "--demo-appearance") ?? .system
    }

    /// Titres des barres de navigation au dessin du thème, y compris sur les écrans déjà ouverts.
    @MainActor func apply_titles() {
        func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont? {
            guard palette == .encre else { return nil }
            let size = UIFont.preferredFont(forTextStyle: style).pointSize
            return UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) }
        }
        let large = font(.largeTitle, .semibold).map { [NSAttributedString.Key.font: $0] }
        let small = font(.headline, .semibold).map { [NSAttributedString.Key.font: $0] }
        func dress(_ bar: UINavigationBar) { bar.largeTitleTextAttributes = large; bar.titleTextAttributes = small }
        func visit(_ view: UIView) { if let bar = view as? UINavigationBar { dress(bar) } else { view.subviews.forEach(visit) } }
        dress(UINavigationBar.appearance())
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach(visit) }
    }

    /// Clair ou sombre pour toutes les fenêtres, feuilles ouvertes comprises.
    @MainActor func apply_appearance() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = appearance.style }
        }
    }
}

/// Lettres du thème pour toute l'app.
struct ThemeLettering: ViewModifier {
    func body(content: Content) -> some View {
        content.fontDesign(IWTheme.isEditorial ? .serif : nil)
            .onAppear { AppLook.shared.apply_titles() }
            .onChange(of: AppLook.shared.palette) { AppLook.shared.apply_titles() }
    }
}

/// Ligne des réglages : les choix actuels en résumé, le reste sur sa page.
struct AppearanceRow: View {
    private let look = AppLook.shared

    var body: some View {
        NavigationLink { AppearanceSettings() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Apparence"))
                Text("\(look.design.title) · \(look.palette.title) · \(look.appearance == .system ? tr("clair ou sombre selon l’iPhone") : look.appearance.title.lowercased())")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .accessibilityIdentifier("appearance-settings")
    }
}

/// Tout ce qui change l'aspect de l'app : dessin, couleurs, luminosité et icône.
struct AppearanceSettings: View {
    @Bindable private var look = AppLook.shared

    var body: some View {
        ThemedForm {
            Section {
                Picker(tr("Design"), selection: $look.design.animation(.smooth)) {
                    ForEach(AppDesign.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("design-choice")
            } header: {
                Text(tr("Design"))
            } footer: {
                Text((look.design == .simple ? tr("Cartes unies et nettes.") : tr("Verre et transparence.")) + tr(" Les graphiques s’animent en arrivant à l’écran, sauf avec « Réduire les animations »."))
            }
            Section(tr("Couleurs")) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(tr("Thème de couleur"))
                        Spacer()
                        Text(look.palette.title).foregroundStyle(IWTheme.textSecondary)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                        ForEach(AppPalette.allCases) { swatch($0) }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Luminosité"))
                    Picker(tr("Luminosité"), selection: $look.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("appearance-choice")
                }
            }
            Section {
                AppIconRow()
            } header: {
                Text(tr("Icône"))
            }
        }
        .navigationTitle(tr("Apparence")).navigationBarTitleDisplayMode(.inline)
        .onChange(of: look.appearance) { look.apply_appearance() }
        .sensoryFeedback(.selection, trigger: look.palette)
    }

    /// Aperçu d'un thème : son fond, une carte et son accent.
    private func swatch(_ palette: AppPalette) -> some View {
        let colors = palette.colors, selected = palette == look.palette
        return Button { withAnimation(.smooth) { look.chosenPalette = palette } } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: colors.isDuo ? [colors.glow, colors.aura, colors.background] : [colors.glow, colors.background], startPoint: .topLeading, endPoint: colors.isDuo ? .bottomTrailing : .bottomLeading)
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(colors.text.opacity(0.75)).frame(width: 26, height: 4)
                        Capsule().fill(colors.accent).frame(height: 7)
                    }
                    .padding(9).background(colors.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).padding(8)
                }
                .frame(height: 66)
                .clipShape(RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius, style: .continuous)
                        .strokeBorder(selected ? colors.accent : IWTheme.separator, lineWidth: selected ? 2.5 : 1)
                }
                .scaleEffect(selected ? 1.04 : 1).animation(.bouncy(duration: 0.4, extraBounce: 0.15), value: selected)
                Text(palette.title).font(.caption.weight(selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(selected ? IWTheme.textPrimary : IWTheme.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(IWCardPressStyle())
        .accessibilityLabel(tr("Thème ") + palette.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("palette-" + palette.rawValue)
    }
}

/// Listes et formulaires au fond et aux lignes du thème.
struct ThemedList<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        List { Group { content }.listRowBackground(IWTheme.row) }
            .scrollContentBackground(.hidden).screen_background().readable_sections().releases_keyboard()
    }
}

/// Bouton de balayage : une couleur par rôle, la même dans toute l'app. Sans couleur explicite, la teinte générale
/// de l'app recouvre même le rouge d'une suppression.
struct SwipeButton: View {
    enum Role {
        case delete, edit, favorite, duplicate

        var color: Color {
            switch self {
            case .delete: .red
            case .edit: IWTheme.accent
            case .favorite: .orange
            case .duplicate: .green
            }
        }
    }

    let title: String
    let symbol: String
    let role: Role
    let action: () -> Void

    init(_ title: String, _ symbol: String, _ role: Role, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.role = role; self.action = action
    }

    var body: some View {
        Button(role: role == .delete ? .destructive : nil, action: action) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(role == .edit ? IWTheme.onAccent : .white) }
        }
        .tint(role.color)
    }
}

struct ThemedForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Form { Group { content }.listRowBackground(IWTheme.row) }
            .scrollContentBackground(.hidden).screen_background().readable_sections().releases_keyboard()
    }
}

extension View {
    /// Titres et notes de section : le gris du système se perd sur un fond coloré. Le troisième niveau
    /// colore le fond des boutons − et + : sans lui, ils devenaient presque noirs.
    fileprivate func readable_sections() -> some View {
        foregroundStyle(IWTheme.textPrimary, IWTheme.textSecondary, IWTheme.textPrimary.opacity(0.3))
    }

    /// Faire défiler range le clavier et retire le curseur : sans cela, iOS ressort le clavier
    /// à la fin du geste.
    @ViewBuilder fileprivate func releases_keyboard() -> some View {
        if #available(iOS 18, *) {
            scrollDismissesKeyboard(.immediately).onScrollPhaseChange { _, phase in
                guard phase == .interacting else { return }
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        } else { scrollDismissesKeyboard(.immediately) }
    }

    /// Bouton principal, au texte lisible sur l'accent en clair comme en sombre.
    func iw_prominent() -> some View {
        modifier(ProminentLook())
    }
}

/// Inactif, le bouton perd son fond d'accent : un texte clair y disparaîtrait.
private struct ProminentLook: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @ViewBuilder func body(content: Content) -> some View {
        if isEnabled {
            content.buttonStyle(.borderedProminent).foregroundStyle(IWTheme.onAccent)
        } else {
            content.buttonStyle(InactiveProminentStyle())
        }
    }
}

/// Le style du système estompe encore le texte d'un bouton inactif, jusqu'à le rendre illisible.
private struct InactiveProminentStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(IWTheme.textSecondary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(IWTheme.textPrimary.opacity(0.1), in: Capsule())
    }
}

/// Flèche « ouvre une page », absente d'une image exportée où rien ne se touche.
struct DisclosureChevron: View {
    @Environment(\.isPrinted) private var isPrinted

    var body: some View {
        if !isPrinted {
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(IWTheme.textFaint).accessibilityHidden(true)
        }
    }
}
