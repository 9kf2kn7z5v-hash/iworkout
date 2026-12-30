import Foundation

/// Versions de watchOS et d'iOS au moment d'une séance. Une version connue n'est jamais remplacée :
/// une mise à jour ultérieure des appareils ne change pas les séances passées.
public struct SystemVersions: Codable, Hashable, Sendable {
    public private(set) var watch: String?
    public private(set) var phone: String?
    /// Modèle de la montre qui a enregistré la séance, tel que Santé le note (« Watch6,9 »).
    public private(set) var watchModel: String?
    /// Santé a été interrogée assez longtemps après la séance : ce qui manque n'existe pas.
    public private(set) var isSettled = false

    public init(watch: String? = nil, phone: String? = nil, watchModel: String? = nil) {
        self.watch = watch
        self.watchModel = watchModel
        self.phone = phone
        isSettled = watch != nil && phone != nil
    }

    /// Délai laissé aux mesures de la journée pour arriver dans Santé.
    public static let settlingDelay: TimeInterval = 3 * 86_400

    /// Ajoute seulement ce qui manque. Une réponse entièrement vide ne clôt rien : l'accès à Santé
    /// a pu être refusé.
    public mutating func complete(with found: SystemVersions, sessionStart: Date, now: Date = Date()) {
        watch = watch ?? found.watch
        phone = phone ?? found.phone
        watchModel = watchModel ?? found.watchModel
        let isKnown = watch != nil && phone != nil
        let isOld = now.timeIntervalSince(sessionStart) > Self.settlingDelay
        isSettled = isSettled || isKnown || (isOld && (watch != nil || phone != nil))
    }

    /// Nom commercial de la montre, et « cellulaire » quand le modèle le dit.
    /// Un modèle inconnu reste « Apple Watch » : rien n'est deviné.
    public static func watchName(_ model: String) -> String {
        let numbers = model.dropFirst("Watch".count).split(separator: ",").compactMap { Int($0) }
        guard model.hasPrefix("Watch"), numbers.count == 2 else { return "Apple Watch" }
        // Les tailles se suivent : d'abord sans réseau mobile, puis avec.
        func name(_ series: String, _ first: Int) -> String { "Apple Watch \(series)" + (numbers[1] >= first + 2 ? tr(" cellulaire") : "") }
        switch (numbers[0], numbers[1]) {
        case (4, 1...4): return name("Series 4", 1)
        case (5, 1...4): return name("Series 5", 1)
        case (5, 9...12): return name("SE", 9)
        case (6, 1...4): return name("Series 6", 1)
        case (6, 6...9): return name("Series 7", 6)
        case (6, 10...13): return name("SE 2", 10)
        case (6, 14...17): return name("Series 8", 14)
        case (6, 18): return "Apple Watch Ultra"
        case (7, 1...4): return name("Series 9", 1)
        case (7, 5): return "Apple Watch Ultra 2"
        case (7, 8...11): return name("Series 10", 8)
        case (7, 12): return "Apple Watch Ultra 3"
        case (7, 13...16): return "Apple Watch SE 3"
        case (7, 17...20): return "Apple Watch Series 11"
        default: return "Apple Watch"
        }
    }

    /// « 26.6.1 », ou nil pour une version que Santé ne connaît pas.
    public static func text(_ version: OperatingSystemVersion) -> String? {
        guard version.majorVersion > 0 else { return nil }
        return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }
}
