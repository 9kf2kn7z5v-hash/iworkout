import Foundation

/// Tuile de carte au format Mapbox Vector Tile, réduite aux couches demandées.
public struct VectorTile: Sendable {
    public enum Shape: Int, Sendable { case unknown, point, line, polygon }

    public enum Value: Sendable, Equatable {
        case text(String), number(Double), flag(Bool)

        public var text: String? { if case .text(let value) = self { value } else { nil } }
        public var number: Double? { if case .number(let value) = self { value } else { nil } }
        public var flag: Bool { self == .flag(true) || self == .number(1) }
    }

    public struct Feature: Sendable {
        public let shape: Shape
        public let tags: [String: Value]
        /// Lignes ou contours, en proportion de la tuile (0…1) ; un contour n'est pas refermé.
        public let paths: [[SIMD2<Float>]]

        /// Contours réunis par surface : l'extérieur, puis ses trous.
        public var polygons: [[[SIMD2<Float>]]] {
            var result: [[[SIMD2<Float>]]] = []
            for ring in paths where ring.count >= 3 {
                let area = PolygonMesher.area(ring)
                if area > 0 { result.append([ring]) } else if area < 0, !result.isEmpty { result[result.count - 1].append(ring) }
            }
            return result
        }
    }

    public let layers: [String: [Feature]]

    /// Nil quand les données ne sont pas une tuile lisible.
    public init?(_ data: Data, layers wanted: Set<String>) {
        var reader = ProtobufReader([UInt8](data)), result: [String: [Feature]] = [:]
        while let field = reader.next() {
            guard field.number == 3, let bytes = field.bytes else { continue }
            guard let (name, features) = Self.layer(ProtobufReader(reader.storage, bytes), wanted) else { continue }
            result[name, default: []] += features
        }
        guard !reader.failed else { return nil }
        layers = result
    }

    private static func layer(_ source: ProtobufReader, _ wanted: Set<String>) -> (String, [Feature])? {
        var reader = source, name = "", keys: [String] = [], values: [Value] = [], features: [Range<Int>] = [], extent = 4096.0
        while let field = reader.next() {
            switch (field.number, field.bytes) {
            case (1, let bytes?):
                name = reader.text(bytes)
                guard wanted.contains(name) else { return nil }
            case (2, let bytes?): features.append(bytes)
            case (3, let bytes?): keys.append(reader.text(bytes))
            case (4, let bytes?): values.append(value(ProtobufReader(reader.storage, bytes)))
            case (5, nil): extent = Double(max(1, field.integer))
            default: break
            }
        }
        guard !reader.failed else { return nil }
        return (name, features.compactMap { feature(ProtobufReader(reader.storage, $0), keys, values, Float(1 / extent)) })
    }

    private static func value(_ source: ProtobufReader) -> Value {
        var reader = source, result = Value.flag(false)
        while let field = reader.next() {
            switch field.number {
            case 1: if let bytes = field.bytes { result = .text(reader.text(bytes)) }
            case 2: result = .number(Double(Float(bitPattern: UInt32(truncatingIfNeeded: field.integer))))
            case 3: result = .number(Double(bitPattern: field.integer))
            case 4: result = .number(Double(Int64(bitPattern: field.integer)))
            case 5: result = .number(Double(field.integer))
            case 6: result = .number(Double(ProtobufReader.signed(field.integer)))
            case 7: result = .flag(field.integer != 0)
            default: break
            }
        }
        return result
    }

    private static func feature(_ source: ProtobufReader, _ keys: [String], _ values: [Value], _ scale: Float) -> Feature? {
        var reader = source, tags: [String: Value] = [:], shape = Shape.unknown, paths: [[SIMD2<Float>]] = []
        while let field = reader.next() {
            switch (field.number, field.bytes) {
            case (2, let bytes?):
                var list = ProtobufReader(reader.storage, bytes)
                while let key = list.varint(), let value = list.varint() {
                    guard key < UInt64(keys.count), value < UInt64(values.count) else { continue }
                    tags[keys[Int(key)]] = values[Int(value)]
                }
            case (3, nil): shape = Shape(rawValue: Int(truncatingIfNeeded: field.integer)) ?? .unknown
            case (4, let bytes?): paths = geometry(ProtobufReader(reader.storage, bytes), scale)
            default: break
            }
        }
        return reader.failed || paths.isEmpty ? nil : Feature(shape: shape, tags: tags, paths: paths)
    }

    private static func geometry(_ source: ProtobufReader, _ scale: Float) -> [[SIMD2<Float>]] {
        var reader = source, paths: [[SIMD2<Float>]] = [], path: [SIMD2<Float>] = [], x: Int64 = 0, y: Int64 = 0
        while let command = reader.varint() {
            // 1 : nouveau tracé, 2 : ligne, 7 : contour refermé.
            guard command & 7 == 1 || command & 7 == 2 else { continue }
            for _ in 0..<(command >> 3) {
                guard let dx = reader.varint(), let dy = reader.varint() else { return paths + (path.isEmpty ? [] : [path]) }
                x &+= ProtobufReader.signed(dx)
                y &+= ProtobufReader.signed(dy)
                if command & 7 == 1, !path.isEmpty { paths.append(path); path = [] }
                path.append(SIMD2(Float(x) * scale, Float(y) * scale))
            }
        }
        if !path.isEmpty { paths.append(path) }
        return paths
    }
}

/// Lecture séquentielle du format Protocol Buffers, sans copie des octets.
struct ProtobufReader {
    struct Field {
        let number: Int
        let integer: UInt64
        let bytes: Range<Int>?
    }

    let storage: [UInt8]
    private var index: Int
    private let end: Int
    private(set) var failed = false

    init(_ storage: [UInt8]) { self.init(storage, 0..<storage.count) }

    init(_ storage: [UInt8], _ range: Range<Int>) {
        self.storage = storage
        index = range.lowerBound
        end = range.upperBound
    }

    static func signed(_ value: UInt64) -> Int64 { Int64(bitPattern: value >> 1) ^ -Int64(bitPattern: value & 1) }

    func text(_ range: Range<Int>) -> String { String(decoding: storage[range], as: UTF8.self) }

    /// Nil à la fin, ou si le nombre est tronqué (`failed`).
    mutating func varint() -> UInt64? {
        guard index < end else { return nil }
        var result: UInt64 = 0, shift: UInt64 = 0
        while index < end, shift < 64 {
            let byte = storage[index]
            index += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte < 0x80 { return result }
            shift += 7
        }
        failed = true
        return nil
    }

    mutating func next() -> Field? {
        guard !failed, let key = varint() else { return nil }
        let number = Int(truncatingIfNeeded: key >> 3)
        switch key & 7 {
        case 0:
            guard let value = varint() else { failed = true; return nil }
            return Field(number: number, integer: value, bytes: nil)
        case 1: return fixed(number, 8)
        case 5: return fixed(number, 4)
        case 2:
            guard let length = varint(), length <= UInt64(end - index) else { failed = true; return nil }
            let range = index..<(index + Int(length))
            index = range.upperBound
            return Field(number: number, integer: 0, bytes: range)
        default:
            failed = true
            return nil
        }
    }

    private mutating func fixed(_ number: Int, _ size: Int) -> Field? {
        guard end - index >= size else { failed = true; return nil }
        let value = (0..<size).reduce(UInt64(0)) { $0 | UInt64(storage[index + $1]) << UInt64(8 * $1) }
        index += size
        return Field(number: number, integer: value, bytes: nil)
    }
}
