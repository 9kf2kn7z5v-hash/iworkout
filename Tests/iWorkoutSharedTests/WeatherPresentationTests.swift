import Foundation
import Testing
import iWorkoutShared

@Suite("Présentation de la météo")
struct WeatherPresentationTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Observation récente : fraîche, libellé « maintenant »")
    func fresh_observation() {
        let fetched = now.addingTimeInterval(-10 * 60)
        #expect(WeatherPresentation.is_fresh(fetched_at: fetched, now: now))
        #expect(WeatherPresentation.age_label(fetched_at: fetched, now: now) == "maintenant")
    }

    @Test("Observation vieille : jamais présentée comme actuelle")
    func stale_observation() {
        let fetched = now.addingTimeInterval(-30 * 60)
        #expect(WeatherPresentation.is_fresh(fetched_at: fetched, now: now) == false)
        #expect(WeatherPresentation.age_label(fetched_at: fetched, now: now) == "il y a 30 min")
    }

    @Test("Limite exacte du seuil : encore fraîche")
    func threshold_boundary() {
        let fetched = now.addingTimeInterval(-15 * 60)
        #expect(WeatherPresentation.is_fresh(fetched_at: fetched, now: now))
    }
}

@Suite("Points cardinaux")
struct WindMathCardinalTests {

    @Test("Cardinaux principaux")
    func main_cardinals() {
        #expect(WindMath.cardinal_name(0) == "N")
        #expect(WindMath.cardinal_name(90) == "E")
        #expect(WindMath.cardinal_name(180) == "S")
        #expect(WindMath.cardinal_name(270) == "O")
    }

    @Test("Arrondi au point le plus proche")
    func rounding() {
        #expect(WindMath.cardinal_name(45) == "NE")
        #expect(WindMath.cardinal_name(44) == "NE")
        #expect(WindMath.cardinal_name(20) == "NNE")
    }

    @Test("Angles négatifs et > 360 normalisés")
    func normalization() {
        #expect(WindMath.cardinal_name(-90) == "O")
        #expect(WindMath.cardinal_name(450) == "E")
        #expect(WindMath.cardinal_name(405) == "NE")
    }
}
