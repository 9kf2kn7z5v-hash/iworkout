import Metal
import simd

/// Styles 3D de la vidéo.
enum ReplayStyle: Sendable { case city, planet, night }

/// Dessine le décor image par image, hors écran. Rien n'est affiché : chaque image est rendue dans
/// une mémoire lisible, puis copiée dans la vidéo.
final class ReplayRenderer {
    enum Failure: Error { case unavailable }

    static let width = 1080, height = 1920
    private static let samples = 4, shadowSize = 4_096

    private let device: MTLDevice, queue: MTLCommandQueue
    private let style: ReplayStyle, track: ReplayTrack, scenery: ReplayScenery
    private let flats, buildings, trees, route: MTLBuffer?
    private let output: MTLBuffer
    private let rowBytes = (ReplayRenderer.width * 4 + 255) / 256 * 256
    private let field, color, depth, resolved, final, shadow: MTLTexture
    private let glow: [MTLTexture]
    private let library: MTLLibrary
    private var pipelines: [Stage: MTLRenderPipelineState] = [:]
    private let depthOff, depthWrite, depthRead, depthHidden: MTLDepthStencilState
    private let look: Look
    private let path: [SIMD2<Float>]
    /// Cap de la vue finale : le parcours s'y présente dans sa longueur, du bas vers le haut de l'image.
    private let upright: Float

    private enum Stage: CaseIterable { case flat, base, baseDepth, building, tree, route, hidden, ball, sky, buildingShadow, treeShadow, bright, blur, finish }

    private struct Uniforms {
        var view = matrix_identity_float4x4, shadow = matrix_identity_float4x4
        var eye = SIMD4<Float>.zero, sun = SIMD4<Float>.zero, field = SIMD4<Float>.zero, clock = SIMD4<Float>.zero, fade = SIMD4<Float>.zero
        var ambient = SIMD4<Float>.zero, light = SIMD4<Float>.zero, paper = SIMD4<Float>.zero, routeColor = SIMD4<Float>.zero
        var ground = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
        var walls = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
        var leaves = (SIMD4<Float>.zero, SIMD4<Float>.zero)
    }

    private struct Finish { var top, middle, bottom, halo, disc, options: SIMD4<Float> }
    private struct Ball { var place, color: SIMD4<Float> }

    /// Couleurs d'un style, en valeurs linéaires.
    private struct Look {
        let ground: [SIMD4<Float>], walls: [SIMD4<Float>], leaves: [SIMD4<Float>]
        let paper, route, ambient, light: SIMD4<Float>
        let top, middle, bottom, halo: SIMD4<Float>
        let bloom, topVeil, bottomVeil, windows: Float
    }

