import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Carte 3D de la vidéo") struct ReplayMapTests {
    private func covered(_ triangles: [SIMD2<Float>]) -> Float {
        stride(from: 0, to: triangles.count, by: 3).reduce(0) { $0 + PolygonMesher.area(Array(triangles[$1..<($1 + 3)])) }
    }

    @Test("Une surface creuse garde son aire") func concave() {
        let shape: [SIMD2<Float>] = [[0, 0], [4, 0], [4, 4], [2, 1], [0, 4]]
        let triangles = PolygonMesher.triangles([shape])
        #expect(triangles.count == 9)
        #expect(abs(covered(triangles) - PolygonMesher.area(shape)) < 1e-4)
    }

    @Test("Les trous sont retirés") func holes() {
        let outer: [SIMD2<Float>] = [[0, 0], [10, 0], [10, 10], [0, 10]]
        let first: [SIMD2<Float>] = [[2, 2], [2, 4], [4, 4], [4, 2]], second: [SIMD2<Float>] = [[6, 5], [6, 8], [8, 8], [8, 5]]
        let triangles = PolygonMesher.triangles([outer, first, second])
        #expect(abs(covered(triangles) - 90) < 1e-3)
        for index in stride(from: 0, to: triangles.count, by: 3) {
            let middle = (triangles[index] + triangles[index + 1] + triangles[index + 2]) / 3
            #expect(!(middle.x > 2 && middle.x < 4 && middle.y > 2 && middle.y < 4))
        }
    }

    @Test("L'affinage garde l'aire et borne les côtés") func refining() {
        let triangles = PolygonMesher.refined([[0, 0], [100, 0], [0, 70]], limit: 12)
        #expect(abs(covered(triangles) - 3_500) < 0.5)
        for index in stride(from: 0, to: triangles.count, by: 3) {
            let side = triangles[index] - triangles[index + 1]
            #expect((side * side).sum().squareRoot() <= 12.01)
        }
    }

    @Test("Contours abîmés sans blocage") func broken() {
        #expect(PolygonMesher.triangles([]).isEmpty)
        #expect(PolygonMesher.triangles([[[0, 0], [1, 1]]]).isEmpty)
        #expect(PolygonMesher.triangles([[[0, 0], [1, 0], [2, 0]]]).isEmpty)
        _ = PolygonMesher.triangles([[[0, 0], [4, 4], [4, 0], [0, 4], [2, 9]]])
    }

    @Test("Lecture d'une tuile") func tile() throws {
        func field(_ number: UInt8, _ bytes: [UInt8]) -> [UInt8] { [number << 3 | 2, UInt8(bytes.count)] + bytes }
        // Carré 0…2048 sur une tuile de 4096 : départ (0,0), trois côtés, fermeture.
        let geometry: [UInt8] = [9, 0, 0, 26, 0x80, 0x20, 0, 0, 0x80, 0x20, 0xff, 0x1f, 0, 15]
        let feature = field(2, [0, 0]) + [3 << 3, 3] + field(4, geometry)
        let layer = field(1, Array("building".utf8)) + field(2, feature) + field(3, Array("render_height".utf8))
            + field(4, [4 << 3, 21]) + [5 << 3, 0x80, 0x20]
        let data = Data(field(3, layer) + field(3, field(1, Array("poi".utf8))))
        let read = try #require(VectorTile(data, layers: ["building"]))
        #expect(Array(read.layers.keys) == ["building"])
        let building = try #require(read.layers["building"]?.first)
        #expect(building.shape == .polygon)
        #expect(building.tags["render_height"]?.number == 21)
        #expect(building.polygons.count == 1)
        #expect(building.paths.first?.count == 4)
        #expect(abs(PolygonMesher.area(building.paths[0]) - 0.25) < 1e-3)
        #expect(VectorTile(data.dropLast(3), layers: ["building"]) == nil)
    }
}
