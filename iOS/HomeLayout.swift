import SwiftUI
import iWorkoutShared

/// Cartes de l'accueil, dans l'ordre choisi. Par défaut : le jour, puis la forme et l'entraînement. Les
/// cartes masquées à l'origine viennent à la fin. Une carte ajoutée plus tard par l'app prend sa place sans toucher au choix déjà fait.
enum HomeCard: String, CaseIterable, Identifiable, Codable {
    case conditions, readiness, sleep, fitness, progress, load, observations, level, tools, favorites, recent

    var id: String { rawValue }
    var title: String {
        switch self {
        case .conditions: tr("Météo et pollens")
        case .progress: tr("Progression")
        case .readiness: tr("Énergie du jour")
        case .sleep: tr("Sommeil")
        case .tools: tr("Mes outils")
        case .fitness: tr("Condition physique")
        case .observations: tr("Ce que disent tes données")
        case .level: tr("Niveau et projection")
        case .load: tr("Charge de la semaine")
        case .favorites: tr("Favoris")
        case .recent: tr("Activités récentes")
        }
    }
}

struct HomeLayout: Codable, Equatable, RawRepresentable {
    var order: [HomeCard] = HomeCard.allCases
    var hidden: Set<HomeCard> = [.level, .tools, .favorites, .recent]

    var visible: [HomeCard] { order.filter { !hidden.contains($0) } }

    private static let version = 3
    /// Ordre d'origine de la version 2 : un accueil resté tel quel prend le nouvel ordre, un ordre choisi est gardé.
    private static let formerOrder = ["conditions", "readiness", "sleep", "tools", "fitness", "progress", "observations", "level", "load", "favorites", "recent"]
    private struct Stored: Codable { let order: [String], hidden: [String], version: Int? }

    init() {}

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        hidden = Set(stored.hidden.compactMap(HomeCard.init(rawValue:)))
        // Accueil enregistré avant la carte météo : il prend le nouvel ordre, les cartes masquées le restent.
        guard let version = stored.version, version >= 2, version > 2 || stored.order != Self.formerOrder else { return }
        let known = stored.order.compactMap(HomeCard.init(rawValue:))
        order = known
        // Une carte ajoutée depuis prend sa place d'origine, juste après celle qui la précède.
        for (index, card) in HomeCard.allCases.enumerated() where !known.contains(card) {
            let before = index > 0 ? order.firstIndex(of: HomeCard.allCases[index - 1]).map { $0 + 1 } : 0
            order.insert(card, at: before ?? order.count)
        }
    }

    /// Sans cette égalité, Swift comparerait les textes JSON, dont l'ordre des clés varie d'un encodage à l'autre.
    static func == (a: Self, b: Self) -> Bool { a.order == b.order && a.hidden == b.hidden }

    var rawValue: String {
        let value = Stored(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted(), version: Self.version)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

struct HomeLayoutEditor: View {
    @Binding var layout: HomeLayout

    var body: some View {
        CardLayoutEditor(order: $layout.order, hidden: $layout.hidden, name: \.title, title: tr("Mon accueil"), reset: tr("Rétablir l’accueil d’origine"),
                         note: tr("Maintiens la poignée pour déplacer une carte."), isOriginal: layout == HomeLayout()) { layout = HomeLayout() }
    }
}

/// Cartes de la page d'une activité : une page pour la musculation, une pour tous les autres sports.
struct SessionLayoutEditor: View {
    @Binding var layout: SessionLayout

    var body: some View {
        CardLayoutEditor(order: Binding(get: { layout.suited }, set: { layout.reorder($0) }), hidden: $layout.hidden, name: \.title, title: layout.isStrength ? tr("Page de musculation") : tr("Page d’une activité"), reset: tr("Rétablir la page d’origine"),
                         note: tr("Maintiens la poignée pour déplacer une carte. Ce choix vaut pour \(layout.isStrength ? tr("toutes tes séances de musculation") : tr("toutes tes activités, sauf la musculation")). Une carte sans mesure n’apparaît pas, et rien n’est effacé quand tu en masques une."),
                         isOriginal: layout == SessionLayout(strength: layout.isStrength)) { layout = SessionLayout(strength: layout.isStrength) }
    }
}

/// Liste des cartes d'une page : un interrupteur pour les montrer, une poignée pour les déplacer.
private struct CardLayoutEditor<Card: Hashable & Identifiable>: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var order: [Card]
    @Binding var hidden: Set<Card>
    let name: (Card) -> String
    let title: String
    let reset: String
    let note: String
    let isOriginal: Bool
    let restore: () -> Void

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    ForEach(order) { card in
                        Toggle(name(card), isOn: Binding(
                            get: { !hidden.contains(card) },
                            set: { if $0 { hidden.remove(card) } else { hidden.insert(card) } }
                        ))
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                } footer: { Text(note) }
                Button(reset, action: restore).disabled(isOriginal)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
