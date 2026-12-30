import Foundation

/// Une donnée affichable sur la montre pendant une séance.
public enum WatchMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    case elapsed, distance, pace, averagePace, lastKilometer, kilometer, speed, averageSpeed
    case heart, averageHeart, zoneTime
    case power, averagePower, cadence, stride, contact, oscillation
    case calories, moveRing, rings, climb, altitude, wind, temperature
    case sets, reps, volume

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .elapsed: tr("Durée")
        case .distance: tr("Distance")
        case .pace: tr("Allure actuelle")
        case .averagePace: tr("Allure moyenne")
        case .lastKilometer: tr("Allure du dernier km")
        case .kilometer: tr("Kilomètre en cours")
        case .speed: tr("Vitesse actuelle")
        case .averageSpeed: tr("Vitesse moyenne")
        case .heart: tr("Fréquence cardiaque")
        case .averageHeart: tr("FC moyenne")
        case .zoneTime: tr("Temps dans la zone")
        case .power: tr("Puissance actuelle")
        case .averagePower: tr("Puissance moyenne")
        case .cadence: tr("Cadence")
        case .stride: tr("Longueur de foulée")
        case .contact: tr("Contact au sol")
        case .oscillation: tr("Oscillation verticale")
        case .calories: tr("Calories actives")
        case .moveRing: tr("Anneau Bouger")
        case .rings: tr("Les trois anneaux")
        case .climb: tr("Dénivelé positif")
        case .altitude: tr("Altitude")
        case .wind: tr("Vent")
        case .temperature: tr("Température")
        case .sets: tr("Séries faites")
        case .reps: tr("Répétitions")
        case .volume: tr("Poids soulevé")
        }
    }

    public var symbol: String {
        switch self {
        case .elapsed: "stopwatch"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .pace, .averagePace, .speed, .averageSpeed: "speedometer"
        case .lastKilometer, .kilometer: "flag"
        case .heart, .averageHeart: "heart.fill"
        case .zoneTime: "chart.bar.fill"
        case .power, .averagePower: "bolt.fill"
        case .cadence: "metronome"
        case .stride, .contact, .oscillation: "shoeprints.fill"
        case .calories: "flame.fill"
        case .moveRing: "circle"
        case .rings: "circle.circle"
        case .climb, .altitude: "mountain.2.fill"
        case .wind: "wind"
        case .temperature: "thermometer.medium"
        case .sets: "checkmark.circle"
        case .reps: "repeat"
        case .volume: "scalemass"
        }
    }

    /// Vrai si la montre peut mesurer cette donnée pendant ce sport.
    public func isAvailable(for sport: WorkoutSport) -> Bool {
        switch self {
        case .elapsed, .heart, .averageHeart, .zoneTime, .calories, .moveRing, .rings: true
        case .distance, .pace, .averagePace, .lastKilometer, .kilometer, .speed, .averageSpeed: sport.hasDistance
        case .power, .averagePower, .cadence, .stride, .contact, .oscillation: sport.isRun
        case .climb, .altitude, .wind, .temperature: sport.isOutdoor
        case .sets, .reps, .volume: sport == .strength
        }
    }

    public static func available(for sport: WorkoutSport) -> [WatchMetric] { allCases.filter { $0.isAvailable(for: sport) } }
}

/// Contenu de la mini boussole posée sur un écran de mesures.
public enum WatchCompassStyle: String, Codable, CaseIterable, Sendable {
    case wind, heading, hidden

    public var title: String {
        switch self {
        case .wind: tr("Vent")
        case .heading: tr("Cap")
        case .hidden: tr("Masquée")
        }
    }
}

