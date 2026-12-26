import Foundation

/// Une donnée affichable sur la montre pendant une séance.
public enum WatchMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    case elapsed, distance, pace, averagePace, lastKilometer, kilometer, speed, averageSpeed
    case heart, averageHeart, zoneTime
    case power, averagePower, cadence, stride, contact, oscillation
    case calories, moveRing, rings, climb, altitude, wind, temperature

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .elapsed: "Durée"
        case .distance: "Distance"
        case .pace: "Allure actuelle"
        case .averagePace: "Allure moyenne"
        case .lastKilometer: "Allure du dernier km"
        case .kilometer: "Kilomètre en cours"
        case .speed: "Vitesse actuelle"
        case .averageSpeed: "Vitesse moyenne"
        case .heart: "Fréquence cardiaque"
        case .averageHeart: "FC moyenne"
        case .zoneTime: "Temps dans la zone"
        case .power: "Puissance actuelle"
        case .averagePower: "Puissance moyenne"
        case .cadence: "Cadence"
        case .stride: "Longueur de foulée"
        case .contact: "Contact au sol"
        case .oscillation: "Oscillation verticale"
        case .calories: "Calories actives"
        case .moveRing: "Anneau Bouger"
        case .rings: "Les trois anneaux"
        case .climb: "Dénivelé positif"
        case .altitude: "Altitude"
        case .wind: "Vent"
        case .temperature: "Température"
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
        }
    }

    /// Vrai si la montre peut mesurer cette donnée pendant ce sport.
    public func isAvailable(for sport: WorkoutSport) -> Bool {
        switch self {
        case .elapsed, .heart, .averageHeart, .zoneTime, .calories, .moveRing, .rings: true
        case .distance, .pace, .averagePace, .lastKilometer, .kilometer, .speed, .averageSpeed: sport.hasDistance
        case .power, .averagePower, .cadence, .stride, .contact, .oscillation: sport.isRun
        case .climb, .altitude, .wind, .temperature: sport.isOutdoor
        }
    }

    public static func available(for sport: WorkoutSport) -> [WatchMetric] { allCases.filter { $0.isAvailable(for: sport) } }
}

/// Contenu de la mini boussole posée sur un écran de mesures.
public enum WatchCompassStyle: String, Codable, CaseIterable, Sendable {
    case wind, heading, hidden

    public var title: String {
        switch self {
        case .wind: "Vent"
        case .heading: "Cap"
        case .hidden: "Masquée"
        }
    }
}

/// Un écran de la séance, avec les données choisies.
public struct WatchScreen: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case metrics, strength, zones, rings, elevation, power, compass, partner, map

        public var title: String {
            switch self {
            case .metrics: "Mesures"
            case .strength: "Intensité et anneaux"
            case .zones: "Zones cardiaques"
            case .rings: "Anneaux d’activité"
            case .elevation: "Dénivelé"
            case .power: "Puissance"
            case .compass: "Boussole"
            case .partner: "Partenaire virtuel"
            case .map: "Carte"
            }
        }

        public var symbol: String {
            switch self {
            case .metrics: "list.number"
            case .strength: "dumbbell.fill"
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
            case .zones: 3
            case .elevation, .power: 2
            case .strength, .rings, .compass, .partner, .map: 0
            }
        }

        public func isAvailable(for sport: WorkoutSport) -> Bool {
            switch self {
            case .metrics, .zones, .rings: true
            case .strength: sport == .strength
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

    public init(id: String, kind: Kind, name: String? = nil, metrics: [WatchMetric] = [], compass: WatchCompassStyle = .hidden, isShown: Bool = true) {
        self.id = id; self.kind = kind; self.name = name; self.metrics = metrics; self.compass = compass; self.isShown = isShown
    }

    public var title: String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return kind.title }
        return name
    }

    private enum CodingKeys: String, CodingKey { case id, kind, name, metrics, compass, isShown }

    /// Une donnée inconnue (iPhone plus récent que la montre) est ignorée, pas tout l'écran.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = try container.decode(Kind.self, forKey: .kind)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        metrics = try (container.decodeIfPresent([String].self, forKey: .metrics) ?? []).compactMap(WatchMetric.init)
        compass = try container.decodeIfPresent(String.self, forKey: .compass).flatMap(WatchCompassStyle.init) ?? .hidden
        isShown = try container.decodeIfPresent(Bool.self, forKey: .isShown) ?? true
    }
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
    static func checked(_ screens: [WatchScreen], for sport: WorkoutSport) -> [WatchScreen] {
        var ids = Set<String>(), kinds = Set<WatchScreen.Kind>(), result: [WatchScreen] = []
        for var screen in screens where screen.kind.isAvailable(for: sport) && ids.insert(screen.id).inserted {
            guard screen.kind == .metrics || kinds.insert(screen.kind).inserted else { continue }
            var seen = Set<WatchMetric>()
            screen.metrics = Array(screen.metrics.filter { $0.isAvailable(for: sport) && seen.insert($0).inserted }.prefix(screen.kind.capacity))
            if screen.kind.capacity > 0, screen.metrics.isEmpty { screen.metrics = [.elapsed] }
            if screen.kind != .metrics || !sport.isOutdoor { screen.compass = .hidden }
            result.append(screen)
        }
        return result.isEmpty ? standard(for: sport) : Array(result.prefix(maximum))
    }

    public static func standard(for sport: WorkoutSport) -> [WatchScreen] {
        let main: WatchScreen = switch sport {
        case .run: .init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .pace, .averagePace, .heart], compass: .wind)
        case .treadmill: .init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .pace, .averagePace, .heart])
        case .walk: .init(id: "main", kind: .metrics, name: "Mesures principales", metrics: [.elapsed, .distance, .heart, .rings])
        case .strength: .init(id: "strength", kind: .strength)
        }
        return [main,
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
