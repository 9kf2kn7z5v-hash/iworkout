import Foundation

/// Séries converties en octets bruts : relire deux heures de mesures coûte une copie
/// mémoire, là où un décodage JSON point par point prend plusieurs centaines de millisecondes.
enum PackedSeries {
    static func pack(_ samples: [MetricSample]) -> Data {
        pack(samples, width: 2) { $1[$0 * 2] = $2.timestamp.timeIntervalSinceReferenceDate; $1[$0 * 2 + 1] = $2.value }
    }

    static func samples(_ data: Data) -> [MetricSample] {
        unpack(data, width: 2) { MetricSample(timestamp: Date(timeIntervalSinceReferenceDate: $0[$1]), value: $0[$1 + 1]) }
    }

    static func pack(_ points: [GPSSample]) -> Data {
        pack(points, width: 7) { index, buffer, point in
            let base = index * 7
            buffer[base] = point.timestamp.timeIntervalSinceReferenceDate
            buffer[base + 1] = point.latitude
            buffer[base + 2] = point.longitude
            buffer[base + 3] = point.altitude
            buffer[base + 4] = point.horizontalAccuracy
            buffer[base + 5] = point.speedMs
            buffer[base + 6] = point.verticalAccuracy ?? .nan
        }
    }

    static func points(_ data: Data) -> [GPSSample] {
        unpack(data, width: 7) { values, base in
            GPSSample(timestamp: Date(timeIntervalSinceReferenceDate: values[base]), latitude: values[base + 1],
                      longitude: values[base + 2], altitude: values[base + 3], horizontalAccuracy: values[base + 4],
                      speedMs: values[base + 5], verticalAccuracy: values[base + 6].isNaN ? nil : values[base + 6])
        }
    }

    static func pack(_ intervals: [EnergyInterval]) -> Data {
        pack(intervals, width: 3) {
            $1[$0 * 3] = $2.start.timeIntervalSinceReferenceDate
            $1[$0 * 3 + 1] = $2.end.timeIntervalSinceReferenceDate
            $1[$0 * 3 + 2] = $2.kilocalories
        }
    }

    static func intervals(_ data: Data) -> [EnergyInterval] {
        unpack(data, width: 3) {
            EnergyInterval(start: Date(timeIntervalSinceReferenceDate: $0[$1]), end: Date(timeIntervalSinceReferenceDate: $0[$1 + 1]),
                           kilocalories: $0[$1 + 2])
        }
    }

    private static func pack<Element>(_ items: [Element], width: Int, _ write: (Int, inout [Double], Element) -> Void) -> Data {
        var buffer = [Double](repeating: 0, count: items.count * width)
        for (index, item) in items.enumerated() { write(index, &buffer, item) }
        return buffer.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private static func unpack<Element>(_ data: Data, width: Int, _ read: ([Double], Int) -> Element) -> [Element] {
        let count = data.count / MemoryLayout<Double>.stride
        guard count > 0, count % width == 0, data.count == count * MemoryLayout<Double>.stride else { return [] }
        let values = [Double](unsafeUninitializedCapacity: count) { buffer, initialized in
            _ = data.copyBytes(to: buffer)
            initialized = count
        }
        return stride(from: 0, to: count, by: width).map { read(values, $0) }
    }
}

/// Activité Santé enregistrée sous forme compacte dans le cache.
struct PackedWorkout: Codable {
    static let currentVersion = 1

    let version: Int
    let readAt: Date
    var header: WorkoutReading
    var route: Data
    var energy: Data?
    var series: [WorkoutSection: Data]

    init(_ reading: WorkoutReading, readAt: Date) {
        version = Self.currentVersion
        self.readAt = readAt
        header = reading
        route = PackedSeries.pack(reading.workout.routePoints)
        energy = reading.workout.activeEnergyIntervals.map { PackedSeries.pack($0) }
        series = [:]
        for (section, path) in Self.paths {
            let samples = reading.workout[keyPath: path]
            if !samples.isEmpty { series[section] = PackedSeries.pack(samples) }
            header.workout[keyPath: path] = []
        }
        header.workout.routePoints = []
        header.workout.activeEnergyIntervals = nil
    }

