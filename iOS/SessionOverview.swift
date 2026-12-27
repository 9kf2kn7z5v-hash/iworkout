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

    /// Blocs déjà construits sous l'en-tête. Ils sont préparés un par un après l'ouverture : construits
    /// pendant le défilement, les graphiques faisaient sauter des images.
    @State private var built = 0
    private static let blocks = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let failure = detail.phase(.measures).failure {
                LoadFailureNote(message: failure, retry: retry)
            }
            map_and_curves
            ForEach(0..<(isPrinted ? Self.blocks : built), id: \.self) { block($0) }
        }
        .task(id: detail.phase(.measures).isLoading) {
            guard !isPrinted, !detail.phase(.measures).isLoading else { return }
            // L'ouverture de la page se termine d'abord.
            try? await Task.sleep(for: .milliseconds(300))
            while built < Self.blocks, !Task.isCancelled {
                built += 1
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// Du plus demandé au plus rare : l'effort lui-même, le cœur, la charge, les conditions, puis
    /// l'origine des données. Ce qu'on ajoute soi-même vient après les mesures, souvenirs en dernier.
    @ViewBuilder private func block(_ index: Int) -> some View {
        switch index {
        case 0: SessionContextCard(detail: detail)
        case 1:
            heading(session.distanceMeters > 0 ? "Allure et parcours" : "Effort")
            if session.distanceMeters > 0 { splits }
        case 2: pace_measures
        case 3: running_measures
        case 4: effort_profile
        case 5: if !session.mediaEvents.isEmpty { SessionMediaPanel(session: session) }
        case 6:
            if session.avgHeartRate != nil || session.maxHeartRate != nil || detail.phase(.heart).isLoading { heading("Cœur") }
            heart
        case 7:
            if let density = figures?.heartDensity, !density.isEmpty {
                OverviewPanel {
                    Text("Profil de fréquence cardiaque").font(.subheadline.weight(.semibold))
                    HeartRateDensityPlot(density: density, zones: session.heartRateZones)
                }
            }
        case 8: zones
        case 9:
            if (session.activeEnergyKcal ?? 0) > 0 || (analysis?.trimp?.totalTrimp ?? 0) > 0 { heading("Charge et énergie") }
            energy_and_load
        case 10:
            if let trimp = analysis?.trimp, trimp.totalTrimp > 0 {
                OverviewPanel { TrainingFocusPanel(report: trimp) }
            }
        case 11:
            if has_conditions { heading("Conditions et récupération") }
            environment
        case 12: sleep
        case 13:
            heading("À propos de la séance")
            SessionGearCard(session: session)
        case 14: signal
        default: SessionMemories(session: session)
        }
    }

    private var has_conditions: Bool {
        !session.weather.isEmpty || detail.air?.hasData == true || detail.recovery?.previousNightDetail != nil || detail.recovery?.nightDetail != nil
            || (detail.geometry != nil && (detail.phase(.weather).isLoading || detail.phase(.air).isLoading)) || detail.phase(.nights).isLoading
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
            Text(session.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()))
                .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            // Sans nom ni lieu, la barre de navigation porte déjà le sport.
            if let title = name ?? detail.place {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            }
            if name != nil, let place = detail.place {
                Text(place).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .leading)], alignment: .leading, spacing: 12) {
                ForEach(totals, id: \.title) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        RisingNumber(value: item.value, format: item.format).font(.title3.weight(.medium).monospacedDigit()).foregroundStyle(IWTheme.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(item.title).font(.caption).foregroundStyle(IWTheme.textSecondary)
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
                               weather.humidity.map { "\(Formatters.number_string($0 * 100, decimals: 0)) % d’humidité" }]).compactMap { $0 }.joined(separator: " · "))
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
            result.append(("Distance", session.distanceMeters, { Formatters.distance_string(meters: $0, unitSystem: units) }))
        }
        result.append(("Temps actif", session.activeDuration, { Formatters.duration_string(seconds: $0) }))
        if session.distanceMeters > 0, let pace = session.avgPaceSecPerKm {
            result.append(("Allure moyenne", pace, { Formatters.pace_string(sec_per_km: $0, unitSystem: units) }))
        }
        if let energy = session.activeEnergyKcal, energy > 0 {
            result.append(("Énergie active", energy, { Formatters.number_string($0, decimals: 0) + " kcal" }))
        }
        return result
    }

    private func badges(zone: HeartRateZone?) -> [(String, String, Color)] {
        var result: [(String, String, Color)] = []
        if let zone { result.append(("Z\(zone.index) · \(zone.name)", "heart.fill", IWTheme.metricHeartRate)) }
        if let vo2 = session.vo2maxAtDate?.valueMlPerKgMin {
            result.append(("VO₂ \(Formatters.number_string(vo2, decimals: 1))", "lungs.fill", .teal))
        }
        if let variability = detail.variability {
            result.append(("VFC \(Formatters.number_string(variability, decimals: 0)) ms", "waveform.path.ecg", IWTheme.metricPower))
        }
        if let intent = session.intent { result.append((intent.label, "target", IWTheme.accent)) }
        if session.isInterrupted { result.append(("Séance récupérée", "exclamationmark.triangle", IWTheme.metricPace)) }
        return result
    }

    private func badge_row(_ badges: [(String, String, Color)]) -> some View {
        ForEach(badges, id: \.0) { badge in
            Label { Text(badge.0).foregroundStyle(IWTheme.textPrimary) } icon: { Image(systemName: badge.1).foregroundStyle(badge.2) }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9).padding(.vertical, 4.5)
                .background(badge.2.opacity(0.14), in: Capsule())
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
                ChartSkeleton(height: RoutePreview.mapHeight, label: "Lecture du parcours en cours")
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
                Text("Profil de l’effort").font(.subheadline.weight(.semibold))
                EffortRadarPlot(axes: axes)
                Text("En pointillés : la moyenne de tes \(detail.typicalCount) séances du même sport sur les six mois précédents.")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    // MARK: - Mesures

    @ViewBuilder private var pace_measures: some View {
        group("Temps", icon: "clock", color: IWTheme.accent, route: .time, rows: [
            ("Départ", session.startDate.formatted(date: .omitted, time: .shortened)),
            ("Arrivée", session.endDate.formatted(date: .omitted, time: .shortened)),
            ("Temps actif", Formatters.duration_string(seconds: session.activeDuration)),
            ("Temps total", has_pauses ? Formatters.duration_string(seconds: session.totalDuration) : nil),
            ("Pauses", has_pauses ? Formatters.duration_string(seconds: session.totalDuration - session.activeDuration) : nil)
        ])
        if session.distanceMeters > 0 {
            let speed = figures?[.speed].stats
            group("Allure", icon: "gauge.with.dots.needle.50percent", color: IWTheme.metricPace, route: .pace, rows: [
                ("Allure moyenne", session.avgPaceSecPerKm.map { Formatters.pace_string(sec_per_km: $0, unitSystem: unitSystem) }),
                ("Meilleure allure mesurée", figures?.data.paceStats.map { Formatters.pace_string(sec_per_km: $0.min, unitSystem: unitSystem) })
            ])
            group("Vitesse", icon: "speedometer", color: IWTheme.metricPace, route: .speed, rows: [
                ("Vitesse moyenne", speed_text(session.avgSpeedKmh ?? speed?.mean)),
                ("Vitesse maximale", speed_text(speed?.max ?? session.maxSpeedKmh))
            ])
        }
    }

    /// Sans pause, le temps total répète le temps actif.
    private var has_pauses: Bool { session.totalDuration - session.activeDuration > 1 }

    @ViewBuilder private var running_measures: some View {
        let stride = figures?[.stride].stats, contact = figures?[.contact].stats, oscillation = figures?[.oscillation].stats
        group("Puissance", icon: "bolt.fill", color: IWTheme.metricPower, route: .power, phase: detail.phase(.power), rows: [
            ("Puissance moyenne", number(session.avgPower ?? figures?[.power].stats?.mean, "W")),
            ("Puissance maximale", number(session.maxPower ?? figures?[.power].stats?.max, "W")),
            ("Meilleure moyenne sur 20 min", number(figures?.powerEfforts.first { $0.seconds == 1_200 }?.watts, "W"))
        ])
        group("Dynamique de course", icon: "figure.run", color: IWTheme.metricCadence, route: .dynamics,
              phase: detail.phase(.steps, .stride, .contact, .oscillation), rows: [
            ("Cadence moyenne", number(session.avgCadence, "pas/min")),
            ("Cadence maximale", number(session.maxCadence ?? figures?[.cadence].stats?.max, "pas/min")),
            ("Pas", number(session.totalSteps, "")),
            ("Longueur de pas", number(stride?.mean, "cm")),
            ("Oscillation verticale", number(oscillation?.mean, "cm", 1)),
            ("Contact au sol", number(contact?.mean, "ms")),
            ("Temps de vol estimé", number(flight_time, "ms")),
            ("Rapport vertical estimé", number(vertical_ratio, "%", 1))
        ])
        group("Dénivelé", icon: "mountain.2", color: IWTheme.metricElevation, route: .elevation,
              phase: detail.phase(.route), rows: [
            ("Dénivelé positif", number(ascent(positive: true), "m")),
            ("Dénivelé négatif", number(ascent(positive: false), "m")),
            ("Altitude minimale", number(analysis?.elevation?.minElevationM, "m")),
            ("Altitude maximale", number(analysis?.elevation?.maxElevationM, "m")),
            ("Équivalent plat (km-effort)", ascent(positive: true) == nil ? nil : figures?.effortMeters.map { Formatters.distance_string(meters: $0, unitSystem: unitSystem) })
        ])
    }

    private var splits: some View {
        OverviewPanel {
            Button { open(.splits) } label: {
                HStack {
                    Label("Splits de 1 km", systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricPace)
                    Spacer()
                    DisclosureChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview-card-splits")
            if let analysis {
                SplitsPlot(splits: analysis.kilometerSplits, unitSystem: unitSystem)
            } else if detail.phase(.measures).failure == nil {
                ChartSkeleton(height: 165, label: "Calcul des splits en cours")
            }
        }
    }

    // MARK: - Physiologie

    @ViewBuilder private var heart: some View {
        group("Fréquence cardiaque", icon: "heart.fill", color: IWTheme.metricHeartRate, route: .heart, phase: detail.phase(.heart), rows: [
            ("FC minimale", number(session.minHeartRate ?? figures?.data.heartRateStats?.min, "bpm")),
            ("FC moyenne", number(session.avgHeartRate, "bpm")),
            ("FC maximale", number(session.maxHeartRate, "bpm")),
            ("Dérive cardiaque", analysis?.drift.map { SignedPercentFormat.string($0.heartRateDriftPercent) }),
            ("VO₂max (Santé)", number(session.vo2maxAtDate?.valueMlPerKgMin, "mL/(kg·min)", 1))
        ])
        if !detail.afterEffort.isEmpty {
            OverviewPanel {
                AfterEffortPlot(samples: detail.afterEffort, end: session.endDate, last: detail.lastHeartRate)
            }
        }
    }

    @ViewBuilder private var energy_and_load: some View {
        group("Énergie", icon: "flame.fill", color: IWTheme.metricPace, route: .energy, phase: detail.phase(.energy), rows: [
            ("Énergie active", number(session.activeEnergyKcal, "kcal")),
            ("Énergie totale", number(session.totalEnergyKcal, "kcal")),
            ("Par kilomètre", session.distanceMeters > 0 ? number(session.activeEnergyKcal.map { $0 * 1000 / session.distanceMeters }, "kcal/km", 1) : nil),
            ("Par minute", session.activeDuration > 0 ? number(session.activeEnergyKcal.map { $0 * 60 / session.activeDuration }, "kcal/min", 1) : nil)
        ])
        if let trimp = analysis?.trimp {
            group("Charge d’entraînement", icon: "chart.bar.xaxis", color: IWTheme.metricHeartRate, route: .load, rows: [
                ("TRIMP", number(trimp.totalTrimp, "")),
                ("TRIMP / km", number(trimp.trimpPerKm, "", 1)),
                ("TRIMP / min", number(trimp.trimpPerMinute, "", 2))
            ])
        }
    }

    @ViewBuilder private var zones: some View {
        if session.zoneSeconds.values.contains(where: { $0 > 0 }) {
            OverviewPanel {
                Button { open(.zones) } label: {
                    HStack {
                        Label("Zones de fréquence cardiaque", systemImage: "heart.circle")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricHeartRate)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("overview-card-zones")
                ZoneRing(zoneSeconds: session.zoneSeconds, zones: session.heartRateZones.zones)
            }
        }
    }

    // MARK: - Environnement et récupération

    @ViewBuilder private var environment: some View {
        if let weather = session.weather.last {
            OverviewPanel {
                Button { open(.weather) } label: {
                    HStack {
                        Label("Météo", systemImage: "cloud.sun").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("overview-card-meteo")
                WeatherSummary(weather: weather, exposure: detail.windExposure)
            }
        } else if detail.phase(.weather).isLoading, detail.geometry != nil {
            OverviewPanel {
                Label("Météo", systemImage: "cloud.sun").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 3, label: "Recherche de la météo de la séance")
            }
        }
        if let air = detail.air, air.hasData {
            AirPanel(air: air)
        } else if detail.phase(.air).isLoading, detail.geometry != nil {
            OverviewPanel {
                Label("Air et pollens", systemImage: "allergens").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 3, label: "Recherche de la qualité de l’air et des pollens")
            }
        }
    }

    @ViewBuilder private var signal: some View {
        if let figures, !figures.accuracyDensity.isEmpty {
            OverviewPanel {
                Button { open(.quality) } label: {
                    HStack {
                        Label("Signal GPS", systemImage: "location").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.metricDistance)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("overview-card-qualite")
                AccuracyPlot(figures: figures)
            }
        }
        OverviewPanel {
            OverviewRow(title: "Source", value: source)
            if let provenance { OverviewRow(title: "Provenance", value: provenance) }
            if let version = versions?.watch ?? session.deviceInfo?.watchOSVersion { OverviewRow(title: "Système de la montre", value: "watchOS \(version)") }
            if let version = versions?.phone { OverviewRow(title: "Système de l’iPhone", value: "iOS \(version)") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-source")
        if detail.isComplete, !isPrinted { MissingMeasures(detail: detail) }
    }

    /// Versions au jour de la séance, enregistrées une fois pour toutes.
    private var versions: SystemVersions? { model.versions.known[session.id] }

    /// Appareil qui a enregistré la séance.
    private var source: String {
        if let merge = model.merges.item(session.id) { return "Fusion de \(merge.count) activités" }
        if let model = versions?.watchModel { return SystemVersions.watchName(model) }
        switch session.sourceDevice {
        case "watch": return "Apple Watch"
        case "phone": return "iPhone"
        case HealthWorkoutImporter.sourceDevice: return importedName.map { $0.localizedCaseInsensitiveContains("apple watch") ? "Apple Watch" : $0 } ?? "Santé"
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
            guard let name = importedName, versions?.watchModel != nil, !name.localizedCaseInsensitiveContains("apple watch") else { return "Application Santé" }
            return "Application Santé · \(name)"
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
                        Label("Sommeil", systemImage: "bed.double").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                        Spacer()
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Détail du sommeil")
                .accessibilityIdentifier("overview-card-sommeil")
                if let previous { NightSummary(detail: previous) } else {
                    Text("Aucun sommeil enregistré la nuit précédente.").font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                }
            }
        } else if detail.phase(.nights).isLoading, detail.phase(.measures).failure == nil {
            OverviewPanel {
                Label("Sommeil", systemImage: "bed.double")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                RowsSkeleton(rows: 4, label: "Lecture des nuits en cours")
            }
        }
    }

    // MARK: - Groupes de valeurs

    /// Une ligne sans valeur n'est pas affichée, un groupe sans ligne non plus.
    @ViewBuilder private func group(_ title: String, icon: String, color: Color, route: SessionMetricRoute? = nil,
                                    phase: LoadPhase = .ready, rows: [(String, String?)]) -> some View {
        let known = rows.compactMap { row in row.1.map { (row.0, $0) } }
        if !known.isEmpty {
            if let route {
                Button { open(route) } label: { group_content(title, icon: icon, color: color, rows: known, chevron: true) }
                    .buttonStyle(IWCardPressStyle())
                    .accessibilityIdentifier("overview-\(route.rawValue)")
            } else {
                group_content(title, icon: icon, color: color, rows: known, chevron: false)
            }
        } else if phase.isLoading {
            OverviewPanel {
                Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                RowsSkeleton(rows: min(3, rows.count), label: "\(title) : lecture en cours")
            }
        } else if let failure = phase.failure, detail.phase(.measures).failure == nil {
            OverviewPanel {
                Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                LoadFailureNote(message: failure, retry: retry)
            }
        }
    }

    private func group_content(_ title: String, icon: String, color: Color, rows: [(String, String)], chevron: Bool) -> some View {
        OverviewPanel {
            HStack {
                Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                Spacer()
                if chevron { DisclosureChevron() }
            }
            ForEach(rows, id: \.0) { row in OverviewRow(title: row.0, value: row.1) }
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
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).foregroundStyle(IWTheme.textSecondary)
                Spacer(minLength: 4)
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(IWTheme.textSecondary)
                Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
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
        add("Parcours", "autoriser la position pour l’app qui enregistre la séance.", when: detail.geometry == nil && !indoor && session.distanceMeters > 0, .route)
        add("Fréquence cardiaque", "porter la montre bien ajustée, ou une ceinture cardiaque.", when: figures[.heart].isEmpty, .heart)
        if isRun {
            add("Puissance", "courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente.", when: figures[.power].isEmpty, .power)
            let missing = [(SessionFigures.Curve.stride, "longueur de pas"), (.contact, "contact au sol"), (.oscillation, "oscillation verticale")]
                .filter { figures[$0.0].isEmpty }.map(\.1)
            if !missing.isEmpty {
                add("Foulée : " + missing.joined(separator: ", "), "courir en extérieur avec une Apple Watch Series 6, SE 2 ou plus récente.", when: true, .stride, .contact, .oscillation)
            }
            add("Cadence", "enregistrer les pas pendant la séance.", when: figures[.cadence].isEmpty, .steps)
        }
        add("Dénivelé", "enregistrer un parcours GPS avec l’altitude.", when: figures[.elevation].isEmpty && detail.geometry != nil, .route)
        if detail.phase(.nights) == .ready, detail.recovery?.previousNightDetail == nil, detail.recovery?.nightDetail == nil {
            result.append(("Sommeil", "porter la montre la nuit, avec le suivi du sommeil activé."))
        }
        if detail.phase(.weather) == .ready, session.weather.isEmpty, detail.geometry != nil {
            result.append(("Météo", "ouvrir la fiche avec une connexion internet."))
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
                                Text("Pour l’obtenir : " + item.1).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Non mesuré pendant cette séance (\(items.count))", systemImage: "circle.dashed")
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
                    UnavailableNote(message: "Aucune courbe : cette séance ne contient ni fréquence cardiaque, ni allure, ni puissance, ni altitude horodatées.",
                                    systemImage: "chart.xyaxis.line", unlock: "enregistrer la séance avec une montre.")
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
        .accessibilityValue(page == item ? "Sélectionné" : "Non sélectionné")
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
        case .heart: "Fréquence cardiaque"
        case .power: "Puissance"
        case .pace: "Allure"
        case .elevation: "Dénivelé"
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
            return [("Moyenne", (average ?? plot.stats?.mean).map(format) ?? "—"), ("Maximum", (maximum ?? plot.stats?.max).map(format) ?? "—")]
        case .pace:
            return [("Moyenne", average.map(format) ?? "—"), ("Meilleure", (plot.stats?.min).map(format) ?? "—")]
        case .elevation:
            let ascent = detail.analysis?.elevation.flatMap { $0.positiveElevationAvailable == true ? $0.positiveElevationM : nil }
            return [("Dénivelé positif", ascent.map(format) ?? "—"), ("Maximum", (plot.stats?.max).map(format) ?? "—")]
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
            Button { select(.time) } label: { Label("Sur le temps", systemImage: axis == .time ? "checkmark" : "clock") }
            Button { select(.distance) } label: { Label("Sur la distance", systemImage: axis == .distance ? "checkmark" : "ruler") }
                .disabled(!hasDistance)
        } label: {
            Image(systemName: axis == .distance ? "ruler" : "clock")
                .foregroundStyle(IWTheme.accent).font(.subheadline)
                .frame(width: 44, height: 32, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Axe du graphique : \(axis == .distance ? "distance" : "temps")")
    }
}
