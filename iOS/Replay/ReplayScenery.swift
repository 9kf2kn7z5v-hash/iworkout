import CoreGraphics
import Foundation
import iWorkoutShared

/// Décor de la vidéo 3D, prêt pour la carte graphique : sols, rues, bâtiments, arbres et tracé.
/// Il ne dépend pas du style ; seules les couleurs changent.
struct ReplayScenery: Sendable {
    /// Sols, dans l'ordre où ils se recouvrent. Le numéro désigne aussi la couleur dans la palette.
    enum Ground: Int, CaseIterable, Sendable { case town, grass, wood, sand, water, path, street, avenue, rail }

    struct FlatVertex { var place: SIMD2<Float>, kind: Float }
    struct BuildingVertex {
        var place: SIMD2<Float>, anchor: SIMD2<Float>
        /// Direction horizontale du mur ; nulle pour un toit.
        var facing: SIMD2<Float>
        /// Position le long du mur et hauteur, en mètres.
        var wall: SIMD2<Float>
        var seed: Float, height: Float
    }
    struct Tree { var place: SIMD2<Float>, height: Float, seed: Float }
    struct RouteVertex { var place: SIMD2<Float>, side: SIMD2<Float>, up: Float, time: Float }

    /// Carré décrit par `field` et par les tuiles.
    let origin: SIMD2<Float>
    let side: Float
    /// Largeur du décor autour du tracé, en mètres.
    let margin: Float
    let flats: [FlatVertex]
    let buildings: [BuildingVertex]
    let trees: [Tree]
    let route: [RouteVertex]
    /// Par case : distance au tracé, instant d'apparition, instant du passage le plus proche, carte connue alentour (0 à 1).
    let field: [SIMD4<Float>]
    static let fieldSize = 192
    /// Écart moyen entre deux arbres. Il s'agrandit avec le décor pour borner leur nombre.
    var treeStep: Float { Self.treeStep(side) }
    private static func treeStep(_ side: Float) -> Float { max(11, side / 190) }

    enum Failure: Error { case noMap }

    // MARK: Tuiles

    private struct TileIndex: Hashable { let zoom: Int, x: Int, y: Int }

    private static let layers: Set<String> = ["landcover", "landuse", "park", "water", "waterway", "transportation", "building", "aeroway"]

