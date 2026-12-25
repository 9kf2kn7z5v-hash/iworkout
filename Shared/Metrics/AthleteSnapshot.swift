import Foundation

/// Tout ce que l'historique dit du coureur à un instant donné. Calculé en une fois, hors
/// de l'interface, puis partagé par les écrans : ils affichent donc les mêmes valeurs.
public struct AthleteSnapshot: Sendable {
    public let computed: Date
    /// Charge de toutes les activités, et de la course seule.
    public let load: TrainingLoad
    public let runLoad: TrainingLoad
    public let profile: PhysiologyProfile
    public let projections: [RaceProjection]
    /// Forme aérobie hebdomadaire sur un an, calée sur les performances quand c'est possible.
    public let fitness: [AerobicTrend.Point]
    /// Parcours habituels, observations et comparaisons encore impossibles. Vides tant que
    /// l'historique n'a pas été entièrement analysé.
    public let routes: [UsualRoute]
    public let observations: [Insight]
    public let pending: [String]
    public let readiness: Readiness?
    public let wellness: [WellnessDay]
    /// Énergie restante, heure par heure. Nil sans récupération calculable.
    public let energy: DayEnergy?

    /// `complete` : l'analyse de l'historique est terminée. Les étapes longues attendent ce moment.
    public init(_ digests: [SessionDigest], settings: AppSettings, wellness: [WellnessDay] = [], complete: Bool = true,
                now: Date = Date(), calendar: Calendar = .current) {
        computed = now
        self.wellness = wellness
        let runs = digests.filter(\.isRun)
        let profile = PhysiologyProfile(digests, settings: settings, now: now)
        self.profile = profile
        let load = TrainingLoad(digests, settings: settings, thresholdHeart: profile.thresholdHeart, now: now, calendar: calendar)
        self.load = load
        runLoad = TrainingLoad(runs, settings: settings, thresholdHeart: profile.thresholdHeart, now: now, calendar: calendar)
        // La fatigue vient de toutes les activités, pas seulement de la course.
        let projections = RaceProjector(digests, settings: settings, profile: profile, load: load, now: now).projections()
        self.projections = projections
        let scale = profile.calibration ?? 1
        let fitness = profile.trend.weekly(from: now.addingTimeInterval(-365 * 86_400), to: now).map {
            AerobicTrend.Point(date: $0.date, value: $0.value * scale, runs: $0.runs)
        }
        self.fitness = fitness
        let state = Readiness(wellness, load: load, now: now)
        readiness = wellness.contains { !$0.isEmpty } ? state : nil
        energy = DayEnergy(digests, wellness: wellness, state: state, load: load, now: now) { earlier in
            // La valeur du matin ne doit pas déjà compter les séances du jour.
            Readiness(wellness, load: TrainingLoad(earlier, settings: settings, thresholdHeart: profile.thresholdHeart, now: now, calendar: calendar), now: now).score
        }
        guard complete else {
            routes = []
            observations = []
            pending = []
            return
        }
        let routes = RouteMatcher.routes(digests)
        self.routes = routes
        let engine = ObservationEngine(digests, settings: settings, profile: profile, load: load, projections: projections, routes: routes,
                                       fitness: fitness, wellness: wellness, now: now)
        observations = engine.found
        pending = engine.pending
    }
}
