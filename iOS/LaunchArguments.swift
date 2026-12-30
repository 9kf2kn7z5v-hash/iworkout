import Foundation
import SwiftUI
import iWorkoutShared

/// Écran de vérification activable par argument de lancement (simulateur) :
/// permet de capturer un écran précis sans interaction manuelle.
/// Aucun effet si l'argument est absent.
/// Usage : xcrun simctl launch booted <bundleID> --demo-screen stats|detail
enum DemoScreen: String {
    case home
    case activities
    case detail
    case stats
    case trends
    case settings
    case live
}

enum LaunchArguments {

    /// Écran de vérification demandé (nil si l'argument est absent).
    static func demo_screen() -> DemoScreen? {
        let arguments = ProcessInfo.processInfo.arguments
        var result: DemoScreen?
        if let index = arguments.firstIndex(of: "--demo-screen"), index + 1 < arguments.count {
            if let screen = DemoScreen(rawValue: arguments[index + 1]) {
                result = screen
            }
        }
        return result
    }

    /// Vrai si un écran de vérification est demandé (la synchro au démarrage est alors ignorée).
    static var is_demo_mode: Bool {
        demo_screen() != nil
    }

    /// Valeur suivant un argument de vérification.
    static func value(_ name: String) -> String? {
        guard is_demo_mode else { return nil }
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Langue des vérifications d'écran : le français, sauf avec `--demo-language en`, `es` ou `system`. Nil hors vérification.
    static var language: String? { is_demo_mode ? value("--demo-language") ?? AppLanguage.french.rawValue : nil }

    /// Les tests d'écran ne déclenchent pas la demande de notifications, sauf avec `--demo-notify 1`.
    static var hides_permissions: Bool { is_demo_mode && value("--demo-notify") == nil }

    static func demo_metric() -> String? { value("--demo-metric") }

    /// Vrai si le jeu de séances de test doit être semé (`--demo-sessions seed`) :
    /// exclusivement pour la vérification visuelle sur simulateur ; l'app en
    /// production ne reçoit jamais cet argument.
    static func demo_sessions_seed() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--demo-sessions"), index + 1 < arguments.count {
            return arguments[index + 1] == "seed"
        }
        return false
    }

    /// Historique simulé de quinze mois (`--demo-sessions history`), Debug uniquement.
    static func demo_sessions_history() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--demo-sessions"), index + 1 < arguments.count {
            return arguments[index + 1] == "history"
        }
        return false
    }

    /// Textes agrandis en mode vérification (`--demo-large-text`) : force la
    /// taille dynamique XXXL sur les éléments qui suivent la catégorie système
    /// (titres, onglets). Le réglage système n'est pas pilotable en simulateur
    /// headless ; cet argument reproduit son effet pour la capture. Absent au
    /// lancement normal et sans effet hors mode démonstration.
    static func demo_large_text() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        var result = false
        if arguments.contains("--demo-large-text") {
            result = true
        }
        return result
    }
}
