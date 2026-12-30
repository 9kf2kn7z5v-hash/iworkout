import Charts
import SwiftUI
import iWorkoutShared

/// Page d'une rubrique de la séance. Elle suit le chargement de la fiche : ouverte avant la
/// fin de la lecture, elle se complète sur place.
struct SessionMetricScreen: View {
    let route: SessionMetricRoute
    let detail: SessionDetailModel
    let unitSystem: UnitSystem
    @Environment(PhoneAppModel.self) private var model
    @State private var overlay: SplitsPlot.Overlay = .heart
    @State private var showsNextNight: Bool?

    private var session: RunningSession { detail.session }
    private var figures: SessionFigures? { detail.figures }
    private var analysis: SessionAnalysis? { detail.analysis }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .folds_tab_bar()
        .toolbar {
            if let shared {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shared) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(tr("Partager la valeur"))
                }
            }
        }
    }

    private var shared: String? {
        let value: String? = switch route {
        case .pace: session.avgPaceSecPerKm.map(pace)
        case .speed: session.avgSpeedKmh.map(speed)
        case .heart: session.avgHeartRate.map { number($0, "bpm") }
        case .energy: session.activeEnergyKcal.map { number($0, "kcal") }
        default: nil
        }
        return value.map { "\(route.title) · \($0) · \(session.startDate.text(date: .abbreviated, time: .omitted))" }
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .time: WorkoutTimeDetail(session: session)
        case .pace, .speed: speed_page
        case .splits: splits_page
        case .power: power_page
        case .dynamics: dynamics_page
        case .elevation: elevation_page
        case .heart: heart_page
        case .zones: analysis_block(rows: 6) { HeartRateZonesCard(session: session, analysis: $0) }
        case .energy: energy_page
        case .load: load_page
        case .weather:
            if let exposure = detail.windExposure {
                OverviewPanel {
                    WindExposureRow(exposure: exposure)
                    caption(tr("Le vent compte comme de face dès qu’il ne vient pas du quart de cercle situé dans ton dos. Calcul : vent de l’heure la plus proche et direction du parcours, sans les pauses. Les rues et les arbres ne sont pas pris en compte."))
                }
            }
            analysis_block(rows: 6) { WeatherCard(session: session, analysis: $0) }
            if let air = detail.air, air.hasData { AirPanel(air: air) }
        case .previousNight, .nextNight: night_page
        case .quality: quality_page
        }
    }

    // MARK: - Aides

    private func number(_ value: Double, _ unit: String, _ decimals: Int = 0) -> String {
        Formatters.number_string(value, decimals: decimals) + (unit.isEmpty ? "" : " " + unit)
    }
    private func pace(_ value: Double) -> String { Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem) }
    private func speed(_ value: Double) -> String { Formatters.speed_string(kmh: value, unitSystem: unitSystem) }
    private func distance(_ meters: Double) -> String { Formatters.distance_string(meters: meters, unitSystem: unitSystem) }

    /// Contenu qui dépend de l'analyse : silhouette pendant son calcul, erreur si la séance n'a pas pu être lue.
    @ViewBuilder private func analysis_block<Content: View>(rows: Int, @ViewBuilder _ content: (SessionAnalysis) -> Content) -> some View {
        if let analysis {
            content(analysis)
        } else if let failure = detail.phase(.measures).failure {
            LoadFailureNote(message: failure) { detail.retry(model) }
        } else {
            OverviewPanel { RowsSkeleton(rows: rows, label: tr("Analyse de la séance en cours")) }
        }
    }

    private func curve(_ curve: SessionFigures.Curve, title: String, tint: Color, style: HealthFitPlotStyle, average: Double? = nil,
                       values: [(String, String?)], phase: LoadPhase, missing: String, unlock: String, source: String? = nil,
                       identifier: String = "detail-metric-chart", height: CGFloat = 230, relief: Bool = true,
                       format: @escaping (Double) -> String) -> some View {
        MetricCurveCard(title: title, curve: curve, figures: figures, tint: tint, style: style, average: average,
                        values: values.compactMap { item in item.1.map { (item.0, $0) } }, phase: phase, missing: missing, unlock: unlock,
                        source: source, identifier: identifier, height: height, showsRelief: relief, unitSystem: unitSystem,
                        retry: { detail.retry(model) }, format: format)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View {
        HStack(spacing: 0) {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
            GuideDot(title: text)
        }
    }

    // MARK: - Allure et vitesse

    @ViewBuilder private var speed_page: some View {
        let isPace = route == .pace
        let stats = figures?[isPace ? .pace : .speed].stats
        curve(isPace ? .pace : .speed, title: route.title, tint: IWTheme.metricPace, style: isPace ? .pace : .speed,
              average: isPace ? session.avgPaceSecPerKm : session.avgSpeedKmh,
              values: isPace
                ? [(tr("Moyenne"), session.avgPaceSecPerKm.map(pace)), (tr("Meilleure"), stats.map { pace($0.min) }), (tr("Équivalent plat"), equivalent_pace.map(pace))]
                : [(tr("Moyenne"), session.avgSpeedKmh.map(speed)), (tr("Maximum"), (stats?.max ?? session.maxSpeedKmh).map(speed))],
              phase: detail.phase(.speed, .route, .distance),
              missing: tr("Aucune vitesse horodatée pendant cette séance."), unlock: tr("enregistrer un parcours GPS ou la distance avec la montre."),
              source: figures.map { (isPace ? $0.paceSource : $0.speedSource).label(unitSystem: unitSystem) },
              format: isPace ? pace : speed)
        if let halves = figures?.halves {
            let a = halves.halfDistanceM / halves.firstSeconds, b = halves.halfDistanceM / halves.secondSeconds
            let change = (b / a - 1) * 100
            OverviewPanel {
                heading(abs(change) < 0.5 ? tr("Deux moitiés régulières") : change > 0 ? tr("Deuxième moitié plus rapide") : tr("Deuxième moitié plus lente"))
                HalfComparisonPlot(first: isPace ? pace(1000 / a) : speed(a * 3.6), second: isPace ? pace(1000 / b) : speed(b * 3.6),
                                   firstBetter: a >= b, fractions: (a / max(a, b), b / max(a, b)))
                caption(tr("Écart de vitesse : \(SignedPercentFormat.string(change)). Deux portions de \(distance(halves.halfDistanceM)), comptées en temps actif."))
            }
        }
        if let reserve = detail.reserve { EffortReservePanel(reserve: reserve) }
        if isPace, let equivalent_pace {
            OverviewPanel {
                heading(tr("Allure équivalente à plat"))
                OverviewRow(title: tr("Allure réelle"), value: session.avgPaceSecPerKm.map(pace) ?? "—")
                OverviewRow(title: tr("Équivalent plat"), value: pace(equivalent_pace))
                if let effort = figures?.effortMeters { OverviewRow(title: tr("Distance en km-effort"), value: distance(effort)) }
                caption(tr("Allure : chaque portion est pondérée par le coût énergétique de sa pente (modèle de Minetti, 2002). Distance : 100 m de dénivelé positif comptent pour 1 km de plat, convention du km-effort. Deux repères différents, sans le vent ni la nature du sol."))
            }
        }
    }

    private var equivalent_pace: Double? {
        figures?.equivalentMeters.flatMap { RunningMath.pace_sec_per_km(active_seconds: session.activeDuration, distance_meters: $0) }
    }

    // MARK: - Splits

    @ViewBuilder private var splits_page: some View {
        analysis_block(rows: 8) { analysis in
            OverviewPanel {
                HStack {
                    heading(tr("Variation des splits"))
                    Spacer()
                    Menu {
                        Picker(tr("Mesure superposée"), selection: $overlay) {
                            ForEach(SplitsPlot.Overlay.allCases.filter { item in
                                item == .none || analysis.kilometerSplits.contains { item.value($0) != nil }
                            }) { Text(tr(stored: $0.rawValue)).tag($0) }
                        }
                    } label: {
                        Label(overlay == .none ? tr("Superposer") : tr(stored: overlay.rawValue), systemImage: "chevron.up.chevron.down")
                            .font(.footnote.weight(.medium)).foregroundStyle(overlay == .none ? IWTheme.accent : overlay.color)
                    }
                }
                SplitsPlot(splits: analysis.kilometerSplits, unitSystem: unitSystem, overlay: overlay, height: 220)
            }
            PerformanceSection(session: session, analysis: analysis, unitSystem: unitSystem)
        }
    }

    // MARK: - Puissance

    @ViewBuilder private var power_page: some View {
        let stats = figures?[.power].stats
        curve(.power, title: tr("Puissance"), tint: IWTheme.metricPower, style: .power, average: session.avgPower ?? stats?.mean,
              values: [(tr("Moyenne"), (session.avgPower ?? stats?.mean).map { number($0, "W") }), (tr("Maximum"), (session.maxPower ?? stats?.max).map { number($0, "W") })],
              phase: detail.phase(.power), missing: tr("Aucune puissance mesurée pendant cette séance."),
              unlock: tr("courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente."),
              source: tr("Santé · puissance de course mesurée par la montre ou le capteur")) { number($0, "W") }
        if let figures, !figures.powerBins.isEmpty {
            OverviewPanel {
                heading(tr("Temps passé à chaque puissance"))
                PowerDistributionPlot(bins: figures.powerBins)
            }
        }
        if let efforts = figures?.powerEfforts, efforts.count >= 2 {
            OverviewPanel {
                heading(tr("Courbe de puissance"))
                PowerCurvePlot(efforts: efforts)
                caption(tr("Meilleure moyenne tenue sans interruption sur chaque durée, pendant cette séance."))
            }
        }
        if let watts = detail.response?.meanPower {
            OverviewPanel {
                heading(tr("Régularité et rapport au poids"))
                if let variation = detail.response?.powerVariation { OverviewRow(title: tr("Variation de la puissance"), value: number(variation, "%", 1)) }
                if let mass = model.bodyMassKg { OverviewRow(title: tr("Puissance par kilo"), value: number(watts / mass, "W/kg", 2)) }
                caption(model.bodyMassKg == nil ? tr("Les W/kg s’affichent si ton poids est renseigné dans Santé.") : tr("Poids le plus récent de Santé : \(number(model.bodyMassKg ?? 0, "kg", 1))."))
            }
        }
        if let drift = analysis?.drift, drift.usedPower, let percent = drift.decouplingPercent {
            OverviewPanel {
                heading(tr("Découplage puissance / fréquence cardiaque"))
                if let p1 = drift.firstHalfPowerW, let p2 = drift.secondHalfPowerW, drift.firstHalfHeartRateBpm > 0, drift.secondHalfHeartRateBpm > 0 {
                    let a = p1 / drift.firstHalfHeartRateBpm, b = p2 / drift.secondHalfHeartRateBpm
                    HalfComparisonPlot(first: number(a, "W/bpm", 2), second: number(b, "W/bpm", 2), firstBetter: a >= b,
                                       fractions: (a / max(a, b), b / max(a, b)))
                }
                OverviewRow(title: tr("Découplage"), value: SignedPercentFormat.string(percent))
                caption(tr("Part d’efficacité perdue entre les deux moitiés du temps actif. Sous 5 %, l’effort reste généralement stable sur le plan aérobie."))
            }
        }
    }

    // MARK: - Dynamique

    @ViewBuilder private var dynamics_page: some View {
        let watch = tr("courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente.")
        dynamic(.cadence, tr("Cadence"), IWTheme.metricCadence, tr("pas/min"), 0, detail.phase(.steps), missing: tr("Aucune série de pas pendant cette séance."),
                unlock: tr("enregistrer la séance avec une montre qui compte les pas."), source: tr("Pas de Santé, moyennés sur une minute glissante"))
        dynamic(.stride, tr("Longueur de pas"), .indigo, "cm", 0, detail.phase(.stride), missing: tr("La longueur de pas n’a pas été mesurée."), unlock: watch, source: tr("Santé · longueur de foulée en course"))
        dynamic(.oscillation, tr("Oscillation verticale"), IWTheme.metricPower, "cm", 1, detail.phase(.oscillation), missing: tr("L’oscillation verticale n’a pas été mesurée."), unlock: watch, source: tr("Santé · oscillation verticale en course"))
        dynamic(.contact, tr("Temps de contact au sol"), IWTheme.metricDistance, "ms", 0, detail.phase(.contact), missing: tr("Le contact au sol n’a pas été mesuré."), unlock: watch, source: tr("Santé · contact au sol en course"))
        OverviewPanel {
            heading(tr("Totaux et équilibre"))
            if let steps = session.totalSteps ?? analysis?.strides?.totalSteps, steps > 0 {
                OverviewRow(title: session.stepCountSource == .healthKit ? tr("Pas (Santé)") : tr("Pas (estimation)"), value: number(steps, ""))
            }
            if let stride = analysis?.strides?.avgStrideLengthM {
                OverviewRow(title: tr("Foulée complète (2 pas)"), value: number(stride, "m", 2))
            }
            if let step = analysis?.strides?.avgStepLengthM, figures?[.stride].isEmpty == true {
                OverviewRow(title: tr("Pas moyen (distance ÷ pas)"), value: number(step, "m", 2))
            }
            if let ratio = detail.response?.verticalRatio { OverviewRow(title: tr("Rapport vertical"), value: number(ratio, "%", 1)) }
            caption(tr("L’équilibre gauche/droite n’est fourni par aucun capteur Apple : il n’est donc pas affiché."))
        }
        FatigueChangesPanel(changes: detail.response?.changes ?? [])
    }

    private func dynamic(_ key: SessionFigures.Curve, _ title: String, _ color: Color, _ unit: String, _ decimals: Int, _ phase: LoadPhase,
                         missing: String, unlock: String, source: String) -> some View {
        let stats = figures?[key].stats
        return curve(key, title: title, tint: color, style: .cloud, average: stats?.mean,
                     values: [(tr("Minimum"), stats.map { number($0.min, unit, decimals) }), (tr("Moyenne"), stats.map { number($0.mean, unit, decimals) }),
                              (tr("Maximum"), stats.map { number($0.max, unit, decimals) })],
                     phase: phase, missing: missing, unlock: unlock, source: source, identifier: "detail-chart-\(key.rawValue)", height: 170,
                     relief: false) { number($0, unit, decimals) }
    }

    // MARK: - Dénivelé

    @ViewBuilder private var elevation_page: some View {
        let report = analysis?.elevation
        let gain = report.flatMap { $0.positiveElevationAvailable == true ? $0.positiveElevationM : nil }
        let loss = report.flatMap { $0.negativeElevationAvailable == true ? $0.negativeElevationM : nil }
        curve(.elevation, title: tr("Profil"), tint: IWTheme.metricElevation, style: .elevation,
              values: [(tr("Dénivelé +"), gain.map { number($0, "m") }), (tr("Dénivelé −"), loss.map { number($0, "m") }), (tr("Maximum"), figures?[.elevation].stats.map { number($0.max, "m") })],
              phase: detail.phase(.route), missing: tr("Aucune altitude enregistrée pendant cette séance."), unlock: tr("enregistrer un parcours GPS en extérieur."),
              source: report.map(elevation_source), relief: false) { number($0, "m") }
        if let report {
            let total = report.uphillDistanceM + report.downhillDistanceM + report.flatDistanceM
            let rows: [(String, String?)] = [
                (tr("Altitude de départ"), report.startElevationM.map { number($0, "m") }),
                (tr("Altitude d’arrivée"), report.endElevationM.map { number($0, "m") }),
                (tr("Dénivelé net"), report.netElevationM.map { ($0 > 0 ? "+" : "") + number($0, "m") }),
                (tr("Pente moyenne"), report.meanSlope.map { number($0 * 100, "%", 1) }),
                (tr("Plus forte montée"), report.maxUphillSlope.map { number($0 * 100, "%", 1) }),
                (tr("Plus forte descente"), report.maxDownhillSlope.map { number($0 * 100, "%", 1) })
            ]
            let known = rows.compactMap { row in row.1.map { (row.0, $0) } }
            if !known.isEmpty {
                OverviewPanel {
                    heading(tr("Altitudes et pentes"))
                    ForEach(known, id: \.0) { OverviewRow(title: $0.0, value: $0.1) }
                }
            }
            if total > 0 {
                OverviewPanel {
                    heading(tr("Répartition du terrain"))
                    ShareBar(title: tr("Montée"), fraction: report.uphillDistanceM / total, detail: distance(report.uphillDistanceM), color: IWTheme.metricPace)
                    ShareBar(title: tr("Plat"), fraction: report.flatDistanceM / total, detail: distance(report.flatDistanceM), color: IWTheme.metricElevation)
                    ShareBar(title: tr("Descente"), fraction: report.downhillDistanceM / total, detail: distance(report.downhillDistanceM), color: IWTheme.metricDistance)
                }
            }
        }
        TerrainEffortPanel(terrain: detail.response?.terrain ?? [], climbs: detail.climbs)
    }

    /// Provenance du dénivelé : valeur de la source, ou calcul depuis le tracé.
    private func elevation_source(_ report: ElevationAnalyzer.Report) -> String {
        switch report.elevationSource {
        case .healthKit: tr("Dénivelé fourni par la source de l’activité ; profil et pentes tirés du tracé GPS")
        case .calculated, .unavailable: report.trace.limitations.map { tr(stored: $0) } ?? tr("Dénivelé indisponible")
        default: tr("Dénivelé estimé depuis le tracé GPS ; les variations de moins de \(Int(ElevationAnalyzer.deadbandMeters)) m sont ignorées")
        }
    }

    // MARK: - Cœur

    @ViewBuilder private var heart_page: some View {
        let stats = figures?[.heart].stats
        curve(.heart, title: tr("Fréquence cardiaque"), tint: IWTheme.metricHeartRate, style: .heart, average: session.avgHeartRate ?? stats?.mean,
              values: [(tr("Minimum"), (session.minHeartRate ?? stats?.min).map { number($0, "bpm") }), (tr("Moyenne"), (session.avgHeartRate ?? stats?.mean).map { number($0, "bpm") }),
                       (tr("Maximum"), (session.maxHeartRate ?? stats?.max).map { number($0, "bpm") })],
              phase: detail.phase(.heart), missing: tr("Aucune fréquence cardiaque pendant cette séance."), unlock: tr("porter la montre bien ajustée, ou une ceinture cardiaque."),
              source: tr("Santé · \(session.heartRateSamples.count) mesures")) { number($0, "bpm") }
        if let density = figures?.heartDensity, !density.isEmpty {
            OverviewPanel {
                heading(tr("Profil de fréquence cardiaque"))
                HeartRateDensityPlot(density: density, zones: session.heartRateZones)
            }
        }
        if let response = detail.response { HeartResponsePanel(response: response) }
        if let drift = analysis?.drift { drift_card(drift) }
        if !detail.afterEffort.isEmpty {
            OverviewPanel {
                AfterEffortPlot(samples: detail.afterEffort, end: session.endDate, last: detail.lastHeartRate)
            }
        }
        if let trimp = analysis?.trimp, trimp.totalTrimp > 0 { OverviewPanel { TrainingFocusPanel(report: trimp) } }
        if let analysis, !session.heartRateSamples.isEmpty { HeartRateZonesCard(session: session, analysis: analysis) }
        Vo2maxCard(session: session)
        if let points = figures?.energyByHeart, points.count >= 3 {
            OverviewPanel {
                heading(tr("Dépense selon la fréquence cardiaque"))
                EnergyHeartPlot(points: points)
            }
        }
    }

    private func drift_card(_ drift: HRDriftCalculator.Report) -> some View {
        OverviewPanel {
            heading(tr("Dérive cardiaque"))
            OverviewRow(title: tr("FC 1ʳᵉ moitié"), value: number(drift.firstHalfHeartRateBpm, "bpm"))
            OverviewRow(title: tr("FC 2ᵉ moitié"), value: number(drift.secondHalfHeartRateBpm, "bpm"))
            OverviewRow(title: tr("Dérive"), value: SignedPercentFormat.string(drift.heartRateDriftPercent))
            if let decoupling = drift.decouplingPercent {
                OverviewRow(title: tr("Découplage (\(drift.usedPower ? tr("puissance") : tr("vitesse"))/FC)"), value: SignedPercentFormat.string(decoupling))
            }
            if let first = drift.firstHalfSpeedKmh, let second = drift.secondHalfSpeedKmh {
                OverviewRow(title: tr("Vitesse 1ʳᵉ moitié"), value: speed(first))
                OverviewRow(title: tr("Vitesse 2ᵉ moitié"), value: speed(second))
            }
            caption(tr(stored: drift.influenceFactors))
        }
    }

    // MARK: - Énergie

    @ViewBuilder private var energy_page: some View {
        let perMinute = session.activeDuration > 0 ? session.activeEnergyKcal.map { $0 * 60 / session.activeDuration } : nil
        if let figures, figures.energyRate.count >= 2 {
            OverviewPanel {
                heading(tr("Dépense par minute"))
                CurveValues(tint: IWTheme.metricPace, values: [(tr("Moyenne"), perMinute.map { number($0, "kcal/min", 1) }), (tr("Maximum"), figures.energyPeak.map { number($0, "kcal/min", 1) })]
                    .compactMap { item in item.1.map { (item.0, $0) } })
                EnergyHistoryPlot(points: figures.energyRate, start: session.startDate, end: session.endDate, cumulative: false)
            }
            OverviewPanel {
                heading(tr("Énergie active cumulée"))
                EnergyHistoryPlot(points: figures.energyTotal, start: session.startDate, end: session.endDate, cumulative: true)
            }
        } else {
            ChartStateView(phase: detail.phase(.energy), isEmpty: true, height: 200, emptyMessage: tr("La dépense n’a pas été enregistrée au fil de la séance."),
                           unlock: tr("porter la montre pendant toute la séance."), systemImage: "flame", retry: { detail.retry(model) }) { EmptyView() }
        }
        OverviewPanel {
            heading(tr("Totaux"))
            let rows: [(String, String?)] = [
                (tr("Énergie active"), session.activeEnergyKcal.map { number($0, "kcal", 1) }), (tr("Énergie totale"), session.totalEnergyKcal.map { number($0, "kcal", 1) }),
                (tr("Énergie active par minute"), perMinute.map { number($0, "kcal/min", 1) }),
                (tr("Énergie active par kilomètre"), session.distanceMeters > 0 ? session.activeEnergyKcal.map { number($0 * 1000 / session.distanceMeters, "kcal/km", 1) } : nil)
            ]
            let known = rows.compactMap { row in row.1.map { (row.0, $0) } }
            if known.isEmpty { caption(tr("Santé n’a enregistré aucune dépense pour cette séance.")) }
            ForEach(known, id: \.0) { OverviewRow(title: $0.0, value: $0.1) }
            caption(tr("Estimation de Santé. L’énergie totale ajoute à l’énergie active celle que le corps dépense au repos."))
        }
        if let points = figures?.energyByHeart, points.count >= 3 {
            OverviewPanel {
                heading(tr("Dépense selon la fréquence cardiaque"))
                EnergyHeartPlot(points: points)
            }
        }
    }

    // MARK: - Charge

    @ViewBuilder private var load_page: some View {
        analysis_block(rows: 4) { analysis in
            if let trimp = analysis.trimp {
                OverviewPanel {
                    heading(tr("Charge cardiaque (TRIMP)"))
                    OverviewRow(title: tr("Total"), value: number(trimp.totalTrimp, ""))
                    if let value = trimp.trimpPerKm { OverviewRow(title: tr("Par kilomètre"), value: number(value, "", 1), guide: .load) }
                    if let value = trimp.trimpPerMinute { OverviewRow(title: tr("Par minute"), value: number(value, "", 2), guide: .load) }
                    caption(tr("Méthode de Banister : la durée est pondérée par la part de la réserve cardiaque utilisée. Estimation sportive, sans valeur médicale."))
                }
                if trimp.totalTrimp > 0 { OverviewPanel { TrainingFocusPanel(report: trimp) } }
                SessionLoadHistory(session: session, current: trimp)
            } else {
                UnavailableNote(message: tr("La charge ne peut pas être calculée : la fréquence cardiaque manque ou ne couvre pas assez la séance."),
                                systemImage: "heart.slash", unlock: tr("porter la montre bien ajustée pendant toute la séance."))
            }
        }
    }

    // MARK: - Nuits et qualité

    @ViewBuilder private var night_page: some View {
        if detail.recovery == nil, detail.phase(.nights).isLoading {
            OverviewPanel { RowsSkeleton(rows: 6, label: tr("Lecture de la nuit en cours")) }
        } else {
            let isNext = showsNextNight ?? (route == .nextNight)
            Picker(tr("Nuit"), selection: Binding(get: { isNext }, set: { showsNextNight = $0 })) {
                Text(tr("Nuit précédente")).tag(false)
                Text(tr("Nuit suivante")).tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("night-picker")
            SleepNightCard(title: isNext ? tr("Nuit suivante") : tr("Nuit précédente"), systemImage: isNext ? "moon.zzz" : "bed.double",
                           detail: isNext ? detail.recovery?.nightDetail : detail.recovery?.previousNightDetail,
                           isWindowClosed: !isNext || RecoveryService.is_window_closed(sessionEnd: session.endDate, now: Date()),
                           noEpisodeMessage: isNext ? tr("Aucun sommeil enregistré la nuit suivant cette séance.") : tr("Aucun sommeil enregistré la nuit précédant cette séance."),
                           recoveryReport: isNext ? detail.recovery : nil) { detail.refresh_nights(model) }
                .id(isNext)
        }
    }

    @ViewBuilder private var quality_page: some View {
        if let figures, !figures.accuracyDensity.isEmpty {
            OverviewPanel {
                heading(tr("Signal GPS"))
                AccuracyPlot(figures: figures)
            }
        }
        analysis_block(rows: 8) { TechnicalSection(session: session, analysis: $0, versions: model.versions.known[session.id]) }
    }
}

/// Deux à trois valeurs repères au-dessus d'une courbe.
struct CurveValues: View {
    let tint: Color
    let values: [(String, String)]

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(values, id: \.0) { item in
                VStack(spacing: 2) {
                    Text(item.1).font(.headline.monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.65)
                    Text(item.0).font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Courbe d'une métrique avec ses repères, quel que soit l'état de sa lecture.
struct MetricCurveCard: View {
    let title: String
    let curve: SessionFigures.Curve
    let figures: SessionFigures?
    let tint: Color
    let style: HealthFitPlotStyle
    let average: Double?
    let values: [(String, String)]
    let phase: LoadPhase
    let missing: String
    let unlock: String
    let source: String?
    let identifier: String
    let height: CGFloat
    let showsRelief: Bool
    let unitSystem: UnitSystem
    let retry: () -> Void
    let format: (Double) -> String
    @State private var chosen: MetricChartAxis?

    var body: some View {
        let plot = figures?[curve]
        OverviewPanel {
            HStack {
                HStack(spacing: 0) {
                    Text(title).font(.headline).foregroundStyle(IWTheme.textPrimary).accessibilityAddTraits(.isHeader)
                    GuideDot(title: title)
                }
                Spacer()
                if let plot, !plot.isEmpty {
                    PlotAxisMenu(axis: axis(plot), hasDistance: !plot.distance.isEmpty) { chosen = $0 }
                }
            }
            if let figures, let plot, !plot.isEmpty {
                CurveValues(tint: tint, values: values)
                let axis = axis(plot)
                MetricPlot(name: title, plot: plot, axis: axis, total: figures.total(axis), style: style, tint: tint, average: average,
                           relief: showsRelief ? figures.relief : [], unitSystem: unitSystem, format: format, identifier: identifier, height: height)
                if let source { ProvenanceLine(text: source) }
            } else {
                ChartStateView(phase: phase, isEmpty: true, height: height, emptyMessage: missing, unlock: unlock, retry: retry) { EmptyView() }
            }
        }
    }

    private func axis(_ plot: SessionFigures.Plot) -> MetricChartAxis {
        let wanted = chosen ?? figures?.axis ?? .time
        return plot.segments(wanted).isEmpty ? .time : wanted
    }
}

/// Intensité de la séance replacée parmi celles qui la précèdent.
private struct SessionLoadHistory: View {
    let session: RunningSession
    let current: TrimpCalculator.Report
    @Environment(PhoneAppModel.self) private var model
    @State private var period = Period.month
    @State private var selection: Date?

    private enum Period: String, CaseIterable, Identifiable {
        case month = "30 j", season = "90 j", half = "6 mois", year = "1 an"
        var id: String { rawValue }
        var days: Int {
            switch self {
            case .month: 30
            case .season: 90
            case .half: 180
            case .year: 365
            }
        }
    }

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let rate: Double
        let total: Double
        let minutes: Double
    }

    private var isRun: Bool { SessionDigest.is_run(session.activityTypeName) }

    /// Les empreintes suffisent : aucune séance n'est relue pour tracer l'historique.
    private var points: [Point] {
        let start = session.startDate.addingTimeInterval(-Double(period.days) * 86_400)
        var result = model.digests.digests.filter {
            $0.id != session.id && $0.start >= start && $0.start < session.startDate && $0.activeSeconds > 0
                && (isRun ? $0.isRun : $0.activity == session.activityTypeName)
        }.compactMap { item in
            item.trimp(model.settings).map { Point(id: item.id, date: item.start, rate: $0 * 60 / item.activeSeconds, total: $0, minutes: item.activeSeconds / 60) }
        }
        if let rate = current.trimpPerMinute {
            result.append(Point(id: session.id, date: session.startDate, rate: rate, total: current.totalTrimp, minutes: session.activeDuration / 60))
        }
        return result.sorted { $0.date < $1.date }
    }

    var body: some View {
        let points = self.points
        let others = points.filter { $0.id != session.id }
        let chosen = selection.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
        OverviewPanel {
            HStack(spacing: 0) {
                Text(tr("Intensité par rapport aux séances précédentes")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                GuideDot(title: tr("Charge"))
            }
            Picker(tr("Période"), selection: $period) { ForEach(Period.allCases) { Text(tr(stored: $0.rawValue)).tag($0) } }
                .pickerStyle(.segmented)
                .onChange(of: period) { selection = nil }
            ChartStateView(phase: model.digests.isWorking || model.digests.phase.isLoading ? .loading : .ready, isEmpty: others.isEmpty, height: 210,
                           emptyMessage: tr("Aucune autre séance du même sport avec une fréquence cardiaque suffisante sur cette période."),
                           unlock: tr("choisir une période plus longue.")) {
                Chart {
                    ForEach(points) { point in
                        PointMark(x: .value(tr("Date"), point.date), y: .value("TRIMP/min", point.rate))
                            .foregroundStyle(point.id == session.id ? IWTheme.accent : IWTheme.metricPace.opacity(0.6))
                            .symbolSize(max(24, min(170, point.minutes * 1.6)))
                    }
                    if let chosen { RuleMark(x: .value(tr("Sélection"), chosen.date)).foregroundStyle(IWTheme.textSecondary) }
                }
                .chartXScale(domain: session.startDate.addingTimeInterval(-Double(period.days) * 86_400)...session.startDate.addingTimeInterval(Double(period.days) * 1_730))
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.locale(.app).day().month(.abbreviated)) } }
                .chartYAxisLabel("TRIMP/min")
                .inspectChart($selection)
                .frame(height: 210)
                .accessibilityLabel(tr("Intensité des séances sur la période"))
                ChartSelectionReadout(value: chosen.map {
                    "\($0.date.text(date: .abbreviated, time: .omitted)) · \(Formatters.number_string($0.rate, decimals: 2)) TRIMP/min · \(Formatters.duration_string(seconds: $0.minutes * 60))"
                }, tint: IWTheme.accent)
                if others.count >= 5, let rate = current.trimpPerMinute {
                    let easier = Double(others.filter { $0.rate < rate }.count) / Double(others.count) * 100
                    Text(tr(grouped: "Plus intense que \(Formatters.number_string(easier, decimals: 0)) % de tes \(others.count) séances comparables sur la période."))
                        .font(.footnote).foregroundStyle(IWTheme.textPrimary)
                }
                Text(tr("La taille des points représente la durée. En bleu, cette séance."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }
}

struct WorkoutTimeDetail: View {
    let session: RunningSession

    private var pauses: [PauseInterval] {
        session.pauses.compactMap { pause in
            let start = max(session.startDate, pause.start), end = min(session.endDate, pause.end)
            return end > start ? PauseInterval(start: start, end: end) : nil
        }.sorted { $0.start < $1.start }
    }

    private func clock(_ date: Date) -> String { date.text(date: .omitted, time: .standard) }

    var body: some View {
        let elapsed = session.endDate.timeIntervalSince(session.startDate)
        OverviewPanel {
            Text(tr("Temps")).font(.headline).foregroundStyle(IWTheme.textPrimary)
            OverviewRow(title: tr("Départ"), value: clock(session.startDate))
            OverviewRow(title: tr("Arrivée"), value: clock(session.endDate))
            OverviewRow(title: tr("Temps actif"), value: Formatters.duration_string(seconds: session.activeDuration))
            OverviewRow(title: tr("Temps écoulé, pauses incluses"), value: Formatters.duration_string(seconds: elapsed))
            if elapsed > 0 {
                ShareBar(title: tr("Part du temps actif"), fraction: min(1, session.activeDuration / elapsed), detail: nil, color: IWTheme.metricElevation)
            }
        }
        if pauses.isEmpty {
            Text(tr("Aucune pause enregistrée.")).font(.footnote).foregroundStyle(IWTheme.textSecondary).padding(.horizontal, 4)
        } else {
            OverviewPanel {
                Text(pauses.count == 1 ? tr("1 pause") : tr("\(pauses.count) pauses")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                ForEach(Array(pauses.enumerated()), id: \.offset) { index, pause in
                    if index > 0 { Divider() }
                    OverviewRow(title: "\(clock(pause.start)) → \(clock(pause.end))",
                                value: Formatters.duration_string(seconds: pause.end.timeIntervalSince(pause.start)))
                }
            }
        }
    }
}
