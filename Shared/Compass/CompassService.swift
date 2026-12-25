import CoreLocation
import Foundation

/// Service de cap : le cap système (`CLHeading`), celui de la boussole native.
/// Il tient compte de l'orientation de l'écran et de la correction du nord vrai ;
/// sans position connue, le nord magnétique est utilisé.
@MainActor
public final class CompassService: NSObject, @MainActor CLLocationManagerDelegate {

    /// Appelé à chaque mesure de cap (date, degrés horaires depuis le nord).
    public var on_heading: ((Date, Double) -> Void)?

    private let manager = CLLocationManager()
    public private(set) var is_running = false

    public override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 1
    }

    public func start() {
        guard !is_running, CLLocationManager.headingAvailable() else { return }
        manager.startUpdatingHeading()
        is_running = true
    }

    public func stop() {
        guard is_running else { return }
        manager.stopUpdatingHeading()
        is_running = false
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard is_running, let degrees = HeadingTracker.degrees(true: newHeading.trueHeading, magnetic: newHeading.magneticHeading,
                                                               accuracy: newHeading.headingAccuracy) else { return }
        on_heading?(newHeading.timestamp, degrees)
    }
}
