import Foundation
import CoreMotion

/// Service de cap : encapsule CMMotionManager (référence nord magnétique).
/// Isolé sur l'acteur principal ; les mises à jour motion (file d'attente dédiée) y sautent.
/// Le cap horaire est dérivé du yaw : yaw positif = rotation anti-horaire,
/// donc cap horaire = -yaw normalisé dans [0, 360).
@MainActor
public final class CompassService {

    /// Appelé à chaque mesure de cap brute (date, degrés horaires).
    public var on_heading: ((Date, Double) -> Void)?

    private let manager = CMMotionManager()
    private var isRunning = false

    /// Initialise le service (2 Hz suffisent pour une flèche de cap lissée côté moteur).
    public init() {
        manager.deviceMotionUpdateInterval = 0.2
    }

    public var is_running: Bool {
        isRunning
    }

    public func start() {
        if !isRunning {
            if manager.isDeviceMotionAvailable {
                let frames = CMMotionManager.availableAttitudeReferenceFrames()
                let frame: CMAttitudeReferenceFrame = frames.contains(.xTrueNorthZVertical)
                    ? .xTrueNorthZVertical : .xMagneticNorthZVertical
                guard frames.contains(frame) else { return }
                manager.startDeviceMotionUpdates(
                    using: frame,
                    to: OperationQueue.main
                ) { [weak self] motion, _ in
                    Task { @MainActor in
                        if let motion {
                            let heading = Self.heading_from_yaw(motion.attitude.yaw)
                            self?.on_heading?(Date(), heading)
                        }
                    }
                }
            }
            isRunning = true
        }
    }

    public func stop() {
        if isRunning {
            manager.stopDeviceMotionUpdates()
            isRunning = false
        }
    }

    /// Cap horaire depuis le yaw (radians, positif anti-horaire).
    public static func heading_from_yaw(_ yaw: Double) -> Double {
        WindMath.normalized_degrees(-yaw * 180.0 / .pi)
    }
}