/// Un écran de la séance, avec les données choisies.
public struct WatchScreen: Codable, Hashable, Sendable, Identifiable {
    /// Dessin d'un écran de musculation que l'on peut retirer.
    public enum Part: String, Codable, CaseIterable, Sendable, Identifiable {
        case figure, rings, gauge
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .figure: tr("Mannequin")
            case .rings: tr("Anneaux d’activité")
            case .gauge: tr("Jauge d’intensité")
            }
        }
    }

    public enum Kind: String, Codable, CaseIterable, Sendable {
        case metrics, sets, strength, zones, rings, elevation, power, compass, partner, map

        public var title: String {
            switch self {
            case .metrics: tr("Mesures")
            case .sets: tr("Séries")
            case .strength: tr("Intensité et anneaux")
            case .zones: tr("Zones cardiaques")
            case .rings: tr("Anneaux d’activité")
            case .elevation: tr("Dénivelé")
            case .power: tr("Puissance")
            case .compass: tr("Boussole")
            case .partner: tr("Partenaire virtuel")
            case .map: tr("Carte")
            }
        }

        public var symbol: String {
            switch self {
            case .metrics: "list.number"
            case .sets: "dumbbell.fill"
            case .strength: "gauge.with.needle"
            case .zones: "heart.fill"
            case .rings: "circle.circle"
            case .elevation: "mountain.2.fill"
            case .power: "bolt.fill"
            case .compass: "location.north.circle.fill"
            case .partner: "figure.run.circle"
            case .map: "map.fill"
            }
        }

        /// Nombre de données qui tiennent sur l'écran, à côté de son dessin.
        public var capacity: Int {
            switch self {
            case .metrics: 5
            case .zones, .sets, .strength: 3
            case .elevation, .power: 2
            case .rings, .compass, .partner, .map: 0
            }
        }

        /// Dessins que l'on peut retirer de l'écran.
        public var parts: [Part] {
            switch self {
            case .sets: [.figure]
            case .strength: [.rings, .gauge]
            default: []
            }
        }

        /// Données remises si l'écran n'en a plus ; vide si l'écran s'en passe.
        var fallback: [WatchMetric] {
            switch self {
            case .sets: []
            case .strength: [.elapsed, .heart, .calories]
            default: [.elapsed]
            }
        }

        /// Les trois anneaux sont déjà dessinés sur l'écran d'intensité.
        public func accepts(_ metric: WatchMetric, for sport: WorkoutSport) -> Bool {
            metric.isAvailable(for: sport) && !(self == .strength && metric == .rings)
        }

        public func isAvailable(for sport: WorkoutSport) -> Bool {
            switch self {
            case .metrics, .zones, .rings: true
            case .sets, .strength: sport == .strength
            case .elevation, .compass, .map: sport.isOutdoor
            case .power, .partner: sport.isRun
            }
        }
    }

    public let id: String
    public var kind: Kind
    /// Nom choisi ; seuls les écrans de mesures en ont un.
    public var name: String?
    public var metrics: [WatchMetric]
    public var compass: WatchCompassStyle
    public var isShown: Bool
    /// Dessins retirés de l'écran.
    public private(set) var hiddenParts: [Part]

    public init(id: String, kind: Kind, name: String? = nil, metrics: [WatchMetric] = [], compass: WatchCompassStyle = .hidden, isShown: Bool = true, hiddenParts: [Part] = []) {
        self.id = id; self.kind = kind; self.name = name; self.metrics = metrics; self.compass = compass; self.isShown = isShown
        self.hiddenParts = Part.allCases.filter(hiddenParts.contains)
    }

    public func shows(_ part: Part) -> Bool { kind.parts.contains(part) && !hiddenParts.contains(part) }
    public mutating func show(_ part: Part, _ isOn: Bool) { hiddenParts = Part.allCases.filter { $0 == part ? !isOn : hiddenParts.contains($0) } }

    public var title: String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return kind.title }
        // Les écrans d'origine portent un nom français, traduit ici ; un nom choisi reste tel quel.
        return tr(stored: name)
    }

    private enum CodingKeys: String, CodingKey { case id, kind, name, metrics, compass, isShown, hiddenParts }

    /// Une donnée inconnue (iPhone plus récent que la montre) est ignorée, pas tout l'écran.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = try container.decode(Kind.self, forKey: .kind)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        metrics = try (container.decodeIfPresent([String].self, forKey: .metrics) ?? []).compactMap(WatchMetric.init)
        compass = try container.decodeIfPresent(String.self, forKey: .compass).flatMap(WatchCompassStyle.init) ?? .hidden
        isShown = try container.decodeIfPresent(Bool.self, forKey: .isShown) ?? true
        hiddenParts = try (container.decodeIfPresent([String].self, forKey: .hiddenParts) ?? []).compactMap(Part.init)
    }
}

