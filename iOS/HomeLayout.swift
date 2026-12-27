import SwiftUI

/// Cartes de l'accueil, dans l'ordre choisi. Par défaut : le jour, puis les sorties, puis la forme, et
/// les outils à la fin. Une carte ajoutée plus tard par l'app prend sa place sans toucher au choix déjà fait.
enum HomeCard: String, CaseIterable, Identifiable, Codable {
    case conditions, readiness, sleep, recent, progress, fitness, observations, level, load, favorites, tools

    var id: String { rawValue }
    var title: String {
        switch self {
        case .conditions: "Météo et pollens"
        case .progress: "Progression"
        case .readiness: "Énergie du jour"
        case .sleep: "Sommeil"
        case .tools: "Mes outils"
        case .fitness: "Condition physique"
        case .observations: "Ce que disent tes données"
        case .level: "Niveau et projection"
        case .load: "Charge de la semaine"
        case .favorites: "Favoris"
        case .recent: "Activités récentes"
        }
    }
}

struct HomeLayout: Codable, Equatable, RawRepresentable {
    var order: [HomeCard] = HomeCard.allCases
    var hidden: Set<HomeCard> = [.level, .load]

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

    var rawValue: String {
        let value = Stored(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted(), version: Self.version)
        return (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

struct HomeLayoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var layout: HomeLayout

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    ForEach(layout.order) { card in
                        Toggle(card.title, isOn: Binding(
                            get: { !layout.hidden.contains(card) },
                            set: { if $0 { layout.hidden.remove(card) } else { layout.hidden.insert(card) } }
                        ))
                    }
                    .onMove { layout.order.move(fromOffsets: $0, toOffset: $1) }
                } footer: { Text("Maintiens la poignée pour déplacer une carte.") }
                Button("Rétablir l’accueil d’origine") { layout = HomeLayout() }.disabled(layout == HomeLayout())
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Mon accueil").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