    private static let network: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 80 << 20, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("replay-tiles"))
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }()

    private struct Source: Decodable { let tiles: [String], maxzoom: Int? }

    private static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await network.data(from: url)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.noMap }
        // Une tuile absente (pleine mer) est une tuile vide.
        if status == 404 || status == 204 { return Data() }
        guard status == 200 else { throw Failure.noMap }
        return data
    }

    private static func tiles(around track: ReplayTrack, margin: Float) -> [TileIndex] {
        let points = track.dense(200).joined().map(\.place), low = track.plane.world(-track.half - margin), high = track.plane.world(track.half + margin)
        // Un parcours ramassé est couvert en entier ; un long trajet, seulement le long du tracé.
        let near = low * 16_384, far = high * 16_384
        if (Int(far.x) - Int(near.x) + 1) * (Int(far.y) - Int(near.y) + 1) <= 30 {
            return (Int(near.x)...Int(far.x)).flatMap { x in (Int(near.y)...Int(far.y)).map { TileIndex(zoom: 14, x: x, y: $0) } }
        }
        for zoom in stride(from: 14, through: 7, by: -1) {
            let count = Double(1 << zoom)
            var found: Set<TileIndex> = []
            for point in points {
                let low = track.plane.world(point - margin) * count, high = track.plane.world(point + margin) * count
                for x in Int(low.x)...Int(high.x) { for y in Int(low.y)...Int(high.y) { found.insert(TileIndex(zoom: zoom, x: x, y: y)) } }
                if found.count > 30 { break }
            }
            if found.count <= 30 { return Array(found) }
        }
        return []
    }

    // MARK: Construction

    /// `progress` va de 0 à 1 pendant le chargement et la construction.
    @concurrent static func load(_ track: ReplayTrack, progress: @escaping @Sendable (Double) -> Void) async throws -> ReplayScenery {
        let margin = min(2_600, max(420, track.extent * 0.42)), wanted = tiles(around: track, margin: margin)
        guard !wanted.isEmpty, let index = URL(string: "https://tiles.openfreemap.org/planet") else { throw Failure.noMap }
        let source = try JSONDecoder().decode(Source.self, from: try await fetch(index))
        guard let template = source.tiles.first else { throw Failure.noMap }
        let plane = track.plane, count = Double(1 << wanted[0].zoom), loaded = Set(wanted)
        let xs = Set(wanted.map(\.x)), ys = Set(wanted.map(\.y))
        let field = Field(track, margin: margin, isWhole: wanted.count == xs.count * ys.count) { place in
            let tile = plane.world(place) * count
            return loaded.contains(TileIndex(zoom: wanted[0].zoom, x: Int(tile.x), y: Int(tile.y)))
        }
        var pieces: [Piece] = []
        try await withThrowingTaskGroup(of: Piece.self) { group in
            for tile in wanted {
                group.addTask {
                    let address = template.replacingOccurrences(of: "{z}", with: "\(tile.zoom)").replacingOccurrences(of: "{x}", with: "\(tile.x)").replacingOccurrences(of: "{y}", with: "\(tile.y)")
                    guard let url = URL(string: address) else { throw Failure.noMap }
                    let data = try await fetch(url)
                    try Task.checkCancellation()
                    guard !data.isEmpty, let content = VectorTile(data, layers: layers) else { return Piece() }
                    return Piece(content, tile: (tile.zoom, tile.x, tile.y), plane: plane, field: field, extent: track.extent)
                }
            }
            for try await piece in group {
                pieces.append(piece)
                progress(0.85 * Double(pieces.count) / Double(wanted.count))
            }
        }
        try Task.checkCancellation()
        let scenery = ReplayScenery(track, field: field, pieces: pieces)
        progress(1)
        return scenery
    }

    private init(_ track: ReplayTrack, field: Field, pieces: [Piece]) {
        origin = field.origin
        side = field.side
        margin = field.margin
        self.field = field.cells
        flats = Ground.allCases.flatMap { kind in pieces.flatMap { $0.flats[kind] ?? [] }.map { FlatVertex(place: $0, kind: Float(kind.rawValue)) } }
        // Trop de bâtiments alourdirait la vidéo : les plus proches du parcours sont gardés.
        var blocks = pieces.flatMap(\.blocks), total = blocks.reduce(0) { $0 + $1.vertices.count }
        if total > 1_500_000 {
            blocks.sort { $0.distance < $1.distance }
            while total > 1_500_000, let last = blocks.popLast() { total -= last.vertices.count }
        }
        buildings = blocks.flatMap(\.vertices)
        trees = Self.trees(pieces, field: field, track: track)
        route = Self.tube(track)
    }

    /// Contenu d'une tuile, dans le repère de la vidéo.
    private struct Piece: Sendable {
        struct Block: Sendable { let vertices: [BuildingVertex], distance: Float }
        var flats: [Ground: [SIMD2<Float>]] = [:]
        var blocks: [Block] = []

        init() {}

        init(_ content: VectorTile, tile: (zoom: Int, x: Int, y: Int), plane: ReplayPlane, field: Field, extent: Float) {
            let count = Double(1 << tile.zoom), corner = plane.local(SIMD2(Double(tile.x), Double(tile.y)) / count)
            let size = plane.local(SIMD2(Double(tile.x + 1), Double(tile.y + 1)) / count) - corner
            func place(_ path: [SIMD2<Float>]) -> [SIMD2<Float>] { path.map { corner + $0 * size } }
            // Un côté plus long couperait la planète au lieu d'en suivre la surface.
            let limit = max(25, extent * 0.07)

            func surface(_ feature: VectorTile.Feature, _ kind: Ground) {
                for polygon in feature.polygons { flats[kind, default: []] += PolygonMesher.refined(PolygonMesher.triangles(polygon.map(place)), limit: limit) }
            }
            for feature in content.layers["landcover"] ?? [] {
                switch feature.tags["class"]?.text {
                case "wood": surface(feature, .wood)
                case "sand", "rock": surface(feature, .sand)
                case "grass", "farmland", "wetland": surface(feature, .grass)
                default: break
                }
            }
            for feature in content.layers["landuse"] ?? [] {
                switch feature.tags["class"]?.text {
                case "cemetery", "pitch", "stadium", "zoo", "theme_park", "track", "playground": surface(feature, .grass)
                case "residential", "commercial", "industrial", "retail", "school", "university", "hospital", "suburb", "quarter", "neighbourhood": surface(feature, .town)
                default: break
                }
            }
            // Un parc régional couvre des villes entières : seuls les jardins publics colorent le sol.
            for feature in content.layers["park"] ?? [] where feature.shape == .polygon {
                if ["public_park", "garden", "park"].contains(feature.tags["class"]?.text) { surface(feature, .grass) }
            }
            for feature in content.layers["water"] ?? [] where feature.tags["brunnel"]?.text != "tunnel" { surface(feature, .water) }
            // Sur un long parcours, les rues s'élargissent pour rester visibles.
            let widen = max(1, extent / 2_600).squareRoot()
            for feature in content.layers["waterway"] ?? [] where feature.tags["brunnel"]?.text != "tunnel" {
                let width: Float = feature.tags["class"]?.text == "river" ? 14 : 5
                for path in feature.paths { flats[.water, default: []] += Self.ribbon(place(path), width: width * widen, limit: limit) }
            }
            for feature in content.layers["transportation"] ?? [] where feature.shape == .line && feature.tags["brunnel"]?.text != "tunnel" {
                let kind: Ground, width: Float
                switch feature.tags["class"]?.text {
                case "motorway", "trunk": (kind, width) = (.avenue, 18)
                case "primary": (kind, width) = (.avenue, 15)
                case "secondary": (kind, width) = (.avenue, 13)
                case "tertiary": (kind, width) = (.street, 10)
                case "minor": (kind, width) = (.street, 7.5)
                case "service", "pedestrian": (kind, width) = (.street, 4)
                case "path", "track": (kind, width) = (.path, 2.6)
                case "rail": (kind, width) = (.rail, 2.4)
                default: continue
                }
                for path in feature.paths { flats[kind, default: []] += Self.ribbon(place(path), width: width * widen, limit: limit) }
            }
            for feature in content.layers["building"] ?? [] where !(feature.tags["hide_3d"]?.flag ?? false) {
                let height = Float(feature.tags["render_height"]?.number ?? 6), base = Float(feature.tags["render_min_height"]?.number ?? 0)
                for polygon in feature.polygons {
                    let middle = polygon[0].reduce(SIMD2<Float>.zero, +) / Float(polygon[0].count)
                    // Les tuiles débordent un peu l'une sur l'autre : chaque bâtiment n'est pris qu'une fois.
                    guard middle.x >= 0, middle.x < 1, middle.y >= 0, middle.y < 1 else { continue }
                    let anchor = corner + middle * size, distance = field.value(at: anchor).x
                    guard distance < field.margin else { continue }
                    blocks.append(Block(vertices: Self.building(polygon.map(place), anchor: anchor, base: min(base, height), height: max(3, height)), distance: distance))
                }
            }
        }

        private static func building(_ rings: [[SIMD2<Float>]], anchor: SIMD2<Float>, base: Float, height: Float) -> [BuildingVertex] {
            // Même graine pour les morceaux d'un même îlot de quelques mètres.
            let cell = (anchor / 3).rounded(.down), wave = sin(cell.x * 12.9898 + cell.y * 78.233) * 43_758.547, seed = wave - wave.rounded(.down)
            var result = PolygonMesher.triangles(rings).map { BuildingVertex(place: $0, anchor: anchor, facing: .zero, wall: SIMD2(0, height), seed: seed, height: height) }
            for ring in rings {
                var along: Float = 0
                for index in ring.indices {
                    let a = ring[index], b = ring[(index + 1) % ring.count], gap = b - a, length = (gap * gap).sum().squareRoot()
                    guard length > 0.2 else { continue }
                    // L'extérieur tourne dans le sens horaire à l'écran et les trous à l'inverse : la normale sort toujours.
                    let facing = SIMD2(gap.y, -gap.x) / length
                    func corner(_ place: SIMD2<Float>, _ x: Float, _ y: Float) -> BuildingVertex {
                        BuildingVertex(place: place, anchor: anchor, facing: facing, wall: SIMD2(x, y), seed: seed, height: height)
                    }
                    let low = (corner(a, along, base), corner(b, along + length, base)), high = (corner(a, along, height), corner(b, along + length, height))
                    result += [low.0, low.1, high.1, low.0, high.1, high.0]
                    along += length
                }
            }
            return result
        }

        /// Ruban plat autour d'une ligne, aux angles raccordés.
        static func ribbon(_ source: [SIMD2<Float>], width: Float, limit: Float) -> [SIMD2<Float>] {
            var line: [SIMD2<Float>] = []
            for point in source {
                guard let last = line.last else { line.append(point); continue }
                let gap = point - last, length = (gap * gap).sum().squareRoot()
                guard length > 0.3 else { continue }
                let pieces = max(1, Int((length / limit).rounded(.up)))
                for piece in 1...pieces { line.append(last + gap * Float(piece) / Float(pieces)) }
            }
            guard line.count >= 2 else { return [] }
            let edges = ReplayScenery.sides(line).enumerated().map { (line[$0] + $1 * width / 2, line[$0] - $1 * width / 2) }
            return zip(edges, edges.dropFirst()).flatMap { [$0.0, $1.1, $1.0, $0.0, $0.1, $1.1] }
        }
    }

    /// Direction perpendiculaire à la ligne en chaque point, allongée dans les virages.
    private static func sides(_ line: [SIMD2<Float>]) -> [SIMD2<Float>] {
        func unit(_ value: SIMD2<Float>) -> SIMD2<Float> { let length = (value * value).sum().squareRoot(); return length > 0 ? value / length : .zero }
        return line.indices.map { index in
            let before = unit(line[index] - line[max(0, index - 1)]), after = unit(line[min(line.count - 1, index + 1)] - line[index])
            let along = unit(before + after), reference = after == .zero ? before : after
            let normal = SIMD2(-along.y, along.x), straight = SIMD2(-reference.y, reference.x), cosine = (normal * straight).sum()
            return along == .zero ? straight : normal / max(0.55, cosine)
        }
    }

    /// Tube du tracé : un anneau de huit points à chaque position.
    private static func tube(_ track: ReplayTrack) -> [RouteVertex] {
        let ring = (0...8).map { SIMD2<Float>(cos(Float($0) * .pi / 4), sin(Float($0) * .pi / 4)) }
        return track.dense(max(12, track.extent * 0.02)).flatMap { line -> [RouteVertex] in
            guard line.count >= 2 else { return [] }
            let sides = sides(line.map(\.place))
            var result: [RouteVertex] = []
            result.reserveCapacity(line.count * 48)
            for index in 0..<(line.count - 1) {
                for step in 0..<8 {
                    func vertex(_ point: Int, _ angle: Int) -> RouteVertex {
                        RouteVertex(place: line[point].place, side: sides[point] * ring[angle].x, up: ring[angle].y, time: line[point].time)
                    }
                    let a = vertex(index, step), b = vertex(index + 1, step), c = vertex(index + 1, step + 1), d = vertex(index, step + 1)
                    result += [a, b, c, a, c, d]
                }
            }
            return result
        }
    }

    /// Arbres semés dans les bois et les parcs, jamais sur l'eau, les rues, les bâtiments ou le tracé.
    private static func trees(_ pieces: [Piece], field: Field, track: ReplayTrack) -> [Tree] {
        let size = 1_536, scale = CGFloat(size) / CGFloat(field.side)
        var pixels = [UInt8](repeating: 0, count: size * size)
        pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            func pixel(_ point: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(point.x - field.origin.x) * scale, y: CGFloat(point.y - field.origin.y) * scale) }
            func fill(_ triangles: [SIMD2<Float>], _ gray: CGFloat) {
                context.setFillColor(gray: gray, alpha: 1)
                for index in stride(from: 0, to: triangles.count - 2, by: 3) { context.addLines(between: triangles[index..<(index + 3)].map(pixel)); context.closePath() }
                context.fillPath()
            }
            for (kind, gray) in [(Ground.town, 0.06), (.grass, 0.38), (.wood, 1), (.sand, 0), (.water, 0), (.path, 0), (.street, 0), (.avenue, 0), (.rail, 0)] as [(Ground, CGFloat)] {
                for piece in pieces { fill(piece.flats[kind] ?? [], gray) }
            }
            for piece in pieces { for block in piece.blocks { fill(block.vertices.filter { $0.facing == .zero }.map(\.place), 0) } }
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(max(3, 16 * scale))
            for line in track.lines where line.count >= 2 { context.addLines(between: line.map { pixel($0.place) }) }
            context.strokePath()
        }
        let step = treeStep(field.side), count = Int(field.side / step)
        var random = SystemlessRandom(), result: [Tree] = []
        for row in 0..<count {
            for column in 0..<count {
                let place = field.origin + (SIMD2(Float(column), Float(row)) + SIMD2(random.next(), random.next())) * step, chance = random.next(), seed = random.next()
                guard field.value(at: place).x < field.margin else { continue }
                let x = Int(CGFloat(place.x - field.origin.x) * scale), y = Int(CGFloat(place.y - field.origin.y) * scale)
                // Le bitmap de Core Graphics commence par la ligne du haut, soit y maximal.
                guard x >= 0, y >= 0, x < size, y < size, chance < Float(pixels[(size - 1 - y) * size + x]) / 255 * 0.85 else { continue }
                result.append(Tree(place: place, height: step * (0.75 + 0.6 * seed), seed: seed))
            }
        }
        return result
    }

    /// Suite reproductible : une même séance donne toujours le même décor.
    private struct SystemlessRandom {
        private var state: UInt64 = 0x9e37_79b9_7f4a_7c15
        mutating func next() -> Float {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Float(state >> 40) / Float(1 << 24)
        }
    }

    /// Distances et instants autour du tracé, calculés une fois sur une grille.
    struct Field: Sendable {
        let origin: SIMD2<Float>, side: Float, margin: Float
        let cells: [SIMD4<Float>]

        init(_ track: ReplayTrack, margin: Float, isWhole: Bool, isLoaded: (SIMD2<Float>) -> Bool) {
            let half = max(track.half.x, track.half.y) + margin * 1.1, size = ReplayScenery.fieldSize
            (origin, side, self.margin) = (SIMD2(-half, -half), 2 * half, margin)
            let line = track.dense(max(25, track.extent / 40)).joined(), every = max(1, line.count / 260)
            let samples = line.enumerated().filter { $0.offset % every == 0 }.map { SIMD3($0.element.place.x, $0.element.place.y, $0.element.time) }
            let ring = (0..<8).map { SIMD2<Float>(cos(Float($0) * .pi / 4), sin(Float($0) * .pi / 4)) * margin }
            let near = margin * 0.45, cell = 2 * half / Float(size)
            cells = (0..<size * size).map { index in
                let place = SIMD2(-half, -half) + (SIMD2(Float(index % size), Float(index / size)) + 0.5) * cell
                var closest = Float.infinity, birth = Float.infinity, passed: Float = 0
                for sample in samples {
                    let dx = sample.x - place.x, dy = sample.y - place.y, distance = (dx * dx + dy * dy).squareRoot()
                    if distance < closest { (closest, passed) = (distance, sample.z) }
                    birth = min(birth, sample.z - 0.03 + max(0, distance - near) / margin * 0.12)
                }
                // Le sol s'efface avant le bord des tuiles : la carte ne se coupe jamais net.
                // Hors du champ, rien n'est calculé : la carte y compte comme absente.
                var known: Float = 0
                for direction in ring {
                    for reach: Float in [0.2, 0.4, 0.6, 0.8] {
                        let spot = place + direction * reach
                        if max(abs(spot.x), abs(spot.y)) < half, isLoaded(spot) { known += 1 / 32 }
                    }
                }
                let edge = isWhole ? 1 : max(0, 1 - max(0, closest - margin) / margin)
                return SIMD4(closest, birth, passed, known * edge)
            }
        }

        func value(at place: SIMD2<Float>) -> SIMD4<Float> {
            let size = ReplayScenery.fieldSize, position = ((place - origin) / side * Float(size)).rounded(.down)
            guard position.x >= 0, position.y >= 0, position.x < Float(size), position.y < Float(size) else { return SIMD4(.infinity, 1, 1, 0) }
            return cells[Int(position.y) * size + Int(position.x)]
        }
    }
}
