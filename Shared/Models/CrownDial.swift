import Foundation

/// Réglage d'un poids sur la montre : 1 kg par cran de couronne ou par toucher.
public enum CrownDial {
    /// Nouveau poids après `steps` crans, négatifs vers le bas. Une demie de départ rejoint d'abord le kilo entier suivant.
    public static func turn(_ kilos: Double, steps: Int, limit: Double = 400) -> Double {
        guard steps != 0 else { return kilos }
        let base = steps > 0 ? kilos.rounded(.down) : kilos.rounded(.up)
        return min(limit, max(0, base + Double(steps)))
    }
}
