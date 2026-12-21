import Foundation

/// Lecture de cap produite par le suivi : valeur lissée + fiabilité.
public struct HeadingReading: Equatable, Sendable {
    /// Cap lissé en degrés [0, 360) (nil tant qu'aucun échantillon).
    public let headingDegrees: Double?
    /// false si les mises à jour sont trop anciennes ou trop instables.
    public let isReliable: Bool

    public init(headingDegrees: Double?, isReliable: Bool) {
        self.headingDegrees = headingDegrees
        self.isReliable = isReliable
    }
}

/// Suivi du cap (boussole) : lissage exponentiel circulaire et détection
/// d'incertitude (données anciennes ou dispersion excessive sur la fenêtre).
/// Logique pure, testable sans matériel.
public struct HeadingTracker: Sendable {

    /// Délai au-delà duquel les dernières mesures sont considérées anciennes.
    public var staleSeconds: TimeInterval
    /// Dispersion maximale tolérée (degrés) sur la fenêtre de stabilité.
    public var instabilityDegrees: Double

    private let windowSeconds: TimeInterval
    private let alpha = 0.4
    private var samples: [(time: TimeInterval, heading: Double)] = []
    private var smoothedHeading: Double?

    public init(staleSeconds: TimeInterval = 3, instabilityDegrees: Double = 45, windowSeconds: TimeInterval = 6) {
        self.staleSeconds = staleSeconds
        self.instabilityDegrees = instabilityDegrees
        self.windowSeconds = windowSeconds
    }

    /// Ajoute une mesure de cap brute (lissage mis à jour immédiatement).
    public mutating func feed(headingDegrees: Double, at time: Date) {
        let normalized = WindMath.normalized_degrees(headingDegrees)
        let timestamp = time.timeIntervalSinceReferenceDate
        samples.append((timestamp, normalized))
        drop_samples_outside_window(reference: timestamp)
        update_smoothed(normalized)
    }

    /// Lecture courante : cap lissé + fiabilité évaluée à l'instant `now`.
    public func reading(now: Date) -> HeadingReading {
        var result = HeadingReading(headingDegrees: smoothedHeading, isReliable: false)
        if let smoothedHeading {
            let nowStamp = now.timeIntervalSinceReferenceDate
            let isFresh = nowStamp - samples[samples.count - 1].time < staleSeconds
            let windowSamples = samples.filter { nowStamp - $0.time <= windowSeconds }.map { $0.heading }
            let isStable = circular_dispersion(windowSamples) <= instabilityDegrees
            if isFresh && isStable {
                result = HeadingReading(headingDegrees: smoothedHeading, isReliable: true)
            }
        }
        return result
    }

    /// Réinitialise le suivi (nouvelle séance).
    public mutating func reset() {
        samples = []
        smoothedHeading = nil
    }

    private mutating func drop_samples_outside_window(reference: TimeInterval) {
        while samples.count > 1 {
            if reference - samples[0].time > windowSeconds {
                samples.removeFirst()
            } else {
                break
            }
        }
    }

    private mutating func update_smoothed(_ heading: Double) {
        if let previous = smoothedHeading {
            // Écart angulaire le plus court ([-180, 180)) pour traverser 0° sans boucle.
            var delta = heading - previous
            if delta > 180 {
                delta -= 360
            }
            if delta < -180 {
                delta += 360
            }
            smoothedHeading = WindMath.normalized_degrees(previous + delta * alpha)
        } else {
            smoothedHeading = heading
        }
    }

    /// Dispersion circulaire en degrés : 0 = tous alignés, 180 = parfaitement opposés.
    private func circular_dispersion(_ headings: [Double]) -> Double {
        var result: Double = 0
        if headings.count >= 2 {
            var sinSum = 0.0
            var cosSum = 0.0
            for heading in headings {
                let radians = heading * .pi / 180
                sinSum += sin(radians)
                cosSum += cos(radians)
            }
            let magnitude = sqrt(sinSum * sinSum + cosSum * cosSum) / Double(headings.count)
            let clamped = min(1.0, max(-1.0, magnitude))
            result = acos(clamped) * 180 / .pi
        }
        return result
    }
}
