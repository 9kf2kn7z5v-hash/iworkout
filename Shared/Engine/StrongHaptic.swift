#if os(watchOS)
import WatchKit

/// Vibrations à sentir en courant. watchOS ne règle pas la force : on prend son signal le plus fort
/// (celui des notifications) et on le répète. Le nombre dit ce qui s'est passé.
@MainActor
public enum StrongHaptic: Int {
    /// Changement d'écran, musique, décompte.
    case tap = 1
    /// Départ ou reprise.
    case go = 2
    /// Pause, fin, abandon ou erreur.
    case halt = 3

    /// Plus rapproché, watchOS ignore le signal suivant.
    private static let gap = Duration.milliseconds(700)
    private static var burst: Task<Void, Never>?

    /// Une nouvelle vibration remplace la rafale en cours, sauf un simple changement d'écran.
    public func play() {
        if self == .tap, Self.burst != nil { return }
        Self.burst?.cancel()
        WKInterfaceDevice.current().play(.notification)
        guard rawValue > 1 else { return }
        Self.burst = Task {
            for _ in 1..<rawValue {
                do { try await Task.sleep(for: Self.gap) } catch { return }
                WKInterfaceDevice.current().play(.notification)
            }
            Self.burst = nil
        }
    }
}
#endif
