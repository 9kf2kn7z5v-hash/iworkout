import Foundation

/// Calcul de l'allure instantanée lissée.
/// Fenêtre glissante sur la distance cumulée : l'allure brute est calculée entre le point
/// le plus ancien de la fenêtre et le point le plus récent, puis lissée par moyenne mobile
/// exponentielle (α = 0.35) pour atténuer le bruit GPS.
public struct PaceTracker: Sendable {

    private struct Point: Sendable {
        let time: TimeInterval
        let distance: Double
    }

    private var points: [Point] = []
    private var smoothedSecPerKm: Double?
    private let windowSeconds: TimeInterval
    private let minDistanceMeters: Double
    private let alpha = 0.35

    public init(windowSeconds: TimeInterval = 30, minDistanceMeters: Double = 20) {
        self.windowSeconds = windowSeconds
        self.minDistanceMeters = minDistanceMeters
    }

    /// Allure instantanée lissée en s/km (nil tant que la fenêtre ne contient pas assez de distance).
    public var currentPaceSecPerKm: Double? {
        smoothedSecPerKm
    }

    /// Distance cumulée du dernier point valide.
    public var totalDistanceMeters: Double {
        points.last?.distance ?? 0
    }

    /// Ajoute un point de distance cumulée (temps relatif à la séance, croissants).
    public mutating func add_point(time: TimeInterval, distance: Double) {
        guard time.isFinite, distance.isFinite, time >= 0, distance >= 0 else { return }
        if let last = points.last {
            // Un plateau est une information valide (arrêt du coureur). Un
            // recul ou un échantillon ancien ne doit pas modifier le lissage.
            guard distance >= last.distance, time > last.time else { return }
        }
        points.append(Point(time: time, distance: distance))
        drop_points_outside_window()
        update_smoothed_pace()
    }

    /// Fait expirer une mesure lorsque le capteur n'a plus fourni de point.
    public mutating func expire_if_stale(at time: TimeInterval) {
        if let last = points.last, time - last.time > windowSeconds {
            reset()
        }
    }

    public mutating func reset() {
        points = []
        smoothedSecPerKm = nil
    }

    private mutating func drop_points_outside_window() {
        // On évince les points antérieurs au début de la fenêtre ; le premier point
        // restant sert de référence pour le calcul de l'allure glissante.
        if let latest = points.last {
            let windowStart = latest.time - windowSeconds
            while points.count > 1 {
                if points[0].time < windowStart {
                    points.removeFirst()
                } else {
                    break
                }
            }
        }
    }

    private mutating func update_smoothed_pace() {
        if points.count < 2 {
            smoothedSecPerKm = nil
        } else {
            let reference = points[0]
            let latest = points[points.count - 1]
            let windowDistance = latest.distance - reference.distance
            let windowTime = latest.time - reference.time
            // L'allure n'est affichée qu'avec une distance minimale fiable dans la fenêtre.
            if windowDistance >= minDistanceMeters && windowTime > 0 {
                let rawPace = (windowTime * 1000.0) / windowDistance
                if let previous = smoothedSecPerKm {
                    smoothedSecPerKm = previous * (1 - alpha) + rawPace * alpha
                } else {
                    smoothedSecPerKm = rawPace
                }
            } else {
                smoothedSecPerKm = nil
            }
        }
    }
}