    private static func tint(_ hex: UInt32, _ w: Float = 1) -> SIMD4<Float> {
        func linear(_ shift: UInt32) -> Float {
            let value = Float(hex >> shift & 0xff) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return SIMD4(linear(16), linear(8), linear(0), w)
    }

    // Ordre des sols : ville, herbe, bois, sable, eau, sentier, rue, avenue, rail.
    private static func look(_ style: ReplayStyle) -> Look {
        switch style {
        case .city:
            Look(ground: [0xF1E6D2, 0xD3E2A4, 0xBFD58E, 0xF3E3B8, 0x9CCBDC, 0xF6F1DE, 0xFFFBF1, 0xFFFDF6, 0xD9CDBB].map { tint($0) },
                 walls: [0xF2B84B, 0x6FB3AC, 0xEE9A7C, 0xF6CB74, 0xE58468].map { tint($0) }, leaves: [tint(0x3E7F62), tint(0x5C9B66)],
                 paper: tint(0xF6EBD6), route: tint(0x2A3BE0), ambient: SIMD4(0.50, 0.53, 0.60, 0), light: SIMD4(0.62, 0.57, 0.48, 0),
                 top: tint(0xF6EBD6), middle: tint(0xF6EBD6), bottom: tint(0xF6EBD6), halo: tint(0xF6EBD6, 0), bloom: 0, topVeil: 0.94, bottomVeil: 0.96, windows: 0)
        case .planet:
            Look(ground: [0x9BCB74, 0x8FCB63, 0x76BB55, 0xF3E0A6, 0x5FB6EA, 0xEDE9C2, 0xFFF7E4, 0xFFF9EA, 0xCDBFA0].map { tint($0) },
                 walls: [0xF5B73F, 0x3FA7A0, 0xF07F5E, 0xFFD27A, 0xE8604F].map { tint($0) }, leaves: [tint(0x2F8F55), tint(0x55AE57)],
                 paper: tint(0x86C566), route: tint(0xF0386B), ambient: SIMD4(0.52, 0.52, 0.62, 0), light: SIMD4(0.66, 0.60, 0.48, 0),
                 top: tint(0xB4A2E8), middle: tint(0xEFB9D3), bottom: tint(0xFAD7B8), halo: tint(0xFFE6F4, 0.62), bloom: 0, topVeil: 0, bottomVeil: 0, windows: 0)
        case .night:
            // Pour les rues, la quatrième valeur est l'éclat de l'éclairage public.
            Look(ground: [tint(0x141A30), tint(0x13222B), tint(0x0F1D24), tint(0x1D2234), tint(0x16264F), tint(0xB85A26, 0.30), tint(0xE8701F, 0.46), tint(0xFF8226, 0.80), tint(0x39406A, 0.3)],
                 walls: [0x2B3570, 0x323C7C, 0x262F66, 0x3A4488, 0x2E3874].map { tint($0) }, leaves: [tint(0x1B3032), tint(0x253A34)],
                 paper: tint(0x0D1226), route: tint(0xFFC93A, 3.4), ambient: SIMD4(0.55, 0.60, 0.95, 0), light: SIMD4(0.50, 0.52, 0.85, 0),
                 top: tint(0x0D1226), middle: tint(0x0D1226), bottom: tint(0x0D1226), halo: tint(0x0D1226, 0), bloom: 1, topVeil: 0.86, bottomVeil: 0.95, windows: 1.5)
        }
    }

    init(track: ReplayTrack, scenery: ReplayScenery, style: ReplayStyle) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let output = device.makeBuffer(length: rowBytes * Self.height, options: .storageModeShared) else { throw Failure.unavailable }
        (self.device, self.queue, self.output, self.style, self.track, self.scenery) = (device, queue, output, style, track, scenery)
        look = Self.look(style)
        library = try device.makeLibrary(source: ReplayShaders.source, options: nil)
        func buffer<Element>(_ values: [Element]) -> MTLBuffer? {
            values.isEmpty ? nil : values.withUnsafeBytes { bytes in bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) } }
        }
        flats = buffer(scenery.flats)
        buildings = buffer(scenery.buildings)
        trees = buffer(scenery.trees)
        route = buffer(scenery.route)

        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, _ usage: MTLTextureUsage, samples: Int = 1, storage: MTLStorageMode = .private) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = usage
            descriptor.storageMode = storage
            if samples > 1 { (descriptor.textureType, descriptor.sampleCount) = (.type2DMultisample, samples) }
            guard let value = device.makeTexture(descriptor: descriptor) else { throw Failure.unavailable }
            return value
        }
        let width = Self.width, height = Self.height, target: MTLTextureUsage = [.renderTarget, .shaderRead]
        color = try texture(.rgba16Float, width, height, .renderTarget, samples: Self.samples)
        depth = try texture(.depth32Float, width, height, .renderTarget, samples: Self.samples)
        resolved = try texture(.rgba16Float, width, height, target)
        final = try texture(.bgra8Unorm, width, height, .renderTarget)
        shadow = try texture(.depth32Float, Self.shadowSize, Self.shadowSize, target)
        glow = try [4, 4, 4, 12, 12].map { try texture(.rgba16Float, width / $0, height / $0, target) }

        let size = ReplayScenery.fieldSize
        let map = try texture(.rgba16Float, size, size, .shaderRead, storage: .shared)
        field = map
        let cells = scenery.field.map { SIMD4<Float16>(Float16(min($0.x, 60_000)), Float16($0.y), Float16($0.z), Float16($0.w)) }
        cells.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { map.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: base, bytesPerRow: size * MemoryLayout<SIMD4<Float16>>.stride) }
        }

        func depthState(_ compare: MTLCompareFunction, _ write: Bool) throws -> MTLDepthStencilState {
            let descriptor = MTLDepthStencilDescriptor()
            (descriptor.depthCompareFunction, descriptor.isDepthWriteEnabled) = (compare, write)
            guard let state = device.makeDepthStencilState(descriptor: descriptor) else { throw Failure.unavailable }
            return state
        }
        depthOff = try depthState(.always, false)
        depthWrite = try depthState(.lessEqual, true)
        depthRead = try depthState(.lessEqual, false)
        depthHidden = try depthState(.greater, false)
        // La caméra suit une position lissée sur près de trois secondes : elle ne tremble pas avec le GPS.
        path = track.head.indices.map { index in
            let range = max(0, index - 42)...min(track.head.count - 1, index + 42)
            return track.head[range].reduce(.zero, +) / Float(range.count)
        }
        let places = track.lines.joined().map(\.place)
        func breadth(_ heading: Float) -> Float {
            let across = places.map { simd_dot($0, SIMD2(cos(heading), sin(heading))) }
            return (across.max() ?? 0) - (across.min() ?? 0)
        }
        // Deux caps conviennent, opposés : celui qui regarde le plus vers le nord est gardé.
        var best: (heading: Float, cost: Float) = (0, .infinity)
        for step in -18...18 {
            let heading = Float(step) * .pi / 36, cost = breadth(heading) * (1 + 0.02 * abs(heading))
            if cost < best.cost { best = (heading, cost) }
        }
        upright = best.heading
        for stage in Stage.allCases { pipelines[stage] = try pipeline(stage) }
    }

    private func pipeline(_ stage: Stage) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        let names: (String, String?) = switch stage {
        case .flat: ("flat_vertex", "flat_fragment")
        case .base, .baseDepth: ("base_vertex", "base_fragment")
        case .building: ("building_vertex", "building_fragment")
        case .tree: ("tree_vertex", "tree_fragment")
        case .route: ("route_vertex", "route_fragment")
        case .hidden: ("route_vertex", "route_hidden")
        case .ball: ("ball_vertex", "ball_fragment")
        case .sky: ("screen_vertex", "sky_fragment")
        case .buildingShadow: ("building_shadow", nil)
        case .treeShadow: ("tree_shadow", nil)
        case .bright: ("screen_vertex", "bright_fragment")
        case .blur: ("screen_vertex", "blur_fragment")
        case .finish: ("screen_vertex", "finish_fragment")
        }
        descriptor.vertexFunction = library.makeFunction(name: names.0)
        descriptor.fragmentFunction = names.1.flatMap(library.makeFunction(name:))
        switch stage {
        case .flat: descriptor.vertexDescriptor = Self.layout([(.float2, 0), (.float, 8)], stride: MemoryLayout<ReplayScenery.FlatVertex>.stride)
        case .building, .buildingShadow:
            descriptor.vertexDescriptor = Self.layout([(.float2, 0), (.float2, 8), (.float2, 16), (.float2, 24), (.float, 32), (.float, 36)], stride: MemoryLayout<ReplayScenery.BuildingVertex>.stride)
        case .route, .hidden: descriptor.vertexDescriptor = Self.layout([(.float2, 0), (.float2, 8), (.float, 16), (.float, 20)], stride: MemoryLayout<ReplayScenery.RouteVertex>.stride)
        default: break
        }
        switch stage {
        case .buildingShadow, .treeShadow: descriptor.depthAttachmentPixelFormat = .depth32Float
        case .bright, .blur: descriptor.colorAttachments[0].pixelFormat = .rgba16Float
        case .finish: descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        default:
            descriptor.colorAttachments[0].pixelFormat = .rgba16Float
            descriptor.depthAttachmentPixelFormat = .depth32Float
            descriptor.rasterSampleCount = Self.samples
            if stage == .baseDepth { descriptor.colorAttachments[0].writeMask = [] }
            if stage == .hidden, let target = descriptor.colorAttachments[0] {
                target.isBlendingEnabled = true
                (target.sourceRGBBlendFactor, target.destinationRGBBlendFactor) = (.sourceAlpha, .oneMinusSourceAlpha)
            }
        }
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func layout(_ attributes: [(MTLVertexFormat, Int)], stride: Int) -> MTLVertexDescriptor {
        let descriptor = MTLVertexDescriptor()
        for (index, attribute) in attributes.enumerated() {
            (descriptor.attributes[index].format, descriptor.attributes[index].offset, descriptor.attributes[index].bufferIndex) = (attribute.0, attribute.1, 0)
        }
        descriptor.layouts[0].stride = stride
        return descriptor
    }

    // MARK: Caméra

    /// Prise de vue d'une image. Sert aussi à placer les bornes kilométriques.
    struct Shot {
        fileprivate var view: simd_float4x4
        fileprivate let eye, focus, sun: SIMD3<Float>
        fileprivate let reach, routeWidth, radius: Float
        fileprivate let clock: Float

        /// Position à l'écran, en pixels ; nil derrière la planète ou hors du cadre.
        func screen(_ place: SIMD2<Float>, height: Float = 0) -> SIMD2<Float>? {
            let world = ReplayRenderer.put(place, height, radius: radius)
            if radius > 0, simd_dot(simd_normalize(world), simd_normalize(eye - world)) < 0.12 { return nil }
            let clip = view * SIMD4(world, 1)
            guard clip.w > 0 else { return nil }
            return SIMD2((clip.x / clip.w * 0.5 + 0.5) * Float(ReplayRenderer.width), (0.5 - clip.y / clip.w * 0.5) * Float(ReplayRenderer.height))
        }
    }

    private static func put(_ place: SIMD2<Float>, _ height: Float, radius: Float) -> SIMD3<Float> {
        guard radius > 0 else { return SIMD3(place.x, height, place.y) }
        let distance = simd_length(place), angle = distance / radius, way = distance > 0.01 ? place / distance : .zero
        return SIMD3(way.x * sin(angle), cos(angle), way.y * sin(angle)) * (radius + height)
    }

    private static func ease(_ value: Float) -> Float { let x = min(1, max(0, value)); return x * x * x * (x * (6 * x - 15) + 10) }

    private static func look(from eye: SIMD3<Float>, at focus: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let back = simd_normalize(eye - focus), right = simd_normalize(simd_cross(up, back)), top = simd_cross(back, right)
        return simd_float4x4(rows: [SIMD4(right, -simd_dot(right, eye)), SIMD4(top, -simd_dot(top, eye)), SIMD4(back, -simd_dot(back, eye)), SIMD4(0, 0, 0, 1)])
    }

    private static func lens(_ angle: Float, near: Float, far: Float, rise: Float) -> simd_float4x4 {
        let y = 1 / tan(angle / 2), x = y * Float(height) / Float(width)
        // `rise` décale l'image vers le haut, sans changer la perspective.
        return simd_float4x4(rows: [SIMD4(x, 0, 0, 0), SIMD4(0, y, -rise, 0), SIMD4(0, 0, far / (near - far), near * far / (near - far)), SIMD4(0, 0, -1, 0)])
    }

    private static func parallel(_ reach: Float, near: Float, far: Float) -> simd_float4x4 {
        simd_float4x4(rows: [SIMD4(1 / reach, 0, 0, 0), SIMD4(0, 1 / reach, 0, 0), SIMD4(0, 0, 1 / (near - far), near / (near - far)), SIMD4(0, 0, 0, 1)])
    }

    /// `index` peut dépasser l'arrivée : la caméra continue de tourner pendant le bilan.
    func shot(_ index: Int, total: Int) -> Shot {
        let count = track.head.count, step = min(index, count - 1), share = Float(step) / Float(max(1, count - 1)), whole = Float(index) / Float(max(1, total - 1))
        // Le recul commence avant l'arrivée et s'achève pendant le bilan.
        let start = 0.80 * Float(count) / Float(total), away = Self.ease((whole - start) / (0.97 - start))
        // Les deux premiers centièmes laissent sortir le décor de terre.
        let clock = max(share, 0) + 0.0001
        if style == .planet {
            let radius = track.extent / 0.82, place = path[step] * (1 - away)
            let up = Self.put(place, 0, radius: radius) / radius, heading = upright - 1.1 * (1 - whole)
            let ahead = Self.put(place + SIMD2(sin(heading), -cos(heading)) * radius * 0.01, 0, radius: radius) / radius
            let forward = simd_normalize(ahead - up * simd_dot(ahead, up)), tilt = 0.62 - 0.34 * away
            let toward = simd_normalize(up * cos(tilt) - forward * sin(tilt)), eye = toward * radius * 10.6
            let base = Self.look(from: eye, at: .zero, up: simd_normalize(up * sin(tilt) + forward * cos(tilt)))
            // Le soleil reste en haut à gauche de l'image.
            let right = SIMD3(base.columns.0.x, base.columns.1.x, base.columns.2.x), top = SIMD3(base.columns.0.y, base.columns.1.y, base.columns.2.y)
            let sun = simd_normalize(toward * 0.80 + top * 0.52 - right * 0.50)
            return Shot(view: Self.lens(0.4538, near: radius * 8, far: radius * 13, rise: 0.13) * base, eye: eye, focus: .zero, sun: sun, reach: radius * 1.12,
                        routeWidth: radius * 0.018, radius: radius, clock: clock)
        }
        let near = max(620, min(track.extent, 2_500) * 0.62 + max(0, track.extent - 2_500) * 0.30), angle: Float = 0.5
        let heading = upright + (style == .night ? 0.9 : -0.9) * (1 - whole)
        let pitch: Float = (style == .night ? 0.72 : 0.80) + 0.16 * away
        // Largeur nécessaire pour voir tout le tracé sous cet angle, en gardant la place des textes.
        let ahead = SIMD2(sin(heading), -cos(heading)), across = SIMD2(cos(heading), sin(heading))
        var wide: Float = 0, deep: Float = 0
        for point in track.lines.joined() { wide = max(wide, abs(simd_dot(point.place, across))); deep = max(deep, abs(simd_dot(point.place, ahead))) }
        let all = max(near, max(wide * 2.35, deep * sin(pitch) * 2.3 / 0.66 * Float(Self.width) / Float(Self.height)))
        let span = near * pow(all / near, away), distance = span / (2 * tan(angle / 2) * Float(Self.width) / Float(Self.height))
        let focus = SIMD3(path[step].x * (1 - away), 0, path[step].y * (1 - away))
        let eye = focus + SIMD3(-ahead.x * cos(pitch), sin(pitch), -ahead.y * cos(pitch)) * distance
        let base = Self.look(from: eye, at: focus, up: SIMD3(0, 1, 0))
        let sun = simd_normalize(SIMD3(-across.x, 0, -across.y) * 0.62 + SIMD3(ahead.x, 0, ahead.y) * 0.10 + SIMD3(0, 0.80, 0))
        return Shot(view: Self.lens(angle, near: distance * 0.2, far: distance * 5, rise: 0.05) * base, eye: eye, focus: focus, sun: style == .night ? simd_normalize(SIMD3(-0.4, 0.8, -0.5)) : Self.steady(sun),
                    reach: span * 1.35, routeWidth: span * 0.0068, radius: 0, clock: clock)
    }

    /// Le soleil de la ville ne tourne pas avec la caméra.
    private static func steady(_ sun: SIMD3<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(-0.62, 0.86, 0.12)) }

    private func uniforms(_ shot: Shot) -> Uniforms {
        var values = Uniforms()
        let planet = shot.radius > 0
        values.view = shot.view
        let side: SIMD3<Float> = abs(shot.sun.y) > 0.98 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        var lightView = Self.look(from: shot.focus + shot.sun * shot.reach * 3, at: shot.focus, up: side)
        // Calé sur la grille de la carte d'ombre : les bords ne scintillent pas quand la caméra avance.
        let texel = 2 * shot.reach / Float(Self.shadowSize), origin = lightView.columns.3
        lightView.columns.3.x = (origin.x / texel).rounded() * texel
        lightView.columns.3.y = (origin.y / texel).rounded() * texel
        values.shadow = Self.parallel(shot.reach, near: shot.reach * 0.5, far: shot.reach * 6) * lightView
        // Sur la planète, les bâtiments grandissent pour rester visibles, comme des maisons de jouet.
        let rise = planet ? max(1.6, shot.radius * 0.012 / 13) : 1.55
        values.eye = SIMD4(shot.eye, planet ? 1 : 0)
        values.sun = SIMD4(shot.sun, rise)
        values.field = SIMD4(scenery.origin.x, scenery.origin.y, 1 / scenery.side, look.windows)
        values.clock = SIMD4(shot.clock, 0.035, shot.radius, shot.routeWidth)
        values.fade = SIMD4(scenery.margin * 0.55, scenery.margin * 0.97, (planet ? shot.radius * 0.042 : min(scenery.treeStep * 1.15, shot.reach * 0.02)) / scenery.treeStep, style == .night ? 1 : 0)
        (values.ambient, values.light, values.paper, values.routeColor) = (look.ambient, look.light, look.paper, look.route)
        withUnsafeMutableBytes(of: &values.ground) { $0.copyBytes(from: look.ground.withUnsafeBytes(Array.init)) }
        withUnsafeMutableBytes(of: &values.walls) { $0.copyBytes(from: look.walls.withUnsafeBytes(Array.init)) }
        withUnsafeMutableBytes(of: &values.leaves) { $0.copyBytes(from: look.leaves.withUnsafeBytes(Array.init)) }
        return values
    }

    // MARK: Dessin

    /// Rend une image et la recopie à l'adresse donnée (BGRA, 1080 × 1920).
    func draw(_ index: Int, total: Int, into target: UnsafeMutableRawPointer, bytesPerRow: Int) throws -> Shot {
        let shot = shot(index, total: total)
        guard let commands = queue.makeCommandBuffer() else { throw Failure.unavailable }
        var values = uniforms(shot)
        if style != .night { try drawShadows(commands, &values) }
        try drawScene(commands, &values, shot, index: index)
        try finish(commands, shot)
        guard let copy = commands.makeBlitCommandEncoder() else { throw Failure.unavailable }
        copy.copy(from: final, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: Self.width, height: Self.height, depth: 1),
                  to: output, destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * Self.height)
        copy.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { throw Failure.unavailable }
        for row in 0..<Self.height { target.advanced(by: row * bytesPerRow).copyMemory(from: output.contents().advanced(by: row * rowBytes), byteCount: Self.width * 4) }
        return shot
    }

    private func drawShadows(_ commands: MTLCommandBuffer, _ values: inout Uniforms) throws {
        let pass = MTLRenderPassDescriptor()
        (pass.depthAttachment.texture, pass.depthAttachment.loadAction, pass.depthAttachment.storeAction, pass.depthAttachment.clearDepth) = (shadow, .clear, .store, 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.unavailable }
        encoder.setDepthStencilState(depthWrite)
        encoder.setVertexBytes(&values, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setVertexTexture(field, index: 0)
        solids(encoder, building: .buildingShadow, tree: .treeShadow)
        encoder.endEncoding()
    }

    private func solids(_ encoder: MTLRenderCommandEncoder, building: Stage, tree: Stage) {
        if let buildings, let state = pipelines[building] {
            encoder.setRenderPipelineState(state)
            encoder.setVertexBuffer(buildings, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scenery.buildings.count)
        }
        if let trees, let state = pipelines[tree] {
            encoder.setRenderPipelineState(state)
            encoder.setVertexBuffer(trees, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: scenery.trees.count)
        }
    }

    private func drawScene(_ commands: MTLCommandBuffer, _ values: inout Uniforms, _ shot: Shot, index: Int) throws {
        let pass = MTLRenderPassDescriptor()
        (pass.colorAttachments[0].texture, pass.colorAttachments[0].resolveTexture) = (color, resolved)
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.dontCare, .multisampleResolve)
        (pass.depthAttachment.texture, pass.depthAttachment.loadAction, pass.depthAttachment.storeAction, pass.depthAttachment.clearDepth) = (depth, .clear, .dontCare, 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.unavailable }
        defer { encoder.endEncoding() }
        func use(_ stage: Stage, _ state: MTLDepthStencilState) {
            if let pipeline = pipelines[stage] { encoder.setRenderPipelineState(pipeline) }
            encoder.setDepthStencilState(state)
        }
        var finish = finishing(shot)
        use(.sky, depthOff)
        encoder.setFragmentBytes(&finish, length: MemoryLayout<Finish>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        encoder.setVertexBytes(&values, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&values, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setVertexTexture(field, index: 0)
        encoder.setFragmentTexture(field, index: 0)
        encoder.setFragmentTexture(shadow, index: 1)
        encoder.setFrontFacing(.clockwise)
        encoder.setCullMode(.back)
        let baseCount = shot.radius > 0 ? 128 * 64 * 6 : 6
        // Les sols se recouvrent dans l'ordre ; la face cachée de la planète n'est pas dessinée.
        use(.base, depthOff)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: baseCount)
        if let flats {
            use(.flat, depthOff)
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(flats, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scenery.flats.count)
        }
        encoder.setCullMode(.back)
        use(.baseDepth, depthWrite)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: baseCount)

        encoder.setCullMode(.none)
        encoder.setDepthStencilState(depthWrite)
        solids(encoder, building: .building, tree: .tree)
        if let route {
            encoder.setVertexBuffer(route, offset: 0, index: 0)
            use(.hidden, depthHidden)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scenery.route.count)
            use(.route, depthWrite)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scenery.route.count)
        }
        encoder.setCullMode(.back)
        // Le coureur, dessiné en dernier, n'est jamais caché par un immeuble.
        for (balls, state) in [(clouds(shot, index: index), depthWrite), ([runner(shot, index: index)], depthOff)] where !balls.isEmpty {
            use(.ball, state)
            balls.withUnsafeBytes { bytes in if let base = bytes.baseAddress { encoder.setVertexBytes(base, length: bytes.count, index: 0) } }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 28 * 16 * 6, instanceCount: balls.count)
        }
    }

    private func runner(_ shot: Shot, index: Int) -> Ball {
        let head = Self.put(track.head[min(index, track.head.count - 1)], shot.routeWidth * 1.3, radius: shot.radius)
        let tint = style == .night ? SIMD4<Float>(1, 0.95, 0.8, 5) : SIMD4(look.route.x, look.route.y, look.route.z, 0)
        return Ball(place: SIMD4(head, shot.routeWidth * (style == .night ? 1.7 : 2.2)), color: tint)
    }

    /// Nuages autour de la planète, faits de boules réunies.
    private func clouds(_ shot: Shot, index: Int) -> [Ball] {
        guard shot.radius > 0 else { return [] }
        var result: [Ball] = []
        let toward = simd_normalize(shot.eye), base = Self.look(from: shot.eye, at: .zero, up: SIMD3(shot.view.columns.0.y, shot.view.columns.1.y, shot.view.columns.2.y))
        let right = SIMD3(base.columns.0.x, base.columns.1.x, base.columns.2.x), top = SIMD3(base.columns.0.y, base.columns.1.y, base.columns.2.y)
        // Angle autour de la planète, éloignement, taille, profondeur.
        let clouds: [SIMD4<Float>] = [[0.35, 1.13, 1.0, 0.35], [1.28, 1.20, 0.75, -0.2], [2.62, 1.12, 1.15, 0.45], [3.62, 1.16, 0.8, 0.2], [4.35, 1.22, 0.9, -0.1], [5.2, 1.17, 0.7, 0.3], [5.95, 1.14, 0.85, 0.4]]
        let puffs: [SIMD4<Float>] = [[0, 0, 0, 0.072], [0.075, -0.012, 0.01, 0.052], [-0.078, -0.014, 0.01, 0.050], [0.035, 0.040, -0.01, 0.050], [-0.032, 0.026, 0.02, 0.046], [0.125, -0.026, 0, 0.032], [-0.122, -0.026, 0, 0.030]]
        for cloud in clouds {
            let angle = cloud.x + Float(index) * 0.00055, center = (right * cos(angle) + top * sin(angle)) * cloud.y + toward * cloud.w
            for puff in puffs {
                let place = center + (right * puff.x + top * puff.y + toward * puff.z) * cloud.z
                result.append(Ball(place: SIMD4(place * shot.radius, puff.w * cloud.z * shot.radius), color: SIMD4(1, 0.985, 1, 0)))
            }
        }
        return result
    }

    private func finishing(_ shot: Shot) -> Finish {
        // Disque de la planète à l'écran, en proportion de la largeur.
        let ratio = Float(Self.height) / Float(Self.width), size = shot.radius > 0 ? tan(asin(1 / 10.6)) / tan(Float(0.4538) / 2) * ratio / 2 : 0
        return Finish(top: look.top, middle: look.middle, bottom: look.bottom, halo: look.halo, disc: SIMD4(0.5, 0.5 - 0.13 / 2, max(size, 0.001), ratio),
                      options: SIMD4(look.bloom, look.topVeil, look.bottomVeil, 0))
    }

    private func finish(_ commands: MTLCommandBuffer, _ shot: Shot) throws {
        func pass(_ stage: Stage, _ target: MTLTexture, _ sources: [MTLTexture], _ way: SIMD2<Float>? = nil) throws {
            let descriptor = MTLRenderPassDescriptor()
            (descriptor.colorAttachments[0].texture, descriptor.colorAttachments[0].loadAction, descriptor.colorAttachments[0].storeAction) = (target, .dontCare, .store)
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor), let pipeline = pipelines[stage] else { throw Failure.unavailable }
            encoder.setRenderPipelineState(pipeline)
            for (index, source) in sources.enumerated() { encoder.setFragmentTexture(source, index: index) }
            if var way { encoder.setFragmentBytes(&way, length: 8, index: 0) } else {
                var values = finishing(shot)
                encoder.setFragmentBytes(&values, length: MemoryLayout<Finish>.stride, index: 0)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        if look.bloom > 0 {
            try pass(.bright, glow[0], [resolved])
            try pass(.blur, glow[1], [glow[0]], SIMD2(1, 0))
            try pass(.blur, glow[2], [glow[1]], SIMD2(0, 1))
            try pass(.blur, glow[3], [glow[2]], SIMD2(3, 0))
            try pass(.blur, glow[4], [glow[3]], SIMD2(0, 1.6))
        }
        try pass(.finish, final, [resolved, glow[2], glow[4]])
    }
}
