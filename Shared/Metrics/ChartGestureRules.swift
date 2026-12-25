import Foundation

/// Règles d'arbitrage entre la lecture d'un graphique et le défilement de la page.
///
/// - glissement vertical : la page défile immédiatement, le graphique ne retient rien ;
/// - glissement nettement horizontal : exploration de la courbe. Dans un carrousel,
///   un balayage vif change de graphique, un glissement posé lit la courbe ;
/// - maintien immobile : lecture détaillée. Le premier mouvement franc décide :
///   horizontal, le curseur suit le doigt et la page reste fixe ; vertical, la main
///   est rendue au défilement ;
/// - relâchement : aucun état conservé en dehors de la valeur sélectionnée.
///
/// Les décisions sont pures afin d'être vérifiées sans interface.
public enum ChartGestureRules {
    /// Rapport horizontal/vertical exigé pour préférer l'exploration au défilement.
    public static let horizontalDominance = 1.4
    /// Vitesse (points/s) au-delà de laquelle un geste horizontal change de page dans un carrousel.
    public static let carouselFlickSpeed = 320.0
    /// Durée d'un maintien. Assez longue pour ne pas gêner un défilement hésitant.
    public static let holdDuration = 0.28
    /// Mouvement toléré pendant le maintien, en points.
    public static let holdTolerance = 8.0
    /// Mouvement à partir duquel la direction d'un maintien est tranchée, en points.
    /// Inférieur au seuil de démarrage d'un défilement UIKit (environ 10 points).
    public static let decisionDistance = 7.0

    public enum HoldOutcome: Sendable, Equatable {
        case undecided
        case explore
        case scroll
    }

    /// Vrai si la vitesse initiale traduit une exploration horizontale volontaire.
    public static func starts_exploration(velocityX: Double, velocityY: Double) -> Bool {
        guard velocityX.isFinite, velocityY.isFinite, velocityX != 0 else { return false }
        return abs(velocityX) > horizontalDominance * abs(velocityY)
    }

    /// Dans un carrousel, seul un glissement posé explore ; le balayage vif reste à la pagination.
    public static func starts_exploration_in_carousel(velocityX: Double, velocityY: Double) -> Bool {
        starts_exploration(velocityX: velocityX, velocityY: velocityY) && abs(velocityX) < carouselFlickSpeed
    }

    /// Direction choisie après un maintien, à partir du déplacement total.
    public static func resolve_hold(dx: Double, dy: Double) -> HoldOutcome {
        guard dx.isFinite, dy.isFinite, hypot(dx, dy) >= decisionDistance else { return .undecided }
        // À égalité, le maintien exprime déjà l'intention de lire : l'exploration l'emporte.
        return abs(dy) > abs(dx) ? .scroll : .explore
    }
}
