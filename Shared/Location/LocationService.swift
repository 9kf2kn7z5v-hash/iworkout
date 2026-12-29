import Foundation
import CoreLocation

/// Service de positionnement : encapsule CLLocationManager pour la collecte du tracé GPS.
/// Isolé sur l'acteur principal ; les délégués (appelés sur des threads arbitraires) y sautent.
/// La localisation en arrière-plan repose sur le mode workout-processing de l'extension.
@MainActor
public final class LocationService: NSObject, CLLocationManagerDelegate {

    /// Appelé pour chaque nouvelle position reçue (brute, avant filtrage).
    public var on_position: ((GPSSample) -> Void)?
    /// Appelé à chaque changement de statut d'autorisation.
    public var on_authorization: ((CLAuthorizationStatus) -> Void)?

    private let manager = CLLocationManager()
    private var isRunning = false

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 5
        manager.activityType = .fitness
        #if os(iOS)
        // Propriétés indisponibles sur watchOS : la montre ne gère pas la pause auto ni l'indicateur.
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        #endif
    }

    /// Avant le départ on ne bouge pas : chaque relevé compte pour montrer le signal.
    public var reportsStandstill = false {
        didSet { manager.distanceFilter = reportsStandstill ? kCLDistanceFilterNone : 5 }
    }

    public var is_running: Bool {
        isRunning
    }

    /// Pose la question avant le départ, pas pendant les premières secondes de course.
    public func request_permission() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    /// Demande l'autorisation si nécessaire, puis démarre la localisation (fond comprise).
    public func start() {
        if !isRunning {
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            isRunning = true
            on_authorization?(manager.authorizationStatus)
        }
    }

    /// Arrête la localisation (pause ou fin de séance).
    public func stop() {
        if isRunning {
            manager.stopUpdatingLocation()
            isRunning = false
        }
    }

    // MARK: - Délégués (threads arbitraires → saut sur l'acteur principal)

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.on_authorization?(status)
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            for location in locations {
                let sample = GPSSample(
                    timestamp: location.timestamp,
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    altitude: location.altitude,
                    horizontalAccuracy: location.horizontalAccuracy,
                    speedMs: location.speed,
                    verticalAccuracy: location.verticalAccuracy
                )
                self?.on_position?(sample)
            }
        }
    }
}
