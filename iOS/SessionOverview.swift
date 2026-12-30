import Charts
import SwiftUI
import iWorkoutShared

/// Vue d'ensemble d'une séance. Chaque bloc suit l'état de ses propres mesures : silhouette
/// pendant la lecture, contenu dès qu'il existe, message si la lecture a échoué. Ce qui n'a
/// pas été mesuré est regroupé en fin de page, avec ce qui permettrait de l'obtenir.
struct SessionOverview: View {
    @Environment(PhoneAppModel.self) private var model
    let detail: SessionDetailModel
    let unitSystem: UnitSystem
    @Binding var trackColorMode: TrackColorMode
    let retry: () -> Void
    let open: (SessionMetricRoute) -> Void
    @Environment(\.isPrinted) private var isPrinted

    private var session: RunningSession { detail.session }
    private var figures: SessionFigures? { detail.figures }
    private var analysis: SessionAnalysis? { detail.analysis }

    @AppStorage("sessionLayout") private var sportLayout = SessionLayout()
    @AppStorage("strengthLayout") private var strengthLayout = SessionLayout(strength: true)
    @State private var editsLayout = false
    /// Cartes déjà construites sous l'en-tête, la première dès l'ouverture. Ils sont préparés un par un après l'ouverture : construits
    /// pendant le défilement, les graphiques faisaient sauter des images.
    @State private var built = 1

    /// Cartes utiles à ce sport, dans l'ordre choisi.
    private var cards: [SessionCard] { layout.visible.filter { $0.suits(strength: session.isStrength) } }
    private var layout: SessionLayout { session.isStrength ? strengthLayout : sportLayout }

