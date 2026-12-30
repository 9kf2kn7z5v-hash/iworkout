import Foundation
import CoreLocation

/// Vent relatif au déplacement du coureur.
///
/// Conventions documentées :
/// - Directions en degrés horaires, 0° = Nord, 90° = Est, 180° = Sud, 270° = Ouest.
/// - `windFromDegrees` est la direction de PROVENANCE (convention météo : d'où vient le vent).
/// - Direction de DÉPLACEMENT du vent : `windToDegrees = (windFromDegrees + 180) % 360`.
/// - Angle relatif : `relativeAngleRad = radians(windToDegrees − runnerHeadingDegrees)`.
/// - Composante dans l'axe du déplacement : `windAlong = windSpeedMs × cos(relativeAngleRad)`
///     - `windAlong > 0` : vent favorable (dans le sens du déplacement).
///     - `windAlong < 0` : vent de face (opposé au déplacement).
/// - Composante latérale : `windCross = windSpeedMs × sin(relativeAngleRad)`
///     - `windCross > 0` : le vent pousse vers la droite du coureur (vient de sa gauche).
///     - `windCross < 0` : le vent pousse vers la gauche du coureur (vient de sa droite).
///
/// Le cap du coureur doit être lissé (cap moyen par segment ou boussole lissée) :
/// le cap GPS instantané est trop bruité pour cette analyse.
public enum WindRelativeMath {

    public static let formulaVersion = 1

    /// Résultat de la décomposition du vent relatif.
    public struct Result: Codable, Hashable, Sendable {
        /// Composante longitudinale en m/s (> 0 favorable, < 0 de face).
        public let alongMs: Double
        /// Composante latérale en m/s (> 0 pousse à droite, < 0 pousse à gauche).
        public let crossMs: Double
        /// Libellé qualitatif dominant (« de face », « dans le dos », « latéral gauche/droite »…).
        public let label: String

        public init(alongMs: Double, crossMs: Double, label: String) {
            self.alongMs = alongMs
            self.crossMs = crossMs
            self.label = label
        }
    }

    /// Direction de provenance dans le repère du coureur, 0° devant, 90° à droite.
    public static func relative_from_degrees(wind_from: Double, runner_heading: Double) -> Double? {
        guard wind_from.isFinite, runner_heading.isFinite else { return nil }
        return WindMath.normalized_degrees(wind_from - runner_heading)
    }

    /// Côté d'où vient le vent, en quatre secteurs de 90° autour du coureur.
    public enum Side: String, Sendable, CaseIterable {
        case front = "FACE", right = "DROITE", back = "DOS", left = "GAUCHE"
        public var spoken: String {
            switch self {
            case .front: tr("de face")
            case .right: tr("de droite")
            case .back: tr("de dos")
            case .left: tr("de gauche")
            }
        }
    }

    /// `previous` : côté déjà affiché, gardé 8° au-delà de sa limite pour ne pas clignoter entre deux mots.
    public static func side(wind_from: Double, runner_heading: Double, previous: Side? = nil) -> Side? {
        guard let angle = relative_from_degrees(wind_from: wind_from, runner_heading: runner_heading) else { return nil }
        if let previous {
            let center: Double = switch previous { case .front: 0; case .right: 90; case .back: 180; case .left: 270 }
            let gap = abs(angle - center)
            if min(gap, 360 - gap) < 53 { return previous }
        }
        return angle < 45 || angle >= 315 ? .front : angle < 135 ? .right : angle < 225 ? .back : .left
    }

    /// En dessous, on est à l'arrêt : le GPS dérive de quelques mètres et sa direction n'a aucun sens.
    public static let movingSpeedMs = 0.7

