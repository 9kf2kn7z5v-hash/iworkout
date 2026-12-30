import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Écrans de la montre")
struct WatchScreenTests {
    @Test("Affichage d'origine : inchangé par le contrôle, et propre à chaque sport", arguments: WorkoutSport.allCases)
    func standard(_ sport: WorkoutSport) {
        let screens = WatchLayouts.standard(for: sport)
        #expect(WatchLayouts.checked(screens, for: sport) == screens)
        #expect(Set(screens.map(\.id)).count == screens.count)
        #expect(!WatchLayouts().isCustom(sport))
        #expect(WatchLayouts()[sport] == screens)
        if !sport.isOutdoor { #expect(!screens.contains { $0.kind == .map || $0.kind == .compass || $0.compass != .hidden }) }
    }

    @Test("Marche : temps, distance, FC et les trois anneaux, sans boussole")
    func walk() {
        let main = WatchLayouts.standard(for: .walk)[0]
        #expect(main.metrics == [.elapsed, .distance, .heart, .rings])
        #expect(main.compass == .hidden)
    }

    @Test("Ordre, données et écrans masqués survivent à l'aller-retour vers la montre")
    func roundtrip() throws {
        var settings = AppSettings()
        var layouts = WatchLayouts(), screens = layouts[.run]
        screens.swapAt(0, 1)
        screens[1].metrics = [.power, .cadence]
        screens[2].isShown = false
        layouts[.run] = screens
        settings.watchLayouts = layouts
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(read == settings)
        #expect(read.watchLayouts?[.run] == screens)
        #expect(read.watchLayouts?.shown(for: .run).count == screens.count - 1)
        #expect(read.watchLayouts?.isCustom(.walk) == false)
    }

    @Test("Doublons, excès et données d'un autre sport sont retirés")
    func checks() {
        var layouts = WatchLayouts()
        layouts[.strength] = [
            .init(id: "a", kind: .metrics, metrics: [.heart, .heart, .pace, .calories], compass: .wind),
            .init(id: "b", kind: .map), .init(id: "c", kind: .rings), .init(id: "d", kind: .rings), .init(id: "a", kind: .zones),
            .init(id: "e", kind: .metrics, metrics: [.distance])
        ]
        let screens = layouts[.strength]
        // L'écran des séries manque dans un choix ancien : il revient devant.
        #expect(screens.map(\.id) == ["sets", "a", "c", "e"])
        #expect(screens[1].metrics == [.heart, .calories])
        #expect(screens[1].compass == .hidden)
        #expect(screens[3].metrics == [.elapsed])
        layouts[.run] = [.init(id: "a", kind: .metrics, metrics: WatchMetric.allCases)]
        #expect(layouts[.run][0].metrics.count == 5)
    }

    @Test("Musculation : séries et intensité se composent, un choix ancien garde son affichage")
    func strength() throws {
        #expect(WatchLayouts.standard(for: .strength).prefix(2).map(\.id) == ["sets", "strength"])
        #expect(!WatchLayouts.standard(for: .run).contains { $0.kind == .sets })
        var layouts = WatchLayouts(), screens = layouts[.strength]
        screens[0].metrics = [.sets, .volume, .elapsed, .calories]
        screens[0].show(.figure, false)
        screens[1].metrics = [.heart, .rings, .reps]
        screens[1].show(.gauge, false)
        screens.swapAt(0, 1)
        layouts[.strength] = screens
        let read = try JSONDecoder().decode(WatchLayouts.self, from: JSONEncoder().encode(layouts))
        let intensity = read[.strength][0], sets = read[.strength][1]
        #expect(read == layouts && sets.metrics == [.sets, .volume, .elapsed] && !sets.shows(.figure))
        #expect(intensity.metrics == [.heart, .reps] && intensity.shows(.rings) && !intensity.shows(.gauge) && !intensity.shows(.figure))

        // Sans donnée, l'écran des séries reste nu ; celui de l'intensité, fixe auparavant, retrouve les siennes.
        layouts[.strength] = [.init(id: "strength", kind: .strength), .init(id: "sets", kind: .sets)]
        #expect(layouts[.strength].map(\.metrics) == [[.elapsed, .heart, .calories], []])
        #expect(WatchMetric.available(for: .run).allSatisfy { ![.sets, .reps, .volume].contains($0) })

        var log = StrengthLog(muscles: [.chest])
        #expect(log.totalReps == nil && log.totalVolume == nil)
        for (reps, kilos) in [(10, 50.0), (8, 55)] {
            log.begin(at: Date(timeIntervalSince1970: 0))
            log.finish(at: Date(timeIntervalSince1970: 60), reps: reps, kilos: kilos)
        }
        #expect(log.totalReps == 18 && log.totalVolume == 940)
    }

    @Test("Il reste toujours un écran")
    func never_empty() {
        var layouts = WatchLayouts()
        layouts[.run] = [.init(id: "a", kind: .rings, isShown: false), .init(id: "b", kind: .map, isShown: false)]
        #expect(layouts.shown(for: .run).map(\.id) == ["a"])
        layouts[.walk] = []
        #expect(layouts[.walk] == WatchLayouts.standard(for: .walk))
        layouts.reset(.run)
        #expect(!layouts.isCustom(.run))
    }

    @Test("Écran ou donnée inconnus : ignorés, les autres réglages sont gardés")
    func unknown_values() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        object["maxHeartRateBpm"] = 187
        object["watchLayouts"] = ["run": [["id": "x", "kind": "hologramme"], ["id": "m", "kind": "metrics", "metrics": ["heart", "télépathie"]]]]
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(read.maxHeartRateBpm == 187)
        #expect(read.watchLayouts?[.run].map(\.id) == ["m"])
        #expect(read.watchLayouts?[.run].first?.metrics == [.heart])
        object["watchLayouts"] = "illisible"
        let broken = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(broken.maxHeartRateBpm == 187)
        #expect(broken.watchLayouts == nil)
    }
}
