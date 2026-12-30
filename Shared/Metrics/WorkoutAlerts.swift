import Foundation

/// Vibrations et affichages réglés sur la montre, depuis l'écran de départ ou pendant la séance.
public enum SessionAlert: String, CaseIterable, Sendable, Identifiable {
    case kilometer, segment, zone, state, touch, banner, largeDimmed

    public var id: String { rawValue }
    public var key: String { "workoutAlert-" + rawValue }
    public static let vibrations: [SessionAlert] = [.kilometer, .segment, .zone, .state, .touch]

    public var title: String {
        switch self {
        case .kilometer: tr("Chaque kilomètre")
        case .segment: tr("Segments guidés")
        case .zone: tr("Zone cardiaque")
        case .state: tr("Départ, pause et fin")
        case .touch: tr("Changement d’écran")
        case .banner: tr("Afficher l’alerte")
        case .largeDimmed: tr("Grands chiffres")
        }
    }

    /// Une zone change souvent autour de sa limite : cette vibration se choisit.
    public var isOnByDefault: Bool { self != .zone && self != .largeDimmed }
    public func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: key) as? Bool ?? isOnByDefault }
    public var isOn: Bool { isOn() }
}

/// Repère les kilomètres franchis et les changements de zone installés. L'appelant donne l'heure.
public struct WorkoutAlertTracker: Sendable, Equatable {
    public enum Event: Sendable, Equatable {
        /// Kilomètre terminé et temps actif mis pour le courir.
        case kilometer(Int, seconds: TimeInterval)
        case zone(Int)
    }

    /// Durée passée dans une nouvelle zone avant de la signaler.
    public static let zoneDelay: TimeInterval = 10
    private var meters = 0.0
    private var seconds = 0.0
    private var lastMark = 0.0
    private var zone: Int?
    private var candidate: (zone: Int, since: TimeInterval)?

    public init() {}

    public static func == (a: Self, b: Self) -> Bool {
        a.meters == b.meters && a.seconds == b.seconds && a.lastMark == b.lastMark && a.zone == b.zone
            && a.candidate?.zone == b.candidate?.zone && a.candidate?.since == b.candidate?.since
    }

    /// `seconds` : temps actif, pauses exclues.
    public mutating func update(meters newMeters: Double, seconds newSeconds: TimeInterval, zone newZone: Int?) -> [Event] {
        var events: [Event] = []
        let before = Int(meters / 1000), after = Int(newMeters / 1000)
        if newMeters > meters, after > before {
            // La distance arrive par paquets : l'instant du passage est interpolé.
            let share = (Double(after) * 1000 - meters) / (newMeters - meters)
            let mark = seconds + (newSeconds - seconds) * share
            // Plusieurs kilomètres d'un coup, après une coupure : une seule alerte, au temps moyen.
            events.append(.kilometer(after, seconds: (mark - lastMark) / Double(after - before)))
            lastMark = mark
        }
        // Entre deux paquets, la distance ne bouge pas : le temps du dernier relevé reste la référence.
        if newMeters > meters { meters = newMeters; seconds = newSeconds }
        if let newZone, newZone != zone {
            if candidate?.zone != newZone { candidate = (newZone, newSeconds) }
            if let since = candidate?.since, zone == nil || newSeconds - since >= Self.zoneDelay {
                if zone != nil { events.append(.zone(newZone)) }
                zone = newZone
                candidate = nil
            }
        } else { candidate = nil }
        return events
    }
}

/// Alerte montrée quelques secondes sur la montre.
public struct WorkoutNotice: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let value: String
    public let zone: Int?
    public init(title: String, value: String, zone: Int? = nil) { id = UUID(); self.title = title; self.value = value; self.zone = zone }
}
