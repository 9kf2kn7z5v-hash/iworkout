import Foundation
import Network

/// Moniteur du chemin réseau (NWPathMonitor) : conserve le dernier état connu,
/// lu ponctuellement par l'échantillonneur de connectivité de la séance (~1/min).
/// Le callback NWPath arrive sur une file arbitraire : un verrou protège la lecture.
public final class ConnectivityMonitor: @unchecked Sendable {

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var lastPath: NWPath?

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.record(path)
        }
    }

    private func record(_ path: NWPath) {
        lock.lock()
        lastPath = path
        lock.unlock()
    }

    /// Démarre l'écoute du chemin réseau.
    public func start() {
        monitor.start(queue: .global())
    }

    /// Arrête l'écoute.
    public func stop() {
        monitor.cancel()
    }

    /// Dernier chemin réseau connu (nil avant la première mise à jour).
    public func current_path() -> NWPath? {
        lock.lock()
        defer { lock.unlock() }
        return lastPath
    }
}