extension WatchScreen {
    /// Muscle, série en cours et repos : c'est ici que les séries se notent.
    static let sets = WatchScreen(id: "sets", kind: .sets, metrics: [.heart])
}

/// Écrans de la montre, choisis sport par sport. Un sport absent garde l'affichage d'origine.
public struct WatchLayouts: Codable, Hashable, Sendable {
    public static let maximum = 12
    private var sports: [String: [WatchScreen]] = [:]

    public init() {}

    private struct Readable: Decodable {
        let screen: WatchScreen?
        init(from decoder: Decoder) { screen = try? WatchScreen(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: [Readable]].self)
        sports = raw.mapValues { $0.compactMap(\.screen) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(sports)
    }

    public func isCustom(_ sport: WorkoutSport) -> Bool { sports[sport.rawValue] != nil }
    public mutating func reset(_ sport: WorkoutSport) { sports[sport.rawValue] = nil }

    /// Tous les écrans du sport, dans l'ordre, y compris ceux qui sont masqués.
    public subscript(sport: WorkoutSport) -> [WatchScreen] {
        get { sports[sport.rawValue].map { Self.checked($0, for: sport) } ?? Self.standard(for: sport) }
        set { sports[sport.rawValue] = Self.checked(newValue, for: sport) }
    }

    /// Écrans montrés pendant la séance : il en reste toujours un.
    public func shown(for sport: WorkoutSport) -> [WatchScreen] {
        let all = self[sport], shown = all.filter(\.isShown)
        return shown.isEmpty ? Array(all.prefix(1)) : shown
    }

    /// Retire ce que le sport ou l'écran n'accepte pas. Seuls les écrans de mesures peuvent se répéter.
    static func checked(_ stored: [WatchScreen], for sport: WorkoutSport) -> [WatchScreen] {
        var screens = stored
        // Un choix fait avant que l'écran des séries soit réglable : il reste devant, comme avant.
        if sport == .strength, !screens.isEmpty, !screens.contains(where: { $0.kind == .sets }) { screens.insert(.sets, at: 0) }
        var ids = Set<String>(), kinds = Set<WatchScreen.Kind>(), result: [WatchScreen] = []
        for var screen in screens where screen.kind.isAvailable(for: sport) && ids.insert(screen.id).inserted {
            guard screen.kind == .metrics || kinds.insert(screen.kind).inserted else { continue }
            var seen = Set<WatchMetric>()
            screen.metrics = Array(screen.metrics.filter { screen.kind.accepts($0, for: sport) && seen.insert($0).inserted }.prefix(screen.kind.capacity))
            if screen.kind.capacity > 0, screen.metrics.isEmpty { screen.metrics = screen.kind.fallback }
            if screen.kind != .metrics || !sport.isOutdoor { screen.compass = .hidden }
            result.append(screen)
        }
        return result.isEmpty ? standard(for: sport) : Array(result.prefix(maximum))
    }

    public static func standard(for sport: WorkoutSport) -> [WatchScreen] {
        let main: [WatchScreen] = switch sport {
        case .run: [.init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .pace, .averagePace, .heart], compass: .wind)]
        case .treadmill: [.init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .pace, .averagePace, .heart])]
        case .walk: [.init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .heart, .rings])]
        case .strength: [.sets, .init(id: "strength", kind: .strength, metrics: WatchScreen.Kind.strength.fallback)]
        }
        return main + [
                .init(id: "zones", kind: .zones, metrics: [.heart, .averageHeart, .zoneTime]),
                .init(id: "rings", kind: .rings),
                .init(id: "elevation", kind: .elevation, metrics: [.climb, .altitude]),
                .init(id: "power", kind: .power, metrics: [.power, .averagePower]),
                .init(id: "compass", kind: .compass),
                .init(id: "partner", kind: .partner)].filter { $0.kind.isAvailable(for: sport) }
            + (sport.hasDistance ? [.init(id: "splits", kind: .metrics, name: "Kilomètres", metrics: [.kilometer, .lastKilometer, .speed, .calories])] : [])
            + (sport.isRun ? [.init(id: "dynamics", kind: .metrics, name: "Technique de course", metrics: [.cadence, .stride, .contact, .oscillation])] : [])
            + (sport.isOutdoor ? [.init(id: "map", kind: .map)] : [])
    }
}
