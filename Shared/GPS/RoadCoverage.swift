import Foundation

/// Routes déjà parcourues, sur une grille d'environ 40 m. Sert à repérer les tronçons nouveaux.
public struct RoadCoverage: Sendable {
    struct Cell: Hashable, Sendable { let row: Int32, column: Int32 }
    static let step = 25.0
    static let degrees = 0.00036
    static let localMeters = 150.0

    private var known: Set<Cell> = []

    public init() {}

    /// Mètres nouveaux et mètres mesurés du tracé, puis ajout à la couverture.
    /// Un point est connu si sa cellule ou une voisine l'est : 40 à 80 m de tolérance GPS.
    public mutating func add(_ shape: RouteShape) -> (new: Double, total: Double) {
        var fresh = 0.0, total = 0.0
        /// Distance déjà faite au premier passage dans chaque cellule de ce tracé.
        var cells: [Cell: Double] = [:]
        for line in shape.segments {
            for (a, b) in zip(line, line.dropFirst()) {
                let length = a.meters(to: b)
                guard length > 0, length < 5_000 else { continue }
                let count = max(1, Int((length / Self.step).rounded(.up)))
                for index in 0..<count {
                    let fraction = (Double(index) + 0.5) / Double(count)
                    let cell = Self.cell(a.latitude + (b.latitude - a.latitude) * fraction, a.longitude + (b.longitude - a.longitude) * fraction)
                    let step = length / Double(count)
                    // Un aller-retour ou un tour de piste ne comptent la route qu'une fois. Les
                    // cellules traversées à l'instant ne sont pas un second passage.
                    let isRepeated = Self.around(cell).contains { (cells[$0] ?? .infinity) < total - Self.localMeters }
                    if !isRepeated, !Self.around(cell).contains(where: known.contains) { fresh += step }
                    if cells[cell] == nil { cells[cell] = total }
                    total += step
                }
            }
        }
        known.formUnion(cells.keys)
        return (fresh, total)
    }

    static func cell(_ latitude: Double, _ longitude: Double) -> Cell {
        // Longitude resserrée selon la latitude : cellules à peu près carrées partout.
        let scale = max(0.05, cos((latitude * 10).rounded() / 10 * .pi / 180))
        return Cell(row: Int32(clamping: Int((latitude / degrees).rounded(.down))), column: Int32(clamping: Int((longitude * scale / degrees).rounded(.down))))
    }

    private static func around(_ cell: Cell) -> [Cell] {
        (-1...1).flatMap { row in (-1...1).map { Cell(row: cell.row + Int32(row), column: cell.column + Int32($0)) } }
    }
}
