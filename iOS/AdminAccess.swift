import Foundation

/// Outils réservés au propriétaire de l'app. L'app n'a pas de comptes : le droit est inscrit à la compilation, par
/// `scripts/deploy-devices.sh` seulement (`IW_ADMIN=YES`). Toute autre version vaut « NO » et ne montre pas ces outils.
enum AdminAccess {
    static let isGranted: Bool = {
        #if DEBUG
        if LaunchArguments.value("--demo-admin") == "1" { return true }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "IWorkoutAdmin") as? String == "YES"
    }()
}
