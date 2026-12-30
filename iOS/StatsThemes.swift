import SwiftUI
import Charts
import iWorkoutShared

/// Forme : l'état du moment, ce qu'en disent les données, puis le travail fourni.
struct FormTheme: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        FitnessCard(showsThresholds: true)
        ObservationsCard()
        load_card
        if !model.strength.sessions.isEmpty { strength_card }
        MoreLinks {
            MoreLink(tr("Énergie du jour et récupération"), "battery.75percent") { ReadinessView() }
            Divider()
        }
    }

    // MARK: - Charge

    private var load_card: some View {
        AthleteCard(title: tr("Charge d’entraînement"), systemImage: "scalemass", identifier: "load-card") {
            LoadPage()
        } content: {
            PlainHint(tr("Ce que tes séances demandent à ton corps. Fond : ce que tu as construit en six semaines. Fatigue : ce que tu as accumulé cette semaine."))
            AthleteState(rows: 5, label: tr("Calcul de la charge")) { athlete in
                if athlete.load.days.contains(where: { $0.load > 0 }) {
                    LoadPlot(days: Array(athlete.load.days.suffix(90)), reliableFrom: athlete.load.reliableFrom, showsForm: false)
                    if athlete.load.intensity.totalSeconds >= 600 {
                        Text(tr("Intensités sur 28 jours")).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textSecondary)
                        IntensityBar(values: athlete.load.intensity.seconds, labels: [tr("Facile"), tr("Modérée"), tr("Élevée")]) { Formatters.duration_string(seconds: $0) }
                    }
                } else if model.digests.isWorking {
                    ChartSkeleton(height: 150, label: tr("Calcul de la charge"))
                } else {
                    UnavailableNote(message: tr("Aucune charge calculable."), systemImage: "heart.slash", unlock: tr("enregistrer des séances avec la fréquence cardiaque de la montre."))
                }
            }
        }
    }

    // MARK: - Musculation

    private var strength_card: some View {
        AthleteCard(title: tr("Musculation"), systemImage: "dumbbell.fill", identifier: "strength-card") { StrengthPage() } content: {
            if model.strength.history.isEmpty {
                PlainHint(tr("Ouvre une séance de musculation et choisis ses muscles pour suivre ta semaine."))
            } else if let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date()) { StrengthWeek(interval: week, now: Date()) }
        }
    }
}

