import Foundation
import Testing
import iWorkoutShared

@Suite("Interchange FIT de parcours")
struct CourseFITTests {
    private func plan() throws -> CoursePlan {
        let pins = [
            CoursePin(46.234, -1.32, elevation: -1.5),
            CoursePin(46.2321, -1.3299, elevation: 41.3, cue: "À droite → pont"),
            CoursePin(46.2231, -1.3321)
        ]
        return try #require(CoursePlan(title: "Boucle d’essai", pins: pins, distance: 0, seconds: 650, strategy: .even))
    }

    /// Independent bit-at-a-time reference, verified against CRC-16/ARC check vector.
    private func checksum(_ bytes: [UInt8]) -> UInt16 {
        var result: UInt16 = 0
        for b in bytes {
            result ^= UInt16(b)
            for _ in 0..<8 { result = result & 1 == 1 ? result >> 1 ^ 0xA001 : result >> 1 }
        }
        return result
    }

    @Test("Écriture d’un parcours, CRC, précision et consignes UTF-8")
    func roundTrip() throws {
        let original = try plan()
        let data = try CourseFIT.write(original)
        #expect(checksum(Array("123456789".utf8)) == 0xBB3D)
        #expect(checksum(Array(data.prefix(14))) == 0)
        #expect(checksum(Array(data)) == 0)
        #expect(Array(data[8..<12]) == Array(".FIT".utf8))
        #expect(data[14] == 0x40)
        #expect(data[36] == 6) // file_id.type == course
        let route = try CourseFIT.read(data: data)
        #expect(route.count == original.pins.count)
        for (i, p) in route.enumerated() {
            #expect(p.distance(to: original.pins[i]) < 0.02)
            #expect(p.cue == original.pins[i].cue)
            #expect(abs((p.elapsed ?? -1) - original.times[i]) <= 0.501)
            if let e = original.pins[i].elevation { #expect(abs((p.elevation ?? 0) - e) <= 0.101) }
            else { #expect(p.elevation == nil) }
        }
    }

    @Test("Lecture d’une activité big-endian indépendante du codeur avec données développeur et temps compressé")
    func externalRecordLayout() throws {
        let body: [UInt8] = [
            0x40,0,0, 0,0, 1, 0,1,0,
            0,4,
            0x61,0,1, 0,20, 4, 253,4,134, 0,4,133, 1,4,133, 78,4,134, 1, 0,1,0,
            1, 0x20,0,0,31, 0x20,0,0,0, 0xC0,0,0,0, 0,0,0x0B,0xB8, 42,
            0xA2, 0x20,0,0x20,0, 0xC0,0,0x10,0, 0,0,0x0B,0xBD, 43
        ]
        var legacy: [UInt8] = [12,0x20,0,0,UInt8(body.count),0,0,0,46,70,73,84] + body
        let crc = checksum(legacy)
        legacy.append(UInt8(truncatingIfNeeded: crc))
        legacy.append(UInt8(crc >> 8))
        let pins = try CourseFIT.read(data: Data(legacy))
        #expect(pins.count == 2)
        #expect(pins.first?.latitude == 45)
        #expect(pins.first?.longitude == -90)
        #expect(pins.first?.elevation == 100)
        #expect(pins.last?.elevation == 101)
        #expect(pins.last?.elapsed == 3)
    }

    @Test("Rejet des fichiers tronqués, signatures invalides et CRC incorrect")
    func corruptions() throws {
        var data = try CourseFIT.write(plan())
        for size in [0, 12, 14, 50, data.count - 1] {
            let prefix = Data(data.prefix(size))
            #expect(throws: CourseFIT.Failure.self) { try CourseFIT.read(data: prefix) }
        }
        data[127] ^= 0xFF
        let badCRC = data
        #expect(throws: CourseFIT.Failure.checksum) { try CourseFIT.read(data: badCRC) }
        data[9] = 0
        let badSignature = data
        #expect(throws: CourseFIT.Failure.malformed) { try CourseFIT.read(data: badSignature) }
    }

    @Test("Aucune position synthétique pour un objectif de distance seule")
    func noRoute() throws {
        let goal = try #require(CoursePlan(title: "10 km", pins: [], distance: 10_000, seconds: 3000, strategy: .even))
        #expect(throws: CourseFIT.Failure.missingRoute) { try CourseFIT.write(goal) }
    }
}