    /// Cap vrai sur un déplacement récent suffisant. Aucun cap n'est déduit à l'arrêt.
    public static func recent_runner_heading(points: [GPSSample], now: Date) -> Double? {
        guard let last = points.last, last.hasValidCoordinate, last.speedMs >= movingSpeedMs,
              last.horizontalAccuracy > 0, last.horizontalAccuracy <= 20,
              now.timeIntervalSince(last.timestamp) >= 0,
              now.timeIntervalSince(last.timestamp) <= 10 else { return nil }
        for previous in points.dropLast().reversed().prefix(30) {
            let age = last.timestamp.timeIntervalSince(previous.timestamp)
            if age > 20 { break }
            guard age > 0, previous.hasValidCoordinate, previous.horizontalAccuracy > 0,
                  previous.horizontalAccuracy <= 20 else { continue }
            let a = CLLocation(latitude: previous.latitude, longitude: previous.longitude)
            let b = CLLocation(latitude: last.latitude, longitude: last.longitude)
            if a.distance(from: b) >= max(10, previous.horizontalAccuracy + last.horizontalAccuracy) {
                return initial_bearing_degrees(from_lat: previous.latitude, from_lon: previous.longitude,
                                               to_lat: last.latitude, to_lon: last.longitude)
            }
        }
        return nil
    }

    /// Décompose le vent selon le cap du coureur.
    public static func relative_wind(
        wind_speed_mps speedMs: Double,
        wind_from_degrees fromDegrees: Double,
        runner_heading_degrees headingDegrees: Double
    ) -> Result {
        let toDegrees = WindMath.travel_direction(from_degrees: fromDegrees)
        let relativeRadians = degrees_to_radians(toDegrees - headingDegrees)
        let along = speedMs * cos(relativeRadians)
        let cross = speedMs * sin(relativeRadians)
        let label = label_for(along: along, cross: cross, speed: speedMs)
        return Result(alongMs: along, crossMs: cross, label: label)
    }

    /// Cap horaire moyen d'un segment de tracé : cap initial entre le premier et le dernier
    /// point fiables du segment (le cap instantané point à point est trop bruité).
    public static func segment_heading_degrees(points: [GPSSample]) -> Double? {
        var result: Double?
        if points.count >= 2 {
            let start = points.first!
            let end = points.last!
            let bearing = initial_bearing_degrees(
                from_lat: start.latitude,
                from_lon: start.longitude,
                to_lat: end.latitude,
                to_lon: end.longitude
            )
            result = WindMath.normalized_degrees(bearing)
        }
        return result
    }

    /// Cap initial (degrés horaires) d'un point vers un autre (formule standard des caps).
    public static func initial_bearing_degrees(
        from_lat fromLatitude: Double,
        from_lon fromLongitude: Double,
        to_lat toLatitude: Double,
        to_lon toLongitude: Double
    ) -> Double {
        let lat1 = degrees_to_radians(fromLatitude)
        let lat2 = degrees_to_radians(toLatitude)
        let deltaLon = degrees_to_radians(toLongitude - fromLongitude)
        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        let bearing = atan2(y, x)
        return WindMath.normalized_degrees(radians_to_degrees(bearing))
    }

    /// Libellé qualitatif exprimé par rapport à la PROVENANCE du vent côté coureur
    /// (« de face » = vient d'en face ; « avant-droit » = vient de l'avant-droit…).
    /// La composante dominante (longitudinale vs latérale) décide du libellé.
    private static func label_for(along: Double, cross: Double, speed: Double) -> String {
        var result = "vent nul"
        if speed > 0.5 {
            // Direction de provenance dans le repère du coureur : opposée au déplacement du vent.
            let originX = -along
            let originY = -cross
            let longitudinalDominant = abs(originX) >= abs(originY)
            if longitudinalDominant {
                if originX > 0 {
                    result = "vent de face"
                } else {
                    result = "vent dans le dos"
                }
            } else {
                if originY > 0 {
                    result = "vent latéral (vient de la droite)"
                } else {
                    result = "vent latéral (vient de la gauche)"
                }
            }
        }
        return result
    }

    private static func degrees_to_radians(_ degrees: Double) -> Double {
        degrees * .pi / 180.0
    }

    private static func radians_to_degrees(_ radians: Double) -> Double {
        radians * 180.0 / .pi
    }
}
