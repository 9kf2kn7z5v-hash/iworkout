import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Lecture de Santé par lots")
struct ReadingBatchesTests {
    private func span(_ hour: Double, _ minutes: Double = 60) -> DateInterval {
        DateInterval(start: Date(timeIntervalSinceReferenceDate: hour * 3_600), duration: minutes * 60)
    }

    @Test("Chaque séance est lue une fois, dans un lot sans séance voisine")
    func every_session_once() {
        // Une course par jour, enregistrée aussi par une autre app un jour sur trois.
        let spans = (0..<100).reversed().flatMap { day -> [DateInterval] in
            let run = span(Double(day) * 24)
            return day % 3 == 0 ? [run, span(Double(day) * 24 + 0.01, 58)] : [run]
        }
        let batches = ReadingBatches.make(Array(spans.enumerated()), size: 16) { $0.element }
        #expect(batches.flatMap { $0.map(\.offset) }.sorted() == Array(spans.indices))
        #expect(batches.allSatisfy { $0.count <= 16 })
        #expect(batches.count <= 11)
        for batch in batches {
            let sorted = batch.map(\.element).sorted { $0.start < $1.start }
            #expect(zip(sorted, sorted.dropFirst()).allSatisfy { $1.start.timeIntervalSince($0.end) > ReadingBatches.margin })
        }
    }

    @Test("Séances toutes simultanées : une par lot")
    func simultaneous() {
        let batches = ReadingBatches.make([span(0), span(0), span(0.5)], size: 10) { $0 }
        #expect(batches.map(\.count) == [1, 1, 1])
        #expect(ReadingBatches.make([DateInterval](), size: 10) { $0 }.isEmpty)
    }

    @Test("Une mesure revient à sa séance, même commencée avant le départ ou finie après")
    func owner() {
        let spans = [span(0), span(10), span(20)], starts = spans.map(\.start), ends = spans.map(\.end)
        func find(_ hour: Double, _ minutes: Double) -> Int? {
            let item = span(hour, minutes)
            return ReadingBatches.owner(from: item.start, to: item.end, starts: starts, ends: ends)
        }
        #expect(find(10.5, 1) == 1)
        #expect(find(9.95, 10) == 1)      // à cheval sur le départ
        #expect(find(9.9, 2) == 1)        // finie juste avant le départ
        #expect(find(1.05, 2) == 0)       // commencée juste après la fin
        #expect(find(30, 1) == 2)
        #expect(find(-3, 1) == 0)
        #expect(ReadingBatches.owner(from: starts[0], to: ends[0], starts: [], ends: []) == nil)
    }
}
