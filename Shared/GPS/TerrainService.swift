import Foundation

/// Altitudes d'un modèle de terrain (Copernicus, maille de 90 m) servies par Open-Meteo.
/// Appelé uniquement à la demande : des positions du parcours sont envoyées au service.
public enum TerrainService {
    static let batch = 100

    /// Parcours complété par le modèle de terrain. Nil si une partie de la réponse manque :
    /// un profil à trous n'est jamais présenté comme complet.
    public static func elevated(_ pins: [CoursePin]) async -> [CoursePin]? {
        let marks = positions(pins)
        guard marks.count >= 2 else { return nil }
        var heights: [Double] = []
        for start in stride(from: 0, to: marks.count, by: batch) {
            let part = Array(marks[start..<min(marks.count, start + batch)])
            guard let url = url(part.map(\.pin)), let (data, response) = try? await OpenMeteo.network.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let values = parse(data), values.count == part.count else { return nil }
            heights += values
        }
        return apply(heights, marks: marks.map(\.meters), to: pins)
    }

    /// Un point tous les 60 m environ, 400 au plus.
    static func positions(_ pins: [CoursePin]) -> [(meters: Double, pin: CoursePin)] {
        guard pins.count >= 2 else { return [] }
        let total = LoopPlanner.length(pins)
        guard total > 0 else { return [] }
        let count = min(399, max(1, Int((total / 60).rounded(.up))))
        var result: [(Double, CoursePin)] = [], walked = 0.0, next = 0
        for (a, b) in zip(pins, pins.dropFirst()) {
            let length = a.distance(to: b)
            while next <= count, length > 0 {
                let target = total * Double(next) / Double(count)
                guard target <= walked + length + 1e-6 else { break }
                let share = min(1, max(0, (target - walked) / length))
                result.append((target, CoursePin(a.latitude + share * (b.latitude - a.latitude), a.longitude + share * (b.longitude - a.longitude))))
                next += 1
            }
            walked += length
        }
        return result
    }

    static func url(_ pins: [CoursePin]) -> URL? {
        func list(_ key: KeyPath<CoursePin, Double>) -> String {
            pins.map { String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), $0[keyPath: key]) }.joined(separator: ",")
        }
        return URL(string: "https://api.open-meteo.com/v1/elevation?latitude=\(list(\.latitude))&longitude=\(list(\.longitude))")
    }

    static func parse(_ data: Data) -> [Double]? {
        struct Response: Decodable { let elevation: [Double?] }
        guard let values = try? JSONDecoder().decode(Response.self, from: data).elevation else { return nil }
        let known = values.compactMap { $0 }.filter { $0.isFinite && (-500...9_000).contains($0) }
        return known.count == values.count ? known : nil
    }

    static func apply(_ heights: [Double], marks: [Double], to pins: [CoursePin]) -> [CoursePin]? {
        guard heights.count == marks.count, heights.count >= 2 else { return nil }
        var walked = 0.0, cursor = 0
        return pins.indices.map { index in
            if index > 0 { walked += pins[index - 1].distance(to: pins[index]) }
            while cursor < marks.count - 2, marks[cursor + 1] <= walked { cursor += 1 }
            let share = min(1, max(0, (walked - marks[cursor]) / max(0.001, marks[cursor + 1] - marks[cursor])))
            var pin = pins[index]
            pin.elevation = heights[cursor] + share * (heights[cursor + 1] - heights[cursor])
            return pin
        }
    }
}