    var body: some View {
        let cards = self.cards
        VStack(alignment: .leading, spacing: 14) {
            header
            if let failure = detail.phase(.measures).failure {
                LoadFailureNote(message: failure, retry: retry)
            }
            let headings = headings
            ForEach(isPrinted ? cards : Array(cards.prefix(built))) { card in
                if let title = headings[card] { heading(title) }
                block(card)
            }
            if !isPrinted, built >= cards.count {
                Button { editsLayout = true } label: {
                    Label(tr("Personnaliser cette page"), systemImage: "rectangle.3.group").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                }
                .accessibilityIdentifier("session-layout")
            }
        }
        .sheet(isPresented: $editsLayout) { SessionLayoutEditor(layout: session.isStrength ? $strengthLayout : $sportLayout) }
        .task(id: detail.phase(.measures).isLoading) {
            guard !isPrinted, !detail.phase(.measures).isLoading else { return }
            // L'ouverture de la page se termine d'abord.
            try? await Task.sleep(for: .milliseconds(300))
            while built < SessionCard.allCases.count, !Task.isCancelled {
                built += 1
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    /// Chaque titre de rubrique précède la première de ses cartes qui a quelque chose à montrer. Dans un
    /// ordre personnel, les cartes d'une rubrique peuvent être séparées : leur propre titre suffit.
    private var headings: [SessionCard: String] {
        guard layout.isOriginalOrder else { return [:] }
        var seen: Set<SessionCard.Section> = [], result: [SessionCard: String] = [:]
        for card in cards {
            guard let section = card.section, !seen.contains(section), has_content(card) else { continue }
            seen.insert(section)
            result[card] = switch section {
            case .strength: tr("Musculation")
            case .progress: tr("Progression")
            case .effort: session.distanceMeters > 0 ? tr("Allure et parcours") : tr("Effort")
            case .heart: tr("Cœur")
            case .load: tr("Charge et énergie")
            case .conditions: cards.contains(.weather) || cards.contains(.air) ? tr("Conditions et récupération") : tr("Récupération")
            case .about: tr("À propos de la séance")
            }
        }
        return result
    }

    private func has_content(_ card: SessionCard) -> Bool {
        switch card {
        case .muscles: true
        case .strengthFlow, .strengthEffort, .strengthSets, .strengthProgress, .strengthWeek: model.strength.log(session) != nil
        case .splits, .pace, .speed: session.distanceMeters > 0
        case .power: session.avgPower != nil || figures?[.power].stats != nil
        case .dynamics: session.avgCadence != nil || (session.totalSteps ?? 0) > 0
        case .elevation: ascent(positive: true) != nil || ascent(positive: false) != nil || analysis?.elevation?.maxElevationM != nil
        case .profile: false
        case .media: !session.mediaEvents.isEmpty
        case .heart: session.avgHeartRate != nil || session.maxHeartRate != nil || detail.phase(.heart).isLoading
        case .heartProfile: figures?.heartDensity.isEmpty == false
        case .recovery: !detail.afterEffort.isEmpty
        case .zones: session.zoneSeconds.values.contains { $0 > 0 }
        case .energy: (session.activeEnergyKcal ?? 0) > 0
        case .load, .focus: (analysis?.trimp?.totalTrimp ?? 0) > 0
        case .weather: !session.weather.isEmpty || (detail.phase(.weather).isLoading && detail.geometry != nil)
        case .air: detail.air?.hasData == true || (detail.phase(.air).isLoading && detail.geometry != nil)
        case .sleep: detail.recovery?.previousNightDetail != nil || detail.recovery?.nightDetail != nil || detail.phase(.nights).isLoading
        case .signal: figures?.accuracyDensity.isEmpty == false
        case .map, .context, .time, .gear, .source, .memories: true
        }
    }

    @ViewBuilder private func block(_ card: SessionCard) -> some View {
        switch card {
        case .muscles, .strengthFlow, .strengthEffort, .strengthSets, .strengthProgress, .strengthWeek: StrengthSessionCards(card: card, detail: detail)
        case .map: map_and_curves
        case .context: SessionContextCard(detail: detail)
        case .splits: if session.distanceMeters > 0 { splits }
        case .time: time_measures
        case .pace: if session.distanceMeters > 0 { pace_measures }
        case .speed: if session.distanceMeters > 0 { speed_measures }
        case .power: power_measures
        case .dynamics: dynamics_measures
        case .elevation: elevation_measures
        case .profile: effort_profile
        case .media: if !session.mediaEvents.isEmpty { SessionMediaPanel(session: session) }
        case .heart: heart
        case .heartProfile: heart_profile
        case .recovery:
            if !detail.afterEffort.isEmpty {
                OverviewPanel { AfterEffortPlot(samples: detail.afterEffort, end: session.endDate, last: detail.lastHeartRate) }
            }
        case .zones: zones
        case .energy: energy
        case .load: load
        case .focus:
            if let trimp = analysis?.trimp, trimp.totalTrimp > 0 { OverviewPanel { TrainingFocusPanel(report: trimp) } }
        case .weather: weather
        case .air: air
        case .sleep: sleep
        case .gear: SessionGearCard(session: session)
        case .signal: signal
        case .source: origin
        case .memories: SessionMemories(session: session)
        }
    }

    @ViewBuilder private var heart_profile: some View {
        if let density = figures?.heartDensity, !density.isEmpty {
            OverviewPanel {
                HStack(spacing: 0) {
                    Text(tr("Profil de fréquence cardiaque")).font(.subheadline.weight(.semibold))
                    GuideDot(title: tr("Profil de fréquence cardiaque"))
                }
                HeartRateDensityPlot(density: density, zones: session.heartRateZones)
            }
        }
    }

    /// En-tête qui ouvre une page, avec le point info à côté du nom et le chevron au bout.
    private func linked_heading(_ title: String, icon: String, color: Color, route: SessionMetricRoute, identifier: String) -> some View {
        HStack(spacing: 4) {
            Button { open(route) } label: { Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
                .layoutPriority(1)
            GuideDot(title: title)
            Button { open(route) } label: {
                HStack { Spacer(minLength: 0); DisclosureChevron() }.frame(minHeight: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - En-tête

    private var header: some View {
        let zone = session.avgHeartRate.flatMap { bpm in session.heartRateZones.zones.first { bpm <= $0.upperBoundBpm } }
        let name = session.name.flatMap { $0.hasPrefix("Importée depuis") ? nil : $0 }
        return VStack(alignment: .leading, spacing: 10) {
            Text(session.startDate.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide).year().hour().minute()))
                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            // Sans nom ni lieu, la barre de navigation porte déjà le sport.
            if let title = name ?? detail.place {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            }
            if name != nil, let place = detail.place {
                Text(place).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .topLeading)], alignment: .leading, spacing: 12) {
                ForEach(totals, id: \.title) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        RisingNumber(value: item.value, format: item.format).font(.title3.weight(.medium).monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        HStack(spacing: 0) {
                            Text(item.title).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            GuideDot(title: item.title, value: item.format(item.value))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            let badges = badges(zone: zone)
            if !badges.isEmpty {
                FlowLayout(spacing: 6) { badge_row(badges) }
            }
            if let weather = session.weather.last {
                Button { open(.weather) } label: {
                    HStack(spacing: 5) {
                        WeatherGlyph(symbol: weather.displaySymbol).font(.footnote)
                        Text(([weather.condition?.label, "\(Formatters.number_string(weather.temperatureCelsius, decimals: 0)) °C",
                               weather.humidity.map { tr("\(Formatters.number_string($0 * 100, decimals: 0)) % d’humidité") }]).compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(IWTheme.textPrimary)
                    }
                    .frame(minHeight: 32)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("overview-weather")
            }
            if let headline = detail.air?.headline {
                Label(headline, systemImage: "allergens").font(.footnote).foregroundStyle(IWTheme.textPrimary)
                    .accessibilityIdentifier("overview-air")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-summary")
    }

    /// Totaux portés par le résumé : affichés avant toute lecture de mesures.
    private var totals: [(title: String, value: Double, format: (Double) -> String)] {
        let units = unitSystem
        var result: [(title: String, value: Double, format: (Double) -> String)] = []
        if session.distanceMeters > 0 {
            result.append((tr("Distance"), session.distanceMeters, { Formatters.distance_string(meters: $0, unitSystem: units) }))
        }
        result.append((tr("Temps actif"), session.activeDuration, { Formatters.duration_string(seconds: $0) }))
        if session.distanceMeters > 0, let pace = session.avgPaceSecPerKm {
            result.append((tr("Allure moyenne"), pace, { Formatters.pace_string(sec_per_km: $0, unitSystem: units) }))
        }
        if session.isStrength, let log = model.strength.log(session) {
            let report = StrengthReport(log)
            if report.sets > 0 { result.append((tr("Séries"), Double(report.sets), { Formatters.number_string($0, decimals: 0) })) }
            if report.reps > 0 { result.append((tr("Répétitions"), Double(report.reps), { Formatters.number_string($0, decimals: 0) })) }
            if let volume = report.volume { result.append((tr("Poids soulevé"), volume, { StrengthText.volume($0) })) }
        }
        if let energy = session.activeEnergyKcal, energy > 0 {
            result.append((tr("Énergie active"), energy, { Formatters.number_string($0, decimals: 0) + " kcal" }))
        }
        return result
    }

    private typealias Badge = (String, String, Color, MetricGuide?)

    private func badges(zone: HeartRateZone?) -> [Badge] {
        var result: [Badge] = []
        if let zone { result.append(("Z\(zone.index) · \(zone.title)", "heart.fill", IWTheme.metricHeartRate, .zones)) }
        if let vo2 = session.vo2maxAtDate?.valueMlPerKgMin {
            result.append(("VO₂ \(Formatters.number_string(vo2, decimals: 1))", "lungs.fill", .teal, .appleVO2))
        }
        if let variability = detail.variability {
            result.append((tr("VFC \(Formatters.number_string(variability, decimals: 0)) ms"), "waveform.path.ecg", IWTheme.metricPower, .variability))
        }
        if let intent = session.intent { result.append((intent.label, "target", IWTheme.accent, nil)) }
        if session.isInterrupted { result.append((tr("Séance récupérée"), "exclamationmark.triangle", IWTheme.metricPace, nil)) }
        return result
    }

    private func badge_row(_ badges: [Badge]) -> some View {
        ForEach(badges, id: \.0) { badge in
            GuidedArea(title: badge.0, value: badge.0, guide: badge.3) {
                Label { Text(badge.0).foregroundStyle(IWTheme.textPrimary) } icon: { Image(systemName: badge.1).foregroundStyle(badge.2) }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 4.5)
                    .background(badge.2.opacity(0.14), in: Capsule())
            }
            .environment(\.variabilityReading, detail.variability.map { VariabilityReading(value: $0, date: session.startDate, isNight: detail.variabilityIsNight) })
        }
    }

    // MARK: - Parcours et courbes

    private var map_and_curves: some View {
        VStack(spacing: 10) {
            if let geometry = detail.geometry {
                RoutePreview(geometry: geometry, splits: analysis?.kilometerSplits ?? [], colorMode: $trackColorMode,
                             windFromDegrees: session.weather.sorted { $0.observedAt < $1.observedAt }.compactMap(\.windFromDegrees).first, compact: true)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            } else if detail.phase(.route).isLoading, session.distanceMeters > 0, !is_indoor {
                ChartSkeleton(height: RoutePreview.mapHeight, label: tr("Lecture du parcours en cours"))
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            } else if let failure = detail.phase(.route).failure, detail.phase(.measures).failure == nil {
                LoadFailureNote(message: failure, retry: retry).padding(12)
            }
            CurveCarousel(detail: detail, unitSystem: unitSystem, open: open)
        }
        .padding(.vertical, 4)
        .iw_card(IWTheme.panelCornerRadius)
    }

    private var is_indoor: Bool { session.locationTypeName.lowercased().contains("intérieur") }

    @ViewBuilder private var effort_profile: some View {
        let ascent = analysis?.elevation.flatMap { $0.positiveElevationAvailable == true ? $0.positiveElevationM : nil }
        let axes = EffortRadarPlot.axes(values: [
            session.distanceMeters > 0 ? session.avgSpeedKmh : nil, session.avgPower, session.avgHeartRate, ascent,
            session.distanceMeters > 0 ? session.distanceMeters / 1000 : nil, session.activeDuration / 60
        ], typical: detail.typical, unitSystem: unitSystem)
        // La comparaison n'a de sens qu'avec un passé comparable et au moins trois axes mesurés.
        if axes.count >= 3 {
            OverviewPanel {
                HStack(spacing: 0) {
                    Text(tr("Profil de l’effort")).font(.subheadline.weight(.semibold))
                    GuideDot(title: tr("Profil de l’effort"))
                }
                EffortRadarPlot(axes: axes)
                Text(tr(grouped: "En pointillés : la moyenne de tes \(detail.typicalCount) séances du même sport sur les six mois précédents."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    // MARK: - Mesures

    @ViewBuilder private var time_measures: some View {
        group(tr("Temps"), icon: "clock", color: IWTheme.accent, route: .time, rows: [
            (tr("Départ"), session.startDate.text(date: .omitted, time: .shortened)),
            (tr("Arrivée"), session.endDate.text(date: .omitted, time: .shortened)),
            (tr("Temps actif"), Formatters.duration_string(seconds: session.activeDuration)),
            (tr("Temps total"), has_pauses ? Formatters.duration_string(seconds: session.totalDuration) : nil),
            (tr("Pauses"), has_pauses ? Formatters.duration_string(seconds: session.totalDuration - session.activeDuration) : nil)
        ])
    }

    @ViewBuilder private var pace_measures: some View {
        group(tr("Allure"), icon: "gauge.with.dots.needle.50percent", color: IWTheme.metricPace, route: .pace, rows: [
            (tr("Allure moyenne"), session.avgPaceSecPerKm.map { Formatters.pace_string(sec_per_km: $0, unitSystem: unitSystem) }),
            (tr("Meilleure allure mesurée"), figures?.data.paceStats.map { Formatters.pace_string(sec_per_km: $0.min, unitSystem: unitSystem) })
        ])
    }

    @ViewBuilder private var speed_measures: some View {
        let speed = figures?[.speed].stats
        group(tr("Vitesse"), icon: "speedometer", color: IWTheme.metricPace, route: .speed, rows: [
            (tr("Vitesse moyenne"), speed_text(session.avgSpeedKmh ?? speed?.mean)),
            (tr("Vitesse maximale"), speed_text(speed?.max ?? session.maxSpeedKmh))
        ])
    }

    /// Sans pause, le temps total répète le temps actif.
    private var has_pauses: Bool { session.totalDuration - session.activeDuration > 1 }

    @ViewBuilder private var power_measures: some View {
        group(tr("Puissance"), icon: "bolt.fill", color: IWTheme.metricPower, route: .power, phase: detail.phase(.power), rows: [
            (tr("Puissance moyenne"), number(session.avgPower ?? figures?[.power].stats?.mean, "W")),
            (tr("Puissance maximale"), number(session.maxPower ?? figures?[.power].stats?.max, "W")),
            (tr("Meilleure moyenne sur 20 min"), number(figures?.powerEfforts.first { $0.seconds == 1_200 }?.watts, "W"))
        ])
    }

    @ViewBuilder private var dynamics_measures: some View {
        let stride = figures?[.stride].stats, contact = figures?[.contact].stats, oscillation = figures?[.oscillation].stats
        group(tr("Dynamique de course"), icon: "figure.run", color: IWTheme.metricCadence, route: .dynamics,
              phase: detail.phase(.steps, .stride, .contact, .oscillation), rows: [
            (tr("Cadence moyenne"), number(session.avgCadence, tr("pas/min"))),
            (tr("Cadence maximale"), number(session.maxCadence ?? figures?[.cadence].stats?.max, tr("pas/min"))),
            (tr("Pas"), number(session.totalSteps, "")),
            (tr("Longueur de pas"), number(stride?.mean, "cm")),
            (tr("Oscillation verticale"), number(oscillation?.mean, "cm", 1)),
            (tr("Contact au sol"), number(contact?.mean, "ms")),
            (tr("Temps de vol estimé"), number(flight_time, "ms")),
            (tr("Rapport vertical estimé"), number(vertical_ratio, "%", 1))
        ])
    }

    @ViewBuilder private var elevation_measures: some View {
        group(tr("Dénivelé"), icon: "mountain.2", color: IWTheme.metricElevation, route: .elevation,
              phase: detail.phase(.route), rows: [
            (tr("Dénivelé positif"), number(ascent(positive: true), "m")),
            (tr("Dénivelé négatif"), number(ascent(positive: false), "m")),
            (tr("Altitude minimale"), number(analysis?.elevation?.minElevationM, "m")),
            (tr("Altitude maximale"), number(analysis?.elevation?.maxElevationM, "m")),
            (tr("Équivalent plat (km-effort)"), ascent(positive: true) == nil ? nil : figures?.effortMeters.map { Formatters.distance_string(meters: $0, unitSystem: unitSystem) })
        ])
    }

    private var splits: some View {
        OverviewPanel {
            linked_heading(tr("Splits de 1 km"), icon: "chart.bar.xaxis", color: IWTheme.metricPace, route: .splits, identifier: "overview-card-splits")
            if let analysis {
                SplitsPlot(splits: analysis.kilometerSplits, unitSystem: unitSystem)
            } else if detail.phase(.measures).failure == nil {
                ChartSkeleton(height: 165, label: tr("Calcul des splits en cours"))
            }
        }
    }

    // MARK: - Physiologie

    @ViewBuilder private var heart: some View {
        group(tr("Fréquence cardiaque"), icon: "heart.fill", color: IWTheme.metricHeartRate, route: .heart, phase: detail.phase(.heart), rows: [
            (tr("FC minimale"), number(session.minHeartRate ?? figures?.data.heartRateStats?.min, "bpm")),
            (tr("FC moyenne"), number(session.avgHeartRate, "bpm")),
            (tr("FC maximale"), number(session.maxHeartRate, "bpm")),
            (tr("Dérive cardiaque"), analysis?.drift.map { SignedPercentFormat.string($0.heartRateDriftPercent) }),
            (tr("VO₂max (Santé)"), number(session.vo2maxAtDate?.valueMlPerKgMin, "mL/(kg·min)", 1))
        ])
    }

    @ViewBuilder private var energy: some View {
        group(tr("Énergie"), icon: "flame.fill", color: IWTheme.metricPace, route: .energy, phase: detail.phase(.energy), rows: [
            (tr("Énergie active"), number(session.activeEnergyKcal, "kcal")),
            (tr("Énergie totale"), number(session.totalEnergyKcal, "kcal")),
            (tr("Par kilomètre"), session.distanceMeters > 0 ? number(session.activeEnergyKcal.map { $0 * 1000 / session.distanceMeters }, "kcal/km", 1) : nil),
            (tr("Par minute"), session.activeDuration > 0 ? number(session.activeEnergyKcal.map { $0 * 60 / session.activeDuration }, "kcal/min", 1) : nil)
        ])
    }

    @ViewBuilder private var load: some View {
        if let trimp = analysis?.trimp {
            group(tr("Charge d’entraînement"), icon: "chart.bar.xaxis", color: IWTheme.metricHeartRate, route: .load, rows: [
                ("TRIMP", number(trimp.totalTrimp, "")),
                ("TRIMP / km", number(trimp.trimpPerKm, "", 1)),
                ("TRIMP / min", number(trimp.trimpPerMinute, "", 2))
            ])
        }
    }

    @ViewBuilder private var zones: some View {
        if session.zoneSeconds.values.contains(where: { $0 > 0 }) {
            OverviewPanel {
                linked_heading(tr("Zones de fréquence cardiaque"), icon: "heart.circle", color: IWTheme.metricHeartRate, route: .zones, identifier: "overview-card-zones")
                ZoneRing(zoneSeconds: session.zoneSeconds, zones: session.heartRateZones.zones)
            }
        }
    }

    // MARK: - Environnement et récupération

    @ViewBuilder private var weather: some View {
        if let weather = session.weather.last {
            OverviewPanel {
                Button { open(.weather) } label: {
                    HStack {
                        Label(tr("Météo"), systemImage: "cloud.sun").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("overview-card-meteo")
                WeatherSummary(weather: weather, exposure: detail.windExposure)
            }
        } else if detail.phase(.weather).isLoading, detail.geometry != nil {
            OverviewPanel {
                Label(tr("Météo"), systemImage: "cloud.sun").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 3, label: tr("Recherche de la météo de la séance"))
            }
        }
    }

    @ViewBuilder private var air: some View {
        if let air = detail.air, air.hasData {
            AirPanel(air: air)
        } else if detail.phase(.air).isLoading, detail.geometry != nil {
            OverviewPanel {
                Label(tr("Air et pollens"), systemImage: "allergens").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 3, label: tr("Recherche de la qualité de l’air et des pollens"))
            }
        }
    }

    @ViewBuilder private var signal: some View {
        if let figures, !figures.accuracyDensity.isEmpty {
            OverviewPanel {
                linked_heading(tr("Signal GPS"), icon: "location", color: IWTheme.metricDistance, route: .quality, identifier: "overview-card-qualite")
                AccuracyPlot(figures: figures)
            }
        }
    }

    @ViewBuilder private var origin: some View {
        OverviewPanel {
            OverviewRow(title: tr("Source"), value: source)
            if let provenance { OverviewRow(title: tr("Provenance"), value: provenance) }
            if let version = versions?.watch ?? session.deviceInfo?.watchOSVersion { OverviewRow(title: tr("Système de la montre"), value: "watchOS \(version)") }
            if let version = versions?.phone { OverviewRow(title: tr("Système de l’iPhone"), value: "iOS \(version)") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-source")
        if detail.isComplete, !isPrinted { MissingMeasures(detail: detail) }
    }

    /// Versions au jour de la séance, enregistrées une fois pour toutes.
    private var versions: SystemVersions? { model.versions.known[session.id] }

    /// Appareil qui a enregistré la séance.
    private var source: String {
        if let merge = model.merges.item(session.id) { return tr("Fusion de \(merge.count) activités") }
        if let model = versions?.watchModel { return SystemVersions.watchName(model) }
        switch session.sourceDevice {
        case "watch": return "Apple Watch"
        case "phone": return "iPhone"
        case HealthWorkoutImporter.sourceDevice: return importedName.map { $0.localizedCaseInsensitiveContains("apple watch") ? "Apple Watch" : $0 } ?? tr("Santé")
        default: return session.sourceDevice
        }
    }

    /// App d'où vient la séance.
    private var provenance: String? {
        guard model.merges.item(session.id) == nil else { return nil }
        switch session.sourceDevice {
        case "watch", "phone": return "iWorkout"
        case HealthWorkoutImporter.sourceDevice:
            // Une autre app garde son nom ; celui de la montre n'apprend rien de plus.
            guard let name = importedName, versions?.watchModel != nil, !name.localizedCaseInsensitiveContains("apple watch") else { return tr("Application Santé") }
            return tr("Application Santé · \(name)")
        default: return nil
        }
    }

    /// Nom de la source donné par Santé. Il contient parfois une espace insécable.
    private var importedName: String? {
        let prefix = "Importée depuis "
        return session.name.flatMap { $0.hasPrefix(prefix) ? $0.dropFirst(prefix.count).replacingOccurrences(of: "\u{a0}", with: " ") : nil }
    }

    @ViewBuilder private var sleep: some View {
        let previous = detail.recovery?.previousNightDetail, next = detail.recovery?.nightDetail
        if previous != nil || next != nil {
            OverviewPanel {
                Button { open(previous == nil ? .nextNight : .previousNight) } label: {
                    HStack {
                        Label(tr("Sommeil"), systemImage: "bed.double").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Détail du sommeil"))
                .accessibilityIdentifier("overview-card-sommeil")
                if let previous { NightSummary(detail: previous) } else {
                    Text(tr("Aucun sommeil enregistré la nuit précédente.")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                }
            }
        } else if detail.phase(.nights).isLoading, detail.phase(.measures).failure == nil {
            OverviewPanel {
                Label(tr("Sommeil"), systemImage: "bed.double")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 4, label: tr("Lecture des nuits en cours"))
            }
        }
    }

    // MARK: - Groupes de valeurs

    /// Une ligne sans valeur n'est pas affichée, un groupe sans ligne non plus.
    @ViewBuilder private func group(_ title: String, icon: String, color: Color, route: SessionMetricRoute? = nil,
                                    phase: LoadPhase = .ready, rows: [(String, String?)]) -> some View {
        let known = rows.compactMap { row in row.1.map { (row.0, $0) } }
        if !known.isEmpty {
            OverviewPanel {
                if let route {
                    // L'en-tête est le bouton : dans un seul grand bouton, les points info des lignes seraient hors d'atteinte pour VoiceOver.
                    Button { open(route) } label: { group_title(title, icon: icon, color: color, chevron: true) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("overview-\(route.rawValue)")
                } else { group_title(title, icon: icon, color: color, chevron: false) }
                ForEach(known, id: \.0) { row in OverviewRow(title: row.0, value: row.1) }
            }
            .contentShape(Rectangle())
            .onTapGesture { if let route { open(route) } }
        } else if phase.isLoading {
            OverviewPanel {
                Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                RowsSkeleton(rows: min(3, rows.count), label: tr("\(title) : lecture en cours"))
            }
        } else if let failure = phase.failure, detail.phase(.measures).failure == nil {
            OverviewPanel {
                Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                LoadFailureNote(message: failure, retry: retry)
            }
        }
    }

    private func group_title(_ title: String, icon: String, color: Color, chevron: Bool) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            Spacer()
            if chevron { DisclosureChevron() }
        }
        .contentShape(Rectangle())
    }

    private func number(_ value: Double?, _ unit: String, _ decimals: Int = 0) -> String? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return Formatters.number_string(value, decimals: decimals) + (unit.isEmpty ? "" : " " + unit)
    }

    private func speed_text(_ value: Double?) -> String? {
        value.flatMap { $0.isFinite && $0 > 0 ? Formatters.speed_string(kmh: $0, unitSystem: unitSystem) : nil }
    }

    private func ascent(positive: Bool) -> Double? {
        guard let elevation = analysis?.elevation,
              (positive ? elevation.positiveElevationAvailable : elevation.negativeElevationAvailable) == true else { return nil }
        return positive ? elevation.positiveElevationM : elevation.negativeElevationM
    }

    /// Durée d'un pas moins le contact : estimation, l'oscillation n'est pas mesurée au sol.
    private var flight_time: Double? {
        guard let cadence = session.avgCadence, cadence > 0, let contact = figures?[.contact].stats?.mean else { return nil }
        let value = 60_000 / cadence - contact
        return value > 0 ? value : nil
    }

    private var vertical_ratio: Double? {
        guard let oscillation = figures?[.oscillation].stats?.mean, let stride = figures?[.stride].stats?.mean, stride > 0 else { return nil }
        return oscillation / stride * 100
    }
}

/// Bloc de la vue d'ensemble.
struct OverviewPanel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .iw_card(IWTheme.panelCornerRadius)
    }
}

struct OverviewRow: View {
    let title: String
    let value: String
    var guide: MetricGuide? = nil
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                name
                Spacer(minLength: 12)
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            VStack(alignment: .leading, spacing: 2) {
                name
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

extension OverviewRow {
    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(title).foregroundStyle(IWTheme.textSecondary)
            GuideDot(title: title, value: value, guide: guide)
        }
    }
}

/// Mesures que la séance ne contient pas, et ce qui permettrait de les obtenir.
private struct MissingMeasures: View {
    let detail: SessionDetailModel

    private var items: [(String, String)] {
        guard let figures = detail.figures else { return [] }
        let session = detail.session
        let indoor = session.locationTypeName.lowercased().contains("intérieur")
        let isRun = SessionDigest.is_run(session.activityTypeName)
        var result: [(String, String)] = []
        func add(_ title: String, _ reason: String, when missing: Bool, _ sections: WorkoutSection...) {
            // Une lecture échouée n'est pas une absence : son bloc propose déjà de réessayer.
            if missing, sections.allSatisfy({ detail.phase($0) == .ready }) { result.append((title, reason)) }
        }
        add(tr("Parcours"), tr("autoriser la position pour l’app qui enregistre la séance."), when: detail.geometry == nil && !indoor && session.distanceMeters > 0, .route)
        add(tr("Fréquence cardiaque"), tr("porter la montre bien ajustée, ou une ceinture cardiaque."), when: figures[.heart].isEmpty, .heart)
        if isRun {
            add(tr("Puissance"), tr("courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente."), when: figures[.power].isEmpty, .power)
            let missing = [(SessionFigures.Curve.stride, tr("longueur de pas")), (.contact, tr("contact au sol")), (.oscillation, tr("oscillation verticale"))]
                .filter { figures[$0.0].isEmpty }.map(\.1)
            if !missing.isEmpty {
                add(tr("Foulée : ") + missing.joined(separator: ", "), tr("courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente."), when: true, .stride, .contact, .oscillation)
            }
            add(tr("Cadence"), tr("enregistrer les pas pendant la séance."), when: figures[.cadence].isEmpty, .steps)
        }
        add(tr("Dénivelé"), tr("enregistrer un parcours GPS avec l’altitude."), when: figures[.elevation].isEmpty && detail.geometry != nil, .route)
        if detail.phase(.nights) == .ready, detail.recovery?.previousNightDetail == nil, detail.recovery?.nightDetail == nil {
            result.append((tr("Sommeil"), tr("porter la montre la nuit, avec le suivi du sommeil activé.")))
        }
        if detail.phase(.weather) == .ready, session.weather.isEmpty, detail.geometry != nil {
            result.append((tr("Météo"), tr("ouvrir la fiche avec une connexion internet.")))
        }
        return result
    }

    var body: some View {
        let items = self.items
        if !items.isEmpty {
            OverviewPanel {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(items, id: \.0) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.0).font(.footnote.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                                Text(tr("Pour l’obtenir : ") + item.1).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label(tr(grouped: "Non mesuré pendant cette séance (\(items.count))"), systemImage: "circle.dashed")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                }
                .accessibilityIdentifier("missing-measures")
            }
        }
    }
}

// MARK: - Carrousel des courbes

/// Courbes principales, parcourues horizontalement.
private struct CurveCarousel: View {
    let detail: SessionDetailModel
    let unitSystem: UnitSystem
    let open: (SessionMetricRoute) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPrinted) private var isPrinted
    @ScaledMetric(relativeTo: .body) private var chartHeight = 210.0
    @ScaledMetric(relativeTo: .body) private var textHeight = 122.0
    @State private var page: PreviewCurve = .heart
    @State private var isScrubbing = false

    private var available: [PreviewCurve] {
        guard let figures = detail.figures else { return [] }
        return PreviewCurve.allCases.filter { !figures[$0.curve].isEmpty }
    }

    var body: some View {
        let available = self.available
        VStack(spacing: 4) {
            if available.isEmpty {
                if detail.phase(.heart, .power, .speed, .distance, .route).isLoading {
                    ChartSkeleton(height: chartHeight + textHeight - 12).padding(.horizontal, 4).padding(.top, 8)
                } else if detail.phase(.measures).failure == nil {
                    UnavailableNote(message: tr("Aucune courbe : cette séance ne contient ni fréquence cardiaque, ni allure, ni puissance, ni altitude horodatées."),
                                    systemImage: "chart.xyaxis.line", unlock: tr("enregistrer la séance avec une montre."))
                        .padding(4)
                }
            } else if let figures = detail.figures {
                if isPrinted { VStack(spacing: 16) { pages(figures) } } else { carousel(figures) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    private func pages(_ figures: SessionFigures) -> some View {
        ForEach(available) { item in
            CurvePage(item: item, detail: detail, figures: figures, unitSystem: unitSystem, height: chartHeight, isScrubbing: $isScrubbing) { open(item.route) }
                .padding(.horizontal, 4)
                .tag(item)
        }
    }

    @ViewBuilder private func carousel(_ figures: SessionFigures) -> some View {
        TabView(selection: $page) { pages(figures) }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: chartHeight + textHeight)
            .onChange(of: available, initial: true) {
                if !available.contains(page), let first = available.first { page = first }
            }
        HStack(spacing: 6) { ForEach(available) { dot($0) } }
    }

    private func dot(_ item: PreviewCurve) -> some View {
        Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { page = item } } label: {
            Circle().fill(page == item ? Color.primary : Color.secondary.opacity(0.7))
                .frame(width: 6, height: 6)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityIdentifier("preview-page-\(item.rawValue)")
        .accessibilityValue(page == item ? tr("Sélectionné") : tr("Non sélectionné"))
        .accessibilityAddTraits(page == item ? .isSelected : [])
    }
}

private enum PreviewCurve: String, CaseIterable, Identifiable {
    case heart, power, pace, elevation

    var id: String { rawValue }
    var curve: SessionFigures.Curve {
        switch self {
        case .heart: .heart
        case .power: .power
        case .pace: .pace
        case .elevation: .elevation
        }
    }
    var route: SessionMetricRoute {
        switch self {
        case .heart: .heart
        case .power: .power
        case .pace: .pace
        case .elevation: .elevation
        }
    }
    var title: String {
        switch self {
        case .heart: tr("Fréquence cardiaque")
        case .power: tr("Puissance")
        case .pace: tr("Allure")
        case .elevation: tr("Dénivelé")
        }
    }
    var tint: Color {
        switch self {
        case .heart: IWTheme.metricHeartRate
        case .power: IWTheme.metricPower
        case .pace: IWTheme.metricPace
        case .elevation: IWTheme.metricElevation
        }
    }
    var style: HealthFitPlotStyle {
        switch self {
        case .heart: .heart
        case .power: .power
        case .pace: .pace
        case .elevation: .elevation
        }
    }
}

private struct CurvePage: View {
    let item: PreviewCurve
    let detail: SessionDetailModel
    let figures: SessionFigures
    let unitSystem: UnitSystem
    let height: Double
    @Binding var isScrubbing: Bool
    let open: () -> Void
    @State private var chosen: MetricChartAxis?

    private var plot: SessionFigures.Plot { figures[item.curve] }
    private var axis: MetricChartAxis {
        let wanted = chosen ?? figures.axis
        return plot.segments(wanted).isEmpty ? .time : wanted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: open) {
                    HStack(spacing: 5) {
                        Text(item.title).font(.headline)
                        DisclosureChevron()
                    }
                    .foregroundStyle(IWTheme.textPrimary)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Spacer()
                PlotAxisMenu(axis: axis, hasDistance: !plot.distance.isEmpty) { chosen = $0 }
            }
            HStack(spacing: 0) {
                ForEach(summary, id: \.0) { entry in
                    VStack(spacing: 2) {
                        Text(entry.1).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(item.tint)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(entry.0).font(.caption).foregroundStyle(IWTheme.textPrimary)
                    }.frame(maxWidth: .infinity)
                }
            }
            MetricPlot(name: item.title, plot: plot, axis: axis, total: figures.total(axis), style: item.style, tint: item.tint,
                       average: average, relief: item == .elevation ? [] : figures.relief, unitSystem: unitSystem, format: format,
                       identifier: "preview-chart-\(item.rawValue)", readoutIdentifier: "preview-selection-\(item.rawValue)",
                       scrubbing: $isScrubbing, height: height)
        }
        .padding(.top, 8)
    }

    private var average: Double? {
        switch item {
        case .heart: detail.session.avgHeartRate
        case .power: detail.session.avgPower ?? plot.stats?.mean
        case .pace: detail.session.avgPaceSecPerKm
        case .elevation: nil
        }
    }

    private var summary: [(String, String)] {
        switch item {
        case .heart, .power:
            let maximum = item == .heart ? detail.session.maxHeartRate : detail.session.maxPower
            return [(tr("Moyenne"), (average ?? plot.stats?.mean).map(format) ?? "—"), (tr("Maximum"), (maximum ?? plot.stats?.max).map(format) ?? "—")]
        case .pace:
            return [(tr("Moyenne"), average.map(format) ?? "—"), (tr("Meilleure"), (plot.stats?.min).map(format) ?? "—")]
        case .elevation:
            let ascent = detail.analysis?.elevation.flatMap { $0.positiveElevationAvailable == true ? $0.positiveElevationM : nil }
            return [(tr("Dénivelé positif"), ascent.map(format) ?? "—"), (tr("Maximum"), (plot.stats?.max).map(format) ?? "—")]
        }
    }

    private func format(_ value: Double) -> String {
        switch item {
        case .heart: Formatters.number_string(value, decimals: 0) + " bpm"
        case .power: Formatters.number_string(value, decimals: 0) + " W"
        case .pace: Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem)
        case .elevation: Formatters.number_string(value, decimals: 0) + " m"
        }
    }
}

/// Choix de l'abscisse d'une courbe.
struct PlotAxisMenu: View {
    let axis: MetricChartAxis
    let hasDistance: Bool
    let select: (MetricChartAxis) -> Void
    @Environment(\.isPrinted) private var isPrinted

    var body: some View { if !isPrinted { menu } }

    private var menu: some View {
        Menu {
            Button { select(.time) } label: { Label(tr("Sur le temps"), systemImage: axis == .time ? "checkmark" : "clock") }
            Button { select(.distance) } label: { Label(tr("Sur la distance"), systemImage: axis == .distance ? "checkmark" : "ruler") }
                .disabled(!hasDistance)
        } label: {
            Image(systemName: axis == .distance ? "ruler" : "clock")
                .foregroundStyle(IWTheme.accent).font(.subheadline)
                .frame(width: 44, height: 32, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr(grouped: "Axe du graphique : \(axis == .distance ? tr("distance") : tr("temps"))"))
    }
}
