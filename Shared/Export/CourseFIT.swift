import Foundation

/// Garmin's public FIT wire format and message schema:
/// https://developer.garmin.com/fit/articles/fit-protocol/fit_protocol.html
/// https://developer.garmin.com/fit/file-types/course
/// https://github.com/garmin/fit-cpp-sdk/tree/main/src
///
/// This codec only exchanges a route. It accepts a single course or activity
/// file, never imports health data, and emits course files, not workouts.
/// The profile's timestamps have one-second precision. Cues are matched to
/// exact distance or timestamp. Other messages and developer fields are skipped.
public enum CourseFIT {
    public enum Failure: LocalizedError {
        case malformed, checksum, unsupported, missingRoute, tooLarge
        public var errorDescription: String? {
            switch self {
            case .malformed: "Le fichier FIT est incomplet ou sa structure est invalide."
            case .checksum: "Le contrôle d’intégrité du fichier FIT a échoué."
            case .unsupported: "Choisis un fichier FIT de parcours ou d’activité unique."
            case .missingRoute: "Le parcours doit contenir au moins deux points GPS valides."
            case .tooLarge: "Ce parcours dépasse la limite de 100 000 points ou de 16 Mo."
            }
        }
    }

    private static let scale = 2_147_483_648.0 / 180
    private static let epoch = 631_065_600.0 // 31 December 1989 UTC
    private static let maximum = 16_000_000

