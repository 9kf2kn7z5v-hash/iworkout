import Foundation

/// Cartes de la page d'une activité, dans l'ordre d'origine : l'effort, le cœur, la charge, les
/// conditions, puis l'origine des données. Ce qu'on ajoute soi-même vient à la fin.
public enum SessionCard: String, CaseIterable, Identifiable, Codable, Sendable {
    case muscles, strengthFlow, strengthEffort, strengthSets, strengthProgress, strengthWeek
    case map, context
    case splits, time, pace, speed, power, dynamics, elevation, profile, media
    case heart, heartProfile, recovery, zones
    case energy, load, focus
    case weather, air, sleep
    case gear, signal, source
    case memories

    /// Titre de rubrique partagé par des cartes voisines.
    public enum Section: Sendable { case strength, progress, effort, heart, load, conditions, about }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .muscles: tr("Muscles travaillés")
        case .strengthFlow: tr("Déroulé des séries")
        case .strengthEffort: tr("Effort et repos")
        case .strengthSets: tr("Séries")
        case .strengthProgress: tr("Progression par muscle")
        case .strengthWeek: tr("Muscles de la semaine")
        case .map: tr("Carte et courbes")
        case .context: tr("Dans ton historique")
        case .splits: tr("Splits de 1 km")
        case .time: tr("Temps")
        case .pace: tr("Allure")
        case .speed: tr("Vitesse")
        case .power: tr("Puissance")
        case .dynamics: tr("Dynamique de course")
        case .elevation: tr("Dénivelé")
        case .profile: tr("Profil de l’effort")
        case .media: tr("Musique et podcasts")
        case .heart: tr("Fréquence cardiaque")
        case .heartProfile: tr("Profil de fréquence cardiaque")
        case .recovery: tr("Récupération cardiaque")
        case .zones: tr("Zones cardiaques")
        case .energy: tr("Énergie")
        case .load: tr("Charge d’entraînement")
        case .focus: tr("Origine de la charge")
        case .weather: tr("Météo")
        case .air: tr("Air et pollens")
        case .sleep: tr("Sommeil")
        case .gear: tr("Équipement")
        case .signal: tr("Signal GPS")
        case .source: tr("Source et mesures manquantes")
        case .memories: tr("Souvenirs")
        }
    }

    public var section: Section? {
        switch self {
        case .muscles, .strengthFlow, .strengthEffort, .strengthSets: .strength
        case .strengthProgress, .strengthWeek: .progress
        case .map, .context, .memories: nil
        case .splits, .time, .pace, .speed, .power, .dynamics, .elevation, .profile, .media: .effort
        case .heart, .heartProfile, .recovery, .zones: .heart
        case .energy, .load, .focus: .load
        case .weather, .air, .sleep: .conditions
        case .gear, .signal, .source: .about
        }
    }

    /// Une séance de musculation n'a ni allure ni foulée ; une course n'a pas de séries.
    public func suits(strength: Bool) -> Bool {
        switch self {
        case .splits, .pace, .speed, .power, .dynamics, .elevation, .profile, .signal: !strength
        default: section == .strength || section == .progress ? strength : true
        }
    }
}

/// Ordre et cartes masquées de la page d'une activité. La musculation a sa propre page : ses choix ne
/// touchent pas celle des autres sports.
public struct SessionLayout: Equatable, RawRepresentable, Sendable {
    public let isStrength: Bool
    public var order: [SessionCard]
    public var hidden: Set<SessionCard>

    /// Le travail fait, son déroulé, ce qu'il a coûté, la progression, puis la récupération et les souvenirs.
    private static let strengthOrder: [SessionCard] = {
        let cards: [SessionCard] = [.muscles, .strengthSets, .strengthFlow, .strengthEffort,
            .map, .time, .media, .heart, .heartProfile, .recovery, .zones,
            .energy, .load, .focus,
            .strengthProgress, .strengthWeek, .context,
            .weather, .air, .sleep, .gear, .source, .memories]
        return cards + SessionCard.allCases.filter { !cards.contains($0) }
    }()
    private static let strengthHidden: Set<SessionCard> = [.time, .media, .heart, .heartProfile, .recovery, .zones, .weather, .air, .gear, .source]

    private static func original(_ strength: Bool) -> [SessionCard] { strength ? strengthOrder : SessionCard.allCases }

    public var visible: [SessionCard] { order.filter { !hidden.contains($0) } }
    /// Les titres de rubrique n'ont de sens que dans l'ordre d'origine.
    public var isOriginalOrder: Bool { order == Self.original(isStrength) }

    /// Cartes utiles à ce sport ; les autres gardent leur place quand on les déplace.
    public var suited: [SessionCard] { order.filter { $0.suits(strength: isStrength) } }

    public mutating func reorder(_ cards: [SessionCard]) {
        guard Set(cards) == Set(suited) else { return }
        var next = cards.makeIterator()
        order = order.map { $0.suits(strength: isStrength) ? next.next() ?? $0 : $0 }
    }

    private struct Stored: Codable { let order: [String], hidden: [String], strength: Bool? }

    public init(strength: Bool = false) {
        isStrength = strength
        order = Self.original(strength)
        hidden = strength ? Self.strengthHidden : []
    }

    public init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        isStrength = stored.strength == true
        hidden = Set(stored.hidden.compactMap(SessionCard.init(rawValue:)))
        order = []
        for card in stored.order.compactMap(SessionCard.init(rawValue:)) where !order.contains(card) { order.append(card) }
        // Une carte ajoutée par une mise à jour prend place juste après celle qui la précède à l'origine.
        let original = Self.original(isStrength)
        for (index, card) in original.enumerated() where !order.contains(card) {
            let place = index > 0 ? order.firstIndex(of: original[index - 1]).map { $0 + 1 } : 0
            order.insert(card, at: place ?? order.count)
        }
    }

    /// Sans cette égalité, Swift comparerait les textes JSON, dont l'ordre des clés varie d'un encodage à l'autre.
    public static func == (a: Self, b: Self) -> Bool { a.isStrength == b.isStrength && a.order == b.order && a.hidden == b.hidden }

    public var rawValue: String {
        let value = Stored(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted(), strength: isStrength ? true : nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
