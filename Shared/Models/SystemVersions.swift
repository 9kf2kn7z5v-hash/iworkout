import Foundation

/// Versions de watchOS et d'iOS au moment d'une séance. Une version connue n'est jamais remplacée :
/// une mise à jour ultérieure des appareils ne change pas les séances passées.
public struct SystemVersions: Codable, Hashable, Sendable {
    public private(set) var watch: String?
    public private(set) var phone: String?
    /// Santé a été interrogée assez longtemps après la séance : ce qui manque n'existe pas.
    public private(set) var isSettled = false

    public init(watch: String? = nil, phone: String? = nil) {
        self.watch = watch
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
        let isKnown = watch != nil && phone != nil
        let isOld = now.timeIntervalSince(sessionStart) > Self.settlingDelay
        isSettled = isSettled || isKnown || (isOld && (watch != nil || phone != nil))
    }

    /// « 26.6.1 », ou nil pour une version que Santé ne connaît pas.
    public static func text(_ version: OperatingSystemVersion) -> String? {
        guard version.majorVersion > 0 else { return nil }
        return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }
}