    var reading: WorkoutReading {
        var result = header
        for (section, path) in Self.paths {
            if let data = series[section] { result.workout[keyPath: path] = PackedSeries.samples(data) }
        }
        result.workout.routePoints = PackedSeries.points(route)
        result.workout.activeEnergyIntervals = energy.map { PackedSeries.intervals($0) }
        return result
    }

    private static var paths: [(WorkoutSection, WritableKeyPath<HealthWorkout, [MetricSample]>)] {
        [(.heart, \.heartRateSamples), (.distance, \.distanceSamples), (.speed, \.runningSpeedSamples), (.power, \.powerSamples),
         (.stride, \.strideLengthSamples), (.contact, \.groundContactTimeMsSamples), (.oscillation, \.verticalOscillationCmSamples),
         (.steps, \.stepCountSamples)]
    }
}

/// Cache des activités Santé déjà ouvertes : quelques-unes en mémoire, les autres sur
/// disque, les plus anciennement consultées étant retirées au-delà de la limite.
/// Tout y est recalculable depuis Santé ; rien n'y est modifié.
public actor WorkoutDetailCache {
    public struct Hit: Sendable {
        public let reading: WorkoutReading
        /// Vrai si l'activité a été lue peu après sa fin : des mesures ont pu arriver depuis.
        public let isProvisional: Bool
    }

    private let directory: URL
    private let diskLimit: Int
    private let memoryLimit: Int
    private var memory: [(id: String, hit: Hit)] = []

    public init(directory: URL? = nil, diskLimit: Int = 80_000_000, memoryLimit: Int = 3) {
        self.directory = directory ?? StorageLocation.caches.appendingPathComponent("health-workouts", isDirectory: true)
        self.diskLimit = diskLimit
        self.memoryLimit = memoryLimit
    }

    public func reading(id: String) -> Hit? {
        if let index = memory.firstIndex(where: { $0.id == id }) {
            let item = memory.remove(at: index)
            memory.append(item)
            return item.hit
        }
        let url = file(id)
        guard let data = try? Data(contentsOf: url),
              let packed = try? PropertyListDecoder().decode(PackedWorkout.self, from: data),
              packed.version == PackedWorkout.currentVersion, packed.header.workout.id == id else { return nil }
        // La date de modification sert d'ordre de consultation.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        let hit = Hit(reading: packed.reading, isProvisional: Self.isProvisional(packed.header.workout, readAt: packed.readAt))
        remember(id, hit)
        return hit
    }

    /// Une lecture incomplète ou en erreur n'est jamais conservée : elle masquerait des mesures.
    public func store(_ reading: WorkoutReading, readAt: Date = Date()) {
        guard reading.isComplete, reading.failed.isEmpty else { return }
        remember(reading.workout.id, Hit(reading: reading, isProvisional: Self.isProvisional(reading.workout, readAt: readAt)))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(PackedWorkout(reading, readAt: readAt)) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(reading.workout.id), options: Self.writing)
        trim()
    }

    public func releaseMemory() { memory = [] }

    private static func isProvisional(_ workout: HealthWorkout, readAt: Date) -> Bool {
        readAt.timeIntervalSince(workout.endDate) < DigestStore.settlingDelay
    }

    private static var writing: Data.WritingOptions {
        #if os(iOS) || os(watchOS)
        return [.atomic, .completeFileProtection]
        #else
        return .atomic
        #endif
    }

    private func remember(_ id: String, _ hit: Hit) {
        memory.removeAll { $0.id == id }
        memory.append((id, hit))
        if memory.count > memoryLimit { memory.removeFirst(memory.count - memoryLimit) }
    }

    private func file(_ id: String) -> URL { directory.appendingPathComponent(id + ".plist") }

    private func trim() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        var items = files.compactMap { url -> (url: URL, date: Date, size: Int)? in
            guard let values = try? url.resourceValues(forKeys: keys), let date = values.contentModificationDate else { return nil }
            return (url, date, values.fileSize ?? 0)
        }.sorted { $0.date < $1.date }
        var total = items.reduce(0) { $0 + $1.size }
        while total > diskLimit, items.count > 1 {
            let oldest = items.removeFirst()
            try? FileManager.default.removeItem(at: oldest.url)
            total -= oldest.size
        }
    }
}
