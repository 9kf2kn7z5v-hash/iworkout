import SwiftUI
import UIKit
import iWorkoutShared

/// Dessin de l'app. « Simple » est le design d'origine ; « Liquide » reprend les icônes :
/// verre, transparence, rubans et lueurs.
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
    case classique, orchidee, lagon, menthe, foret, citron, corail, indigo, encre
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classique: tr("Classique")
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
        /// Texte secondaire et filets posés sur le verre.
        let glassSecondary, glassSeparator: Color
        /// Dégradé du fond liquide, du haut vers le bas.
        let pale, deep: [Color]
        /// Lueur du coin, reflet et fin des rubans.
        let glow, gleam, flow: Color
        let routeTone: Tone
        /// Couleur vive en haut de l'écran, qui se fond dans le fond, et lueur qui l'accompagne.
        /// Nil pour les thèmes au fond uni.
        let wash: (top: Color, middle: Color, glow: Color)?
        private let glassLight, glassDark: Color

        /// Verre d'une carte, assez dense pour rester lisible au-dessus d'un ruban.
        func card(dark: Bool) -> Color { dark ? glassDark : glassLight }

        init(accent: Tone, background: Tone, surface: Tone, text: Tone, secondary: Tone, separator: Tone, route: Tone? = nil,
             pale: [UInt], deep: [UInt], glow: UInt, gleam: UInt, flow: UInt, wash: (top: Tone, middle: Tone, glow: Tone)? = nil) {
            self.wash = wash.map { ($0.top.color, $0.middle.color, $0.glow.color) }
            self.accent = accent.color; self.background = background.color; self.surface = surface.color
            self.text = text.color; self.secondary = secondary.color; self.separator = separator.color
            self.glassSecondary = self.text.opacity(0.76); self.glassSeparator = self.text.opacity(0.16)
            self.routeTone = route ?? accent
            self.route = self.routeTone.color
            self.glassLight = Color.white.opacity(0.66); self.glassDark = Tone(deep[2], deep[2]).color.opacity(0.52)
            self.pale = pale.map { Tone($0, $0).color }
            self.deep = deep.map { Tone($0, $0).color }
            self.glow = Tone(glow, glow).color; self.gleam = Tone(gleam, gleam).color; self.flow = Tone(flow, flow).color
        }
    }

    var colors: Colors { Self.table[self] ?? Self.fallback }

    private static let fallback = Colors(
        accent: Tone(0x245EE8, 0x7199FF), background: Tone(0xF4F6F9, 0x0D1117), surface: Tone(0xFFFFFF, 0x171D27),
        text: Tone(0x172033, 0xF5F7FA), secondary: Tone(0x5C697F, 0xA6B0C0), separator: Tone(0xE2E7EF, 0x2A3443), route: Tone(0xF05938, 0xFF6B4A),
        pale: [0xDCE8FF, 0xC9DAFB, 0xC2CCF5], deep: [0x173F9E, 0x0F2766, 0x0A1638], glow: 0x8FD6FF, gleam: 0x5EA2FF, flow: 0x7A6BFF)

    private static let table: [AppPalette: Colors] = [
        .classique: fallback,
        // Fond ivoire, cartes blanches, texte noir et tracé violet vif.
        .orchidee: Colors(
            accent: Tone(0x9A1FC4, 0xDE8BFF), background: Tone(0xF1F0EE, 0x100E12), surface: Tone(0xFFFFFF, 0x1D1A20),
            text: Tone(0x111012, 0xF8F6F9), secondary: Tone(0x68646B, 0xB3ACB8), separator: Tone(0xE3E0DC, 0x37323B), route: Tone(0xC82DE0, 0xDD55F2),
            pale: [0xF8E6FD, 0xEAD6F8, 0xDCD3F7], deep: [0x6A1C86, 0x3C1460, 0x1C0B36], glow: 0xFFB8E6, gleam: 0xE07BFF, flow: 0x8B6BFF),
        .lagon: Colors(
            accent: Tone(0x006C94, 0x5CECF2), background: Tone(0xEEF6F8, 0x07161E), surface: Tone(0xFFFFFF, 0x0F2530),
            text: Tone(0x06283D, 0xF4FCFF), secondary: Tone(0x466475, 0xAECBD8), separator: Tone(0xDAE8ED, 0x203D4B), route: Tone(0x007FA8, 0x3FDCE6),
            pale: [0xD6F7F2, 0xBDE6F5, 0xB3D1F2], deep: [0x086B78, 0x053B5C, 0x031F3D], glow: 0x9EF5BF, gleam: 0x33F2ED, flow: 0x338CF2),
        // Bleu mentholé : cyan clair en haut, lueur bleue, puis presque blanc.
        .menthe: Colors(
            accent: Tone(0x005F78, 0x7DF0FF), background: Tone(0xF5FBFD, 0x07141B), surface: Tone(0xFFFFFF, 0x10232D),
            text: Tone(0x04202B, 0xF3FDFF), secondary: Tone(0x365A69, 0xB2D3DE), separator: Tone(0xD9EAF0, 0x23404D), route: Tone(0x0077B6, 0x5FF0FF),
            pale: [0x84E2F4, 0xC2EAFB, 0xF5FBFD], deep: [0x0B6680, 0x0A3C5E, 0x07141B], glow: 0x8CF7FF, gleam: 0x7DB4FF, flow: 0x9FD0FF,
            wash: (Tone(0x8ADAEE, 0x0B5F78), Tone(0xBFE8FA, 0x0A3348), Tone(0xA6CEFF, 0x20508F))),
        .foret: Colors(
            accent: Tone(0x1B7048, 0x74DDA3), background: Tone(0xF1F4EE, 0x0B130E), surface: Tone(0xFFFFFF, 0x15211A),
            text: Tone(0x14251B, 0xF3F9F4), secondary: Tone(0x586B5E, 0xA9BBAF), separator: Tone(0xDFE6DC, 0x2A3A30), route: Tone(0x138A50, 0x5BE39A),
            pale: [0xE1F6DF, 0xC9EBD4, 0xBCDDD3], deep: [0x1C6A45, 0x0F4336, 0x082420], glow: 0xE2F59A, gleam: 0x6BEBA5, flow: 0x2FA38F),
        // Citron vert : le jaune-vert vif colore le fond ; en clair, l'accent est foncé pour rester lisible.
        .citron: Colors(
            accent: Tone(0x4A6500, 0xD6FF2E), background: Tone(0xFBFDF3, 0x0F1307), surface: Tone(0xFFFFFF, 0x1C2210),
            text: Tone(0x161C05, 0xFAFDEF), secondary: Tone(0x545E38, 0xBEC8A2), separator: Tone(0xE6ECD2, 0x363F22), route: Tone(0x5A8F00, 0xC8FF2E),
            pale: [0xDDFF55, 0xEBFF9E, 0xFBFDF3], deep: [0x5A7400, 0x33460A, 0x0F1307], glow: 0xF0FF5A, gleam: 0x9BFF9E, flow: 0xB6FFD0,
            wash: (Tone(0xE0FC70, 0x445900), Tone(0xEAFF9A, 0x2C3B08), Tone(0x8CFF98, 0x1A5E37))),
        .corail: Colors(
            accent: Tone(0xC93C0E, 0xFF7A4A), background: Tone(0xFAF4F0, 0x15100E), surface: Tone(0xFFFFFF, 0x241B18),
            text: Tone(0x2A1812, 0xFDF6F3), secondary: Tone(0x765F56, 0xC4B0A8), separator: Tone(0xEDE1DA, 0x3E302B), route: Tone(0xF04E14, 0xFF6A33),
            pale: [0xFFEBDD, 0xFFD9CC, 0xF9CCD3], deep: [0x8C3520, 0x5C1F2C, 0x2C1020], glow: 0xFFE08A, gleam: 0xFF9C73, flow: 0xF0608A),
        .indigo: Colors(
            accent: Tone(0x4A3FD6, 0xABA6FF), background: Tone(0xF4F3FB, 0x0B0A17), surface: Tone(0xFFFFFF, 0x181629),
            text: Tone(0x1A1736, 0xF6F5FE), secondary: Tone(0x646082, 0xB1ADCC), separator: Tone(0xE3E1F1, 0x312E4B),
            pale: [0xE6E4FF, 0xD5D6FB, 0xC9CFF6], deep: [0x37309A, 0x211C66, 0x100D33], glow: 0xA8C8FF, gleam: 0x8F88FF, flow: 0x4FA8FF),
        // Bleu nuit, crème et bleu pâle.
        .encre: Colors(
            accent: Tone(0x2B5C87, 0xD3E7F7), background: Tone(0xFAF2E3, 0x122436), surface: Tone(0xFFFCF6, 0x1B3248),
            text: Tone(0x122436, 0xFFFFFF), secondary: Tone(0x4C6074, 0xB0C6D9), separator: Tone(0xE8DDC8, 0x2C4862), route: Tone(0x2B5C87, 0x8CC4EE),
            pale: [0xFAF2E3, 0xE6EEF2, 0xCFE0EC], deep: [0x1D3C58, 0x152B41, 0x0D1B2A], glow: 0xDDF3E8, gleam: 0x7FAED2, flow: 0xD3E7F7)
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
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 6) {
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
    }

    private func swatch(_ palette: AppPalette) -> some View {
        let colors = palette.colors, selected = palette == look.palette
        return Button { withAnimation(.smooth) { look.chosenPalette = palette } } label: {
            ZStack {
                Circle().fill(colors.wash?.top ?? colors.background)
                Circle().trim(from: 0, to: 0.5).fill(colors.accent).rotationEffect(.degrees(-45))
                Circle().strokeBorder(IWTheme.separator, lineWidth: 1)
            }
            .frame(width: 34, height: 34)
            .padding(4)
            .overlay { Circle().strokeBorder(colors.accent, lineWidth: selected ? 2.5 : 0) }
            .frame(minHeight: IWTheme.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    /// Sans « if » : une branche recréait la liste au changement de thème et la ramenait tout en haut.
    fileprivate func readable_sections() -> some View {
        let themed = IWTheme.hasBackdrop
        return foregroundStyle(themed ? IWTheme.textPrimary : .primary, themed ? IWTheme.textSecondary : .secondary,
                               themed ? IWTheme.textPrimary.opacity(0.3) : Color(uiColor: .tertiaryLabel))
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
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(IWTheme.textSecondary).accessibilityHidden(true)
        }
    }
}