    // CRC-16/ARC, reflected 0x8005, initial accumulator 0.
    private static let table: [UInt16] = (0..<256).map { byte in
        var crc = UInt16(byte)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xA001 : 0) }
        return crc
    }

    private static func crc(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        var result: UInt16 = 0
        for byte in bytes { result = (result >> 8) ^ table[Int((result ^ UInt16(byte)) & 255)] }
        return result
    }

    private struct Field {
        let id: UInt8
        let offset: Int
        let size: Int
        let base: UInt8
    }

    private struct Definition {
        let message: UInt32
        let bigEndian: Bool
        let fields: [UInt8: Field]
        let size: Int
    }

    private struct Reader {
        let bytes: [UInt8]
        var cursor: Int
        let end: Int

        mutating func take(_ size: Int) throws -> Int {
            guard size >= 0, size <= end - cursor else { throw Failure.malformed }
            defer { cursor += size }
            return cursor
        }

        mutating func byte() throws -> UInt8 {
            let at = try take(1)
            return bytes[at]
        }

        func unsigned(at: Int, size: Int, big: Bool) -> UInt32 {
            var value: UInt32 = 0
            for i in 0..<size {
                value = value << 8 | UInt32(bytes[at + (big ? i : size - 1 - i)])
            }
            return value
        }

        mutating func definition(developer: Bool) throws -> Definition {
            _ = try byte() // reserved
            let architecture = try byte()
            guard architecture <= 1 else { throw Failure.malformed }
            let big = architecture == 1
            let at = try take(2)
            let message = unsigned(at: at, size: 2, big: big)
            var fields: [UInt8: Field] = [:]
            var offset = 0
            let count = Int(try byte())
            for _ in 0..<count {
                let id = try byte(), size = Int(try byte()), base = try byte()
                guard size > 0, fields[id] == nil else { throw Failure.malformed }
                fields[id] = .init(id: id, offset: offset, size: size, base: base & 31)
                offset += size
            }
            if developer {
                let extra = Int(try byte())
                for _ in 0..<extra {
                    _ = try byte()
                    offset += Int(try byte())
                    _ = try byte()
                }
            }
            guard offset > 0 else { throw Failure.malformed }
            return Definition(message: message, bigEndian: big, fields: fields, size: offset)
        }
    }

    public static func read(data: Data) throws -> [CoursePin] {
        guard data.count <= maximum else { throw Failure.tooLarge }
        let bytes = [UInt8](data)
        guard bytes.count >= 14, bytes[8..<12].elementsEqual(".FIT".utf8) else { throw Failure.malformed }
        let headerSize = Int(bytes[0])
        guard headerSize == 12 || headerSize == 14 else { throw Failure.unsupported }
        let major = bytes[1] >> 4
        guard major == 1 || major == 2 else { throw Failure.unsupported }
        var reader = Reader(bytes: bytes, cursor: headerSize, end: bytes.count - 2)
        let size = Int(reader.unsigned(at: 4, size: 4, big: false))
        guard headerSize + size == reader.end else { throw Failure.malformed }
        if headerSize == 14, bytes[12] != 0 || bytes[13] != 0 {
            guard crc(bytes[0..<14]) == 0 else { throw Failure.checksum }
        }
        guard crc(bytes[...]) == 0 else { throw Failure.checksum }

        var definitions: [UInt8: Definition] = [:]
        var fileType: UInt32?
        var lastTime: UInt32?
        var start: UInt32?
        var pins: [CoursePin] = []
        var timeIndex: [UInt32: Int] = [:]
        var distanceIndex: [UInt32: Int] = [:]
        var cues: [(time: UInt32?, distance: UInt32?, name: String)] = []
        var messages = 0
        while reader.cursor < reader.end {
            messages += 1
            guard messages <= 500_000 else { throw Failure.tooLarge }
            if messages.isMultiple(of: 1024) { try Task.checkCancellation() }
            let header = try reader.byte()
            let compressed = (header & 0x80) != 0
            let local = compressed ? (header >> 5) & 3 : header & 15
            if !compressed && header & 0x40 != 0 {
                definitions[local] = try reader.definition(developer: header & 0x20 != 0)
                continue
            }
            guard let def = definitions[local] else { throw Failure.malformed }
            if fileType == nil, def.message != 0 { throw Failure.malformed }
            let omitted = compressed ? def.fields[253] : nil
            if let omitted, omitted.size != 4 { throw Failure.malformed }
            let offset = try reader.take(def.size - (omitted?.size ?? 0))
            func position(_ field: Field) -> Int {
                offset + field.offset - (omitted.map { $0.offset < field.offset ? $0.size : 0 } ?? 0)
            }
            func number(_ id: UInt8, _ size: Int) -> UInt32? {
                guard let f = def.fields[id], f.size == size, f.id != omitted?.id else { return nil }
                let raw = reader.unsigned(at: position(f), size: size, big: def.bigEndian)
                if f.base == 5 { return raw == 0x7fff_ffff ? nil : raw }
                if size == 4 && raw == 0xffff_ffff || size == 2 && raw == 0xffff || size == 1 && raw == 0xff { return nil }
                return raw
            }
            let stamp: UInt32?
            if compressed {
                guard let previous = lastTime else { throw Failure.malformed }
                let delta = (UInt32(header & 31) &- (previous & 31)) & 31
                guard previous < UInt32.max - delta else { throw Failure.malformed }
                stamp = previous + delta
            } else { stamp = number(253, 4) }
            if let stamp { lastTime = stamp }

            switch def.message {
            case 0:
                guard fileType == nil, let kind = number(0, 1), kind == 6 || kind == 4 else { throw Failure.unsupported }
                fileType = kind
            case 20:
                guard let lat = number(0, 4), let lon = number(1, 4), lat != 0x7fff_ffff, lon != 0x7fff_ffff else { continue }
                if start == nil { start = stamp }
                let altitude = (number(78, 4) ?? number(2, 2)).map { Double($0) / 5 - 500 }
                let elapsed = stamp.flatMap { t in start.flatMap { t >= $0 ? Double(t - $0) : nil } }
                let point = CoursePin(Double(Int32(bitPattern: lat)) / scale, Double(Int32(bitPattern: lon)) / scale,
                                      elevation: altitude, elapsed: elapsed)
                guard point.valid else { throw Failure.malformed }
                guard pins.count < 100_000 else { throw Failure.tooLarge }
                if let stamp { timeIndex[stamp] = pins.count }
                if let d = number(5, 4) { distanceIndex[d] = pins.count }
                pins.append(point)
            case 32:
                guard let field = def.fields[6], field.base == 7 else { continue }
                let index = position(field)
                let value = bytes[index..<(index + field.size)].prefix { $0 != 0 }
                if let name = String(bytes: value, encoding: .utf8), !name.isEmpty {
                    guard cues.count < 100_000 else { throw Failure.tooLarge }
                    cues.append((number(1, 4), number(4, 4), name))
                }
            default: break
            }
        }
        guard pins.count >= 2 else { throw Failure.missingRoute }
        for cue in cues {
            if let i = cue.distance.flatMap({ distanceIndex[$0] }) ?? cue.time.flatMap({ timeIndex[$0] }) {
                pins[i].cue = cue.name
            }
        }
        return pins
    }

    private struct Writer {
        var bytes = [UInt8]()
        mutating func integer<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { bytes.append(contentsOf: $0) }
        }
        mutating func definition(_ local: UInt8, _ message: UInt16, fields: [(UInt8, UInt8, UInt8)]) {
            bytes.append(contentsOf: [0x40 | local, 0, 0])
            integer(message)
            bytes.append(UInt8(fields.count))
            for (id, size, base) in fields { bytes.append(contentsOf: [id, size, base]) }
        }
        mutating func string(_ value: String, _ size: Int) {
            var utf8 = Array(value.utf8.prefix(size - 1))
            while String(bytes: utf8, encoding: .utf8) == nil { utf8.removeLast() }
            bytes.append(contentsOf: utf8)
            bytes.append(contentsOf: repeatElement(0, count: size - utf8.count))
        }
        mutating func coordinates(_ pin: CoursePin) {
            for number in [pin.latitude, pin.longitude] {
                // INT32_MAX is reserved as invalid. Represent the antimeridian as −180°.
                let value = (number * CourseFIT.scale).rounded()
                integer(value >= Double(Int32.max) ? Int32.min : Int32(value))
            }
        }
    }

    public static func write(_ plan: CoursePlan) throws -> Data {
        guard plan.valid, let first = plan.pins.first, let last = plan.pins.last else { throw Failure.missingRoute }
        guard plan.pins.count <= 100_000 else { throw Failure.tooLarge }
        let now = Date().timeIntervalSince1970 - epoch
        guard now > 0, now + plan.duration < Double(UInt32.max - 1) else { throw Failure.malformed }
        let start = UInt32(now), end = start + UInt32(plan.duration.rounded())
        var data = Writer()
        data.definition(0, 0, fields: [(0,1,0), (1,2,132), (2,2,132), (3,4,140), (4,4,134)])
        data.bytes += [0, 6]
        data.integer(UInt16(255)) // development manufacturer
        data.integer(UInt16(1))
        data.integer(UInt32.random(in: 1...UInt32.max))
        data.integer(start)

        data.definition(1, 31, fields: [(4,1,0), (5,64,7)])
        data.bytes += [1, 1] // running
        data.string(plan.title.isEmpty ? "iWorkout" : plan.title, 64)

        data.definition(2, 19, fields: [(253,4,134), (0,1,0), (1,1,0), (2,4,134), (3,4,133), (4,4,133),
                                        (5,4,133), (6,4,133), (7,4,134), (8,4,134), (9,4,134)])
        data.bytes.append(2)
        data.integer(end)
        data.bytes += [9, 1] // lap, stop
        data.integer(start)
        data.coordinates(first)
        data.coordinates(last)
        let ms = UInt32((plan.duration * 1000).rounded())
        data.integer(ms)
        data.integer(ms)
        data.integer(UInt32((plan.total * 100).rounded()))

        data.definition(3, 21, fields: [(253,4,134), (0,1,0), (1,1,0)])
        data.bytes.append(3)
        data.integer(start)
        data.bytes += [0, 0] // timer, start

        data.definition(4, 20, fields: [(253,4,134), (0,4,133), (1,4,133), (2,2,132), (5,4,134)])
        for (i, pin) in plan.pins.enumerated() {
            if i.isMultiple(of: 1024) { try Task.checkCancellation() }
            data.bytes.append(4)
            data.integer(start + UInt32(plan.times[i].rounded()))
            data.coordinates(pin)
            let raw = pin.elevation.map { (($0 + 500) * 5).rounded() }
            if let raw, raw >= 0, raw < Double(UInt16.max) { data.integer(UInt16(raw)) }
            else { data.integer(UInt16.max) }
            data.integer(UInt32((plan.meters[i] * 100).rounded()))
        }
        var defined = false
        for (i, pin) in plan.pins.enumerated() {
            guard let cue = pin.cue, !cue.isEmpty else { continue }
            if !defined {
                data.definition(5, 32, fields: [(1,4,134), (2,4,133), (3,4,133), (4,4,134), (5,1,0), (6,96,7)])
                defined = true
            }
            data.bytes.append(5)
            data.integer(start + UInt32(plan.times[i].rounded()))
            data.coordinates(pin)
            data.integer(UInt32((plan.meters[i] * 100).rounded()))
            data.bytes.append(0)
            data.string(cue, 96)
        }

        data.bytes.append(3)
        data.integer(end)
        data.bytes += [0, 1] // timer, stop
        var file = Writer()
        file.bytes += [14, 0x20]
        file.integer(UInt16(2_100))
        file.integer(UInt32(data.bytes.count))
        file.bytes.append(contentsOf: ".FIT".utf8)
        let headerCRC = crc(file.bytes[...])
        file.integer(headerCRC)
        file.bytes.append(contentsOf: data.bytes)
        file.integer(crc(data.bytes[...]))
        return Data(file.bytes)
    }
}