/// Course : la manière de courir sur un an, puis le terrain et les parcours.
struct RunTheme: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        efficiency_card
        technique_card
        terrain_card
        routes_card
        MoreLinks {
            MoreLink(tr("Comparer des séances"), "arrow.left.arrow.right") { SessionComparisonView() }
            Divider()
            MoreLink(tr("Musique et allure"), "music.note") { MediaPacePage() }
            Divider()
        }
    }


    private var recent_runs: [SessionDigest] {
        model.digests.runs.filter { $0.setting != .indoor && Date().timeIntervalSince($0.start) <= 365 * 86_400 }.reversed()
    }

    private var efficiency_card: some View {
        let values = recent_runs.filter { $0.hasReliableHeart }.compactMap { run in run.efficiency.map { DatedValue(id: run.id, date: run.start, value: $0) } }
        return AthleteCard(title: tr("Endurance et efficacité"), systemImage: "heart.text.square", tint: IWTheme.metricHeartRate, guide: .efficiency, identifier: "efficiency-card") {
            EfficiencyPage()
        } content: {
            PlainHint(tr("Les mètres parcourus à chaque battement de cœur. Si la courbe monte, tu vas aussi loin en te fatiguant moins."))
            if values.count >= 4 {
                TrendPlot(values: values, average: TrendPlot.average(values), tint: IWTheme.metricHeartRate,
                          format: { tr("\(model.units.number($0, 2)) m par battement") }, height: 120, identifier: "efficiency-trend")
            } else { waiting(tr("Moins de quatre sorties dehors avec fréquence cardiaque."), "heart.slash", tr("courir avec la montre au poignet.")) }
        }
    }

    private var technique_card: some View {
        let values = recent_runs.compactMap { run in run.cadence.map { DatedValue(id: run.id, date: run.start, value: $0) } }
        return AthleteCard(title: tr("Technique de course"), systemImage: "figure.run", tint: IWTheme.metricCadence, guide: .cadence, identifier: "technique-card") {
            TechniquePage()
        } content: {
            PlainHint(tr("Ta façon de courir : ici, le nombre de pas par minute. Souvent entre 160 et 180."))
            if values.count >= 4 {
                TrendPlot(values: values, average: TrendPlot.average(values), tint: IWTheme.metricCadence,
                          format: { tr("\(model.units.number($0)) pas/min") }, height: 120, identifier: "cadence-trend")
            } else { waiting(tr("Moins de quatre sorties avec cadence."), "figure.run", tr("enregistrer tes sorties avec la montre.")) }
        }
    }

    @ViewBuilder private func waiting(_ message: String, _ symbol: String, _ unlock: String) -> some View {
        if model.digests.phase.isLoading || model.digests.isWorking { ChartSkeleton(height: 120, label: tr("Lecture de l’historique")) }
        else { UnavailableNote(message: message, systemImage: symbol, unlock: unlock) }
    }

    // MARK: - Terrain et parcours

    private var terrain_card: some View {
        let runs = recent_runs
        let ascent = runs.reduce(0) { $0 + ($1.ascent ?? 0) }
        let climbs = runs.flatMap(\.climbs).count
        return AthleteCard(title: tr("Terrain et météo"), systemImage: "mountain.2.fill", tint: IWTheme.metricElevation, guide: .ascentRate, identifier: "terrain-card") {
            TerrainPage()
        } content: {
            if ascent > 0 {
                MetricRow(tr("Dénivelé positif sur un an"), value: model.units.height(ascent)).font(.subheadline)
                MetricRow(tr("Montées reconnues"), value: "\(climbs)").font(.subheadline)
            } else { waiting(tr("Aucun dénivelé mesuré sur un an."), "mountain.2", tr("courir dehors avec le GPS.")) }
        }
    }

    private var routes_card: some View {
        AthleteCard(title: tr("Parcours habituels"), systemImage: "map", tint: IWTheme.accent, identifier: "routes-card") {
            UsualRoutesPage()
        } content: {
            AthleteState(rows: 2, label: tr("Recherche des parcours")) { athlete in
                if let route = athlete.routes.first, let best = route.best {
                    HStack(spacing: 12) {
                        ShapeSketch(shape: route.shape).frame(width: 56, height: 56).background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr(grouped: "\(model.units.distance(route.meters)) · \(route.passages.count) passages")).font(.subheadline.weight(.semibold))
                            Text(tr(grouped: "Meilleur : \(Formatters.duration_string(seconds: best.seconds))")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                        }
                    }
                    if athlete.routes.count > 1 { Text(tr(grouped: "\(athlete.routes.count) parcours reconnus")).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary) }
                } else { waiting(tr("Aucun parcours couru au moins deux fois."), "map", tr("refaire une boucle connue.")) }
            }
            NavigationLink { HeatmapPage() } label: {
                Label(tr("Ma carte de toutes les sorties"), systemImage: "map.fill").font(.subheadline.weight(.semibold)).frame(minHeight: IWTheme.touchTarget)
            }
            .accessibilityIdentifier("heatmap")
        }
    }
}

/// Pages voisines du thème, puis celles qui servent partout.
struct MoreLinks<Links: View>: View {
    @ViewBuilder let links: Links

    var body: some View {
        SectionCard(title: tr("Aller plus loin"), systemImage: "ellipsis.circle", tint: IWTheme.accent) {
            VStack(spacing: 0) {
                links
                MoreLink(tr("Comprendre mes métriques"), "text.book.closed") { GuideLibrary() }
                Divider()
                MoreLink(tr("Tous mes outils"), "square.grid.2x2") { WorkoutTools(session: nil) }
            }
        }
    }
}

struct MoreLink<Page: View>: View {
    let title: String
    let symbol: String
    let page: () -> Page

    init(_ title: String, _ symbol: String, @ViewBuilder page: @escaping () -> Page) {
        self.title = title
        self.symbol = symbol
        self.page = page
    }

    var body: some View {
        NavigationLink(destination: page) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                DisclosureChevron()
            }
            .frame(minHeight: IWTheme.touchTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
