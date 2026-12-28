import Foundation

/// Cartes de la page d'une activité, dans l'ordre d'origine : l'effort, le cœur, la charge, les
/// conditions, puis l'origine des données. Ce qu'on ajoute soi-même vient à la fin.
public enum SessionCard: String, CaseIterable, Identifiable, Codable, Sendable {
    case map, context
    case splits, time, pace, speed, power, dynamics, elevation, profile, media
    case heart, heartProfile, recovery, zones
    case energy, load, focus
    case weather, air, sleep
    case gear, signal, source
    case memories

    /// Titre de rubrique partagé par des cartes voisines.
    public enum Section: Sendable { case effort, heart, load, conditions, about }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .map: "Carte et courbes"
        case .context: "Dans ton historique"
        case .splits: "Splits de 1 km"
        case .time: "Temps"
        case .pace: "Allure"
        case .speed: "Vitesse"
        case .power: "Puissance"
        case .dynamics: "Dynamique de course"
        case .elevation: "Dénivelé"
        case .profile: "Profil de l’effort"
        case .media: "Musique et podcasts"
        case .heart: "Fréquence cardiaque"
        case .heartProfile: "Profil de fréquence cardiaque"
        case .recovery: "Récupération cardiaque"
        case .zones: "Zones cardiaques"
        case .energy: "Énergie"
        case .load: "Charge d’entraînement"
        case .focus: "Origine de la charge"
        case .weather: "Météo"
        case .air: "Air et pollens"
        case .sleep: "Sommeil"
        case .gear: "Équipement"
        case .signal: "Signal GPS"
        case .source: "Source et mesures manquantes"
        case .memories: "Souvenirs"
        }
    }

    public var section: Section? {
        switch self {
        case .map, .context, .memories: nil
        case .splits, .time, .pace, .speed, .power, .dynamics, .elevation, .profile, .media: .effort
        case .heart, .heartProfile, .recovery, .zones: .heart
        case .energy, .load, .focus: .load
        case .weather, .air, .sleep: .conditions
        case .gear, .signal, .source: .about
        }
    }
}

/// Ordre et cartes masquées de la page d'une activité, les mêmes pour toutes les activités.
public struct SessionLayout: Equatable, RawRepresentable, Sendable {
    public var order: [SessionCard] = SessionCard.allCases
    public var hidden: Set<SessionCard> = []

    public var visible: [SessionCard] { order.filter { !hidden.contains($0) } }
    /// Les titres de rubrique n'ont de sens que dans l'ordre d'origine.
    public var isOriginalOrder: Bool { order == SessionCard.allCases }

    private struct Stored: Codable { let order: [String], hidden: [String] }

    public init() {}

    public init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        hidden = Set(stored.hidden.compactMap(SessionCard.init(rawValue:)))
        order = []
        for card in stored.order.compactMap(SessionCard.init(rawValue:)) where !order.contains(card) { order.append(card) }
        // Une carte ajoutée par une mise à jour prend place juste après celle qui la précède à l'origine.
        for (index, card) in SessionCard.allCases.enumerated() where !order.contains(card) {
            let place = index > 0 ? order.firstIndex(of: SessionCard.allCases[index - 1]).map { $0 + 1 } : 0
            order.insert(card, at: place ?? order.count)
        }
    }

    public var rawValue: String {
        let value = Stored(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted())
        return (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
