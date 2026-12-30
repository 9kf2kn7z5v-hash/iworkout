import SwiftUI
import Charts
import MapKit
import iWorkoutShared

/// Détail de séance unifié (IW-01-C03) : même fiche complète pour les séances
/// iWorkout et les activités importées (toutes applications d'origine).
/// ScrollView verticale à sections distinctes, cartes compactes réutilisables,
/// chiffres monospacés, grille 2 colonnes et graphiques Swift Charts simplifiés,
/// calibrée pour les Series 7 de 41 et 45 mm (aucun texte tronqué ni chevauchement).
struct SessionDetailView: View {
    @Environment(SessionDetailProvider.self) private var detail
    let entry: HistoryEntry
    @State private var displayedFacts: SessionDetailFacts?

    /// Colonnes fixes de la grille 2 colonnes (largeurs égales, pas d'écrasement).
    private let gridColumns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    /// Couleurs des zones cardiaques (index de zone → couleur).
    private static let zoneColors: [Color] = [.green, .mint, .yellow, .orange, .red]

    private struct DetailRevision: Equatable {
        let entryID: String
        let loadedID: String?
        let isFull: Bool
        let analysisDate: Date?
        let enrichmentDate: Date?
        let weatherDate: Date?
        let vo2max: VO2maxInfo?
    }

    private var revision: DetailRevision {
        let matches = detail.currentEntryID == entry.id
        return DetailRevision(entryID: entry.id, loadedID: detail.currentEntryID, isFull: matches && detail.session != nil,
            analysisDate: matches ? detail.analysis?.computedAt : nil,
            enrichmentDate: matches ? detail.enrichment?.enrichedAt : nil,
            weatherDate: matches ? detail.weather?.fetchedAt : nil,
            vo2max: matches ? detail.vo2max : nil)
    }

    var body: some View {
        ScrollView {
            if let facts = displayedFacts {
                // En salle ou en musculation, une carte « indisponible » n'apprend rien : elle disparaît.
                let isStrength = RunningSession.is_strength(facts.activityTypeName)
                let hasTrack = facts.trackPoints.count >= 2 || (detail.isLoading && track_pending(facts))
                LazyVStack(alignment: .leading, spacing: 10) {
                    header_section(facts)
                    if facts.isInterrupted {
                        Label(tr("Séance interrompue"), systemImage: "exclamationmark.triangle")
                            .font(.caption2).foregroundStyle(.yellow)
                    }
                    if case .session(let session) = entry, let log = session.strength {
                        DetailSectionCard(title: tr("Musculation"), systemImage: "dumbbell.fill") { StrengthSummary(log: log) }
                    }
                    if hasTrack { track_section(facts) }
                    summary_section(facts)
                    if facts.distanceMeters != nil { pace_section(facts) }
                    cardio_section(facts)
                    if !isStrength {
                        performance_section(facts)
                        biomechanics_section(facts)
                        vo2max_section(facts)
                    }
                    if hasTrack {
                        elevation_section(facts)
                        weather_section(facts)
                    }
                }
                .padding(8)
            } else {
                ProgressView(tr("Chargement…"))
            }
        }
        .navigationTitle(tr("Détail"))
        .task(id: entry.id) { await detail.load_detail(for: entry) }
        .task(id: revision) { await refresh_facts() }
    }

    /// Les calculs de tracé et de splits restent hors du fil d'affichage.
    private func refresh_facts() async {
        let matches = detail.currentEntryID == entry.id
        let analysis = matches ? detail.analysis : nil
        let enrichment = matches ? detail.enrichment : nil
        let weather = matches ? detail.weather : nil
        let origin = matches ? detail.weatherOrigin : nil
        let vo2max = matches ? detail.vo2max : nil
        let zones = detail.zones
        let currentEntry = entry, full = matches ? detail.session : nil
        let facts = await Task.detached(priority: .userInitiated) {
            switch currentEntry {
            case .session(let summary):
                return SessionDetailPresenter.facts(session: full ?? summary, analysis: analysis,
                    weather: weather, weatherOrigin: origin, vo2maxFallback: vo2max)
            case .healthWorkout(let workout):
                return SessionDetailPresenter.facts(workout: workout, enrichment: enrichment,
                    zones: zones, weather: weather, weatherOrigin: origin)
            }
        }.value
        if !Task.isCancelled { displayedFacts = facts }
    }

    // MARK: - En-tête (date, source, distance en grand)

    private func header_section(_ facts: SessionDetailFacts) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Formatters.session_date(facts.startDate) + " · " + facts.sourceLabel)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(tr(stored: facts.activityTypeName))
                .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(WatchTheme.lime)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(primary_value(facts))
                .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            if let subtitle = primary_subtitle(facts) {
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Mesure principale : distance si disponible, sinon durée active.
    private func primary_value(_ facts: SessionDetailFacts) -> String {
        facts.distanceMeters.map { Formatters.distance_string(meters: $0) }
            ?? Formatters.duration_string(seconds: facts.activeDuration ?? facts.totalDuration)
    }

    /// Durée totale seulement quand elle diffère : sans pause, elle répéterait la même valeur.
    private func primary_subtitle(_ facts: SessionDetailFacts) -> String? {
        let active = facts.activeDuration ?? facts.totalDuration
        let total = facts.totalDuration - active >= 1 ? Formatters.duration_string(seconds: facts.totalDuration) + tr(" au total") : nil
        guard facts.distanceMeters != nil else { return total }
        return ([Formatters.duration_string(seconds: active)] + [total].compactMap { $0 }).joined(separator: " · ")
    }

    // MARK: - Résumé (durée active, allure moyenne, calories)

    private func summary_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Résumé"), systemImage: "speedometer") {
            LazyVGrid(columns: gridColumns, spacing: 6) {
                if let active = facts.activeDuration {
                    DetailStatTile(label: tr("Durée active"), value: Formatters.duration_string(seconds: active))
                } else {
                    DetailStatTile(label: tr("Durée"), value: Formatters.duration_string(seconds: facts.totalDuration))
                }
                if facts.distanceMeters != nil { DetailStatTile(label: tr("Allure moy."), value: dash(Formatters.pace_string(sec_per_km: facts.avgPaceSecPerKm))) }
                DetailStatTile(label: tr("Calories"), value: kcal_string(facts.activeEnergyKcal))
                if facts.distanceMeters != nil { DetailStatTile(label: tr("Distance"), value: dash_distance(facts.distanceMeters)) }
            }

        }
    }

    // MARK: - Allure (moyenne, meilleur km, vitesses)

    private func pace_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Allure"), systemImage: "figure.run") {
            LazyVGrid(columns: gridColumns, spacing: 6) {
                DetailStatTile(label: tr("Moyenne"), value: dash(Formatters.pace_string(sec_per_km: facts.avgPaceSecPerKm)))
                DetailStatTile(label: tr("Meilleur km"), value: dash(Formatters.pace_string(sec_per_km: facts.bestKilometerPaceSecPerKm)))
                DetailStatTile(label: tr("Vitesse moy."), value: speed_string(facts.avgSpeedKmh))
                DetailStatTile(label: tr("Vitesse max"), value: speed_string(facts.maxSpeedKmh))
            }
            DetailProvenanceCaption(text: tr("Calculé depuis la distance et le temps enregistrés ; meilleur km interpolé sur le tracé."))
        }
    }

    // MARK: - Cardio (min/max/moyenne, graphique, zones colorées)

    private func cardio_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Cardio"), systemImage: "heart.fill") {
            LazyVGrid(columns: gridColumns, spacing: 6) {
                DetailStatTile(label: tr("FC min"), value: bpm_string(facts.minHeartRate))
                DetailStatTile(label: tr("FC moyenne"), value: bpm_string(facts.avgHeartRate))
                DetailStatTile(label: tr("FC max"), value: bpm_string(facts.maxHeartRate))
                DetailStatTile(label: tr("Zones"), value: zones_summary(facts))
            }
            heart_rate_chart(facts)
            zone_bars(facts)
            DetailProvenanceCaption(text: tr("Mesures HealthKit ; zones calculées depuis les réglages en vigueur."))
        }
    }

    /// Point de graphique identifié par son rang (horodatages non garantis uniques).
    private struct ChartPoint: Identifiable {
        let id: Int
        let timestamp: Date
        let value: Double
    }

    /// Courbe FC simplifiée (décimée si nécessaire), absente sans échantillons.
    private func heart_rate_chart(_ facts: SessionDetailFacts) -> some View {
        let points = chart_points(facts.heartRateSamples)
        return Group {
            if points.count >= 2 {
                Chart(points) { point in
                    LineMark(
                        x: .value(tr("Temps"), point.timestamp),
                        y: .value("bpm", point.value)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3))
                }
                .frame(height: 90)
            } else {
                DetailUnavailableLabel(text: tr("Courbe cardio indisponible."))
            }
        }
    }

    /// Histogramme horizontal des durées réellement classées.
    private func zone_bars(_ facts: SessionDetailFacts) -> some View {
        let total = facts.zoneSeconds.values.reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Zones cardiaques")).font(.caption.bold())
            ForEach(facts.heartRateZones.zones, id: \.index) { zone in
                let seconds = max(0, facts.zoneSeconds[zone.index] ?? 0)
                let fraction = total > 0 ? min(1, seconds / total) : 0
                let color = Self.zoneColors[min(4, max(0, zone.index - 1))]
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Z\(zone.index) · \(zone.title)").lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        Text(tr("\(Int((fraction * 100).rounded())) %")).monospacedDigit()
                    }
                    .font(.system(size: 10))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.18))
                            Capsule().fill(color).frame(width: geo.size.width * fraction)
                        }
                    }
                    .frame(height: 7)
                    Text(Formatters.duration_string(seconds: seconds))
                        .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Durée cumulée dans les zones franchies (« 12:30 dans 3 zones »).
    private func zones_summary(_ facts: SessionDetailFacts) -> String {
        var total = 0.0
        var zoneCount = 0
        for zone in facts.heartRateZones.zones {
            let seconds = facts.zoneSeconds[zone.index] ?? 0
            if seconds > 0 {
                total += seconds
                zoneCount += 1
            }
        }
        var result = "—"
        if zoneCount > 0 {
            result = Plural.text(Int(zoneCount), "zone")
        }
        return result
    }

    // MARK: - Performance (splits kilométriques + VO2max)

    private func performance_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Performance"), systemImage: "timer") {
            splits_block(facts)
            DetailProvenanceCaption(text: tr("Splits calculés (interpolation exacte des franchissements) ; VO2max = mesure Santé uniquement."))
        }
    }

    @ViewBuilder
    private func splits_block(_ facts: SessionDetailFacts) -> some View {
        if let splits = facts.kilometerSplits, splits.count > 0 {
            VStack(spacing: 3) {
                ForEach(splits) { split in
                    split_row(split)
                }
            }
        } else if detail.isLoading && splits_pending(facts) {
            DetailLoadingLabel(text: tr("Analyse en cours…"))
        } else {
            DetailUnavailableLabel(text: tr("Splits kilométriques indisponibles (tracé insuffisant)."))
        }
    }

    /// true quand les splits attendent encore leur source (analyse ou enrichissement).
    private func splits_pending(_ facts: SessionDetailFacts) -> Bool {
        if facts.isIworkoutSession {
            return detail.analysis == nil
        }
        return detail.enrichment == nil && facts.trackPoints.count < 2
    }

    private func split_row(_ split: SessionSplit) -> some View {
        var label = "km \(split.index)"
        if split.kind == .finalPartial {
            label = tr("Final")
        }
        var pace = "—"
        if let splitPace = split.paceSecPerKm {
            pace = Formatters.pace_string(sec_per_km: splitPace)
        }
        return HStack {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 42, alignment: .leading)
            Spacer(minLength: 4)
            Text(pace)
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
            Spacer(minLength: 4)
            Text(Formatters.duration_string(seconds: split.elapsedSeconds))
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func vo2max_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("VO₂ max"), systemImage: "lungs.fill") {
            vo2max_block(facts)
        }
    }

    /// VO2max : mesure HealthKit datée, valeur sans date conservée, ou indisponibilité.
    @ViewBuilder
    private func vo2max_block(_ facts: SessionDetailFacts) -> some View {
        if let vo2max = facts.vo2max {
            VStack(alignment: .leading, spacing: 2) {
                DetailValueRow(
                    label: "VO2max",
                    value: "\(dash(Formatters.number_string(vo2max.valueMlPerKgMin, decimals: 1))) mL/min/kg"
                )
                Text(tr(grouped: "Mesuré le \(vo2max.sampleDate.text(date: .abbreviated, time: .shortened)) · Santé"))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        } else if let undated = facts.vo2maxUndatedValue {
            VStack(alignment: .leading, spacing: 2) {
                DetailValueRow(
                    label: "VO2max",
                    value: "\(dash(Formatters.number_string(undated, decimals: 1))) mL/min/kg"
                )
                Text(tr("Date de mesure non conservée par la source."))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            DetailUnavailableLabel(text: tr("VO2max indisponible (aucune mesure Santé)."))
        }
    }

    // MARK: - Biomécanique (cadence, longueur de pas, puissance)

    private func biomechanics_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Biomécanique"), systemImage: "shoeprints.fill") {
            if biomechanics_available(facts) {
                LazyVGrid(columns: gridColumns, spacing: 6) {
                    DetailStatTile(label: tr("Cadence moy."), value: spm_string(facts.cadenceAvgSpm))
                    DetailStatTile(label: tr("Cadence min"), value: spm_string(facts.cadenceMinSpm))
                    DetailStatTile(label: tr("Longueur de pas"), value: step_length_string(facts.stepLengthMeters))
                    DetailStatTile(label: tr("Puissance moy."), value: watts_string(facts.powerAvgW))
                    DetailStatTile(label: tr("Oscillation"), value: metric_string(facts.verticalOscillationCm, unit: "cm"))
                    DetailStatTile(label: tr("Contact sol"), value: metric_string(facts.groundContactMs, unit: "ms"))
                }
                if let powerMax = facts.powerMaxW {
                    DetailValueRow(label: tr("Puissance max"), value: watts_string(powerMax))
                }
                DetailProvenanceCaption(text: tr("Cadence calculée depuis la foulée ; puissance et pas = mesures HealthKit."))
            } else {
                DetailUnavailableLabel(text: tr("Biomécanique indisponible pour cette séance (pas de cadence, pas ni puissance enregistrés)."))
            }
        }
    }

    private func metric_string(_ value: Double?, unit: String) -> String {
        guard let value else { return "—" }
        return Formatters.number_string(value, decimals: 1) + " " + unit
    }

    /// true si au moins une métrique biomécanique est réellement présente.
    private func biomechanics_available(_ facts: SessionDetailFacts) -> Bool {
        var available = false
        if facts.cadenceAvgSpm != nil || facts.stepLengthMeters != nil || facts.powerAvgW != nil || facts.groundContactMs != nil || facts.verticalOscillationCm != nil {
            available = true
        }
        return available
    }

    // MARK: - Altimétrie (dénivelés et altitudes)

    private func elevation_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Altimétrie"), systemImage: "mountain.2.fill") {
            if let elevation = facts.elevation {
                LazyVGrid(columns: gridColumns, spacing: 6) {
                    DetailStatTile(label: tr("Dénivelé +"), value: meters_string(elevation.positiveElevationM))
                    DetailStatTile(label: tr("Dénivelé −"), value: meters_string(elevation.negativeElevationM))
                    DetailStatTile(label: tr("Altitude min"), value: meters_string(elevation.minElevationM))
                    DetailStatTile(label: tr("Altitude max"), value: meters_string(elevation.maxElevationM))
                }
                if elevation.profile.count >= 2 {
                    elevation_chart(elevation, distanceMeters: facts.distanceMeters)
                } else {
                    DetailUnavailableLabel(text: tr("Profil d’altitude indisponible."))
                }
                DetailProvenanceCaption(text: tr("Calculé depuis le tracé GPS (précision verticale typique 5–15 m, deadband 2 m)."))
            } else if detail.isLoading && elevation_pending(facts) {
                DetailLoadingLabel(text: tr("Analyse en cours…"))
            } else {
                DetailUnavailableLabel(text: tr("Altimétrie indisponible (pas de tracé exploitable)."))
            }
        }
    }

    /// true quand l'altimétrie attend encore sa source (analyse ou enrichissement).
    private func elevation_pending(_ facts: SessionDetailFacts) -> Bool {
        if facts.isIworkoutSession {
            return facts.trackPoints.count >= 2 && detail.analysis == nil
        }
        return detail.enrichment == nil && facts.trackPoints.count < 2
    }

    /// Point du profil altimétrique identifié par son rang.
    private struct ProfileChartPoint: Identifiable {
        let id: Int
        let distanceKm: Double
        let elevationM: Double
    }

    /// Profil altimétrique simplifié (distance → altitude).
    private func elevation_chart(_ elevation: ElevationAnalyzer.Report, distanceMeters: Double?) -> some View {
        var points: [ProfileChartPoint] = []
        for (index, profilePoint) in elevation.profile.enumerated() {
            points.append(ProfileChartPoint(
                id: index,
                distanceKm: profilePoint.distanceAlongTrackM / 1000.0,
                elevationM: profilePoint.elevationM
            ))
        }
        return Chart(points) { point in
            LineMark(
                x: .value("km", point.distanceKm),
                y: .value("m", point.elevationM)
            )
            .interpolationMethod(.monotone)
            .lineStyle(StrokeStyle(lineWidth: 1.5))
        }
        .chartXScale(domain: 0...max(0.001, max((distanceMeters ?? 0) / 1000, points.map(\.distanceKm).max() ?? 0)))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3))
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3))
        }
        .frame(height: 80)
    }

    // MARK: - Météo (observation enregistrée ou archive identifiée)

    private func weather_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Météo"), systemImage: "cloud.sun.fill") {
            if let weather = facts.weather {
                HStack(spacing: 6) {
                    Image(systemName: weather.displaySymbol)
                        .font(.title3)
                        .foregroundStyle(.yellow)
                    Text("\(dash(Formatters.number_string(weather.temperatureCelsius, decimals: 0)))°C")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(tr(grouped: "ressenti \(dash(Formatters.number_string(weather.apparentTemperatureCelsius, decimals: 0)))°C"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: gridColumns, spacing: 6) {
                    DetailStatTile(label: tr("Humidité"), value: humidity_string(weather.humidity))
                    DetailStatTile(label: tr("Vent"), value: wind_string(weather.windSpeedMs, from: weather.windFromDegrees))
                    DetailStatTile(label: tr("Rafales"), value: gust_string(weather.windGustMs))
                    DetailStatTile(label: tr("Précipitations"), value: precipitation_string(weather.precipitationIntensityMmH))
                }
                if let origin = facts.weatherOrigin {
                    DetailProvenanceCaption(
                        text: tr("\(origin.label) — observation du \(weather.observedAt.text(date: .abbreviated, time: .shortened)).")
                    )
                }
            } else if detail.isLoading {
                DetailLoadingLabel(text: tr("Chargement de la météo…"))
            } else {
                DetailUnavailableLabel(text: tr("Météo indisponible pour cette séance (jamais la météo actuelle à la place)."))
            }
        }
    }

    // MARK: - Parcours (carte et tracé)

    private func track_section(_ facts: SessionDetailFacts) -> some View {
        DetailSectionCard(title: tr("Parcours"), systemImage: "map.fill") {
            if facts.trackPoints.count >= 2 {
                TrackMapView(points: facts.trackPoints, region: track_region(facts))
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if facts.gpsMeanAccuracyMeters != nil || facts.gpsWorstAccuracyMeters != nil {
                    DetailValueRow(
                        label: tr("Précision GPS"),
                        value: gps_accuracy_string(facts)
                    )
                }
            } else if detail.isLoading && track_pending(facts) {
                DetailLoadingLabel(text: tr("Tracé en cours de chargement…"))
            } else {
                DetailUnavailableLabel(text: tr("Aucun tracé enregistré pour cette séance."))
            }
        }
    }

    /// true quand le tracé attend encore l'enrichissement Santé.
    private func track_pending(_ facts: SessionDetailFacts) -> Bool {
        if facts.isIworkoutSession {
            return false
        }
        return detail.enrichment == nil
    }

    private func track_region(_ facts: SessionDetailFacts) -> MKCoordinateRegion? {
        GPSMath.bounding_region(points: facts.trackPoints)
    }

    // MARK: - Décimation des graphiques

    /// Points de graphique (rang + valeur), décimés au besoin (dernier inclus).
    private func chart_points(_ samples: [MetricSample]) -> [ChartPoint] {
        var indices: [Int] = []
        let targetCount = 240
        if samples.count <= targetCount {
            for index in 0..<samples.count {
                indices.append(index)
            }
        } else {
            let step = Double(samples.count) / Double(targetCount)
            var slot = 0
            while slot < targetCount {
                indices.append(Int(Double(slot) * step))
                slot += 1
            }
            indices.append(samples.count - 1)
        }
        var result: [ChartPoint] = []
        for index in indices {
            let sample = samples[index]
            result.append(ChartPoint(id: index, timestamp: sample.timestamp, value: sample.value))
        }
        return result
    }

    // MARK: - Formats locaux (placeholder « — » systématique)

    /// Remplace le tirets doubles du framework par le trait d'indisponibilité.
    private func dash(_ value: String) -> String {
        var result = value
        if value == "--" {
            result = "—"
        }
        return result
    }

    private func dash_distance(_ meters: Double?) -> String {
        var result = "—"
        if let meters {
            result = Formatters.distance_string(meters: meters)
        }
        return result
    }

    private func bpm_string(_ value: Double?) -> String {
        var result = "—"
        if let value {
            result = "\(Int(value.rounded())) bpm"
        }
        return result
    }

    private func speed_string(_ kmh: Double?) -> String {
        dash(Formatters.speed_string(kmh: kmh))
    }

    private func kcal_string(_ value: Double?) -> String {
        var result = "—"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) kcal"
        }
        return result
    }

    private func spm_string(_ value: Double?) -> String {
        var result = "—"
        if let value {
            result = tr("\(Int(value.rounded())) ppm")
        }
        return result
    }

    private func watts_string(_ value: Double?) -> String {
        var result = "—"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) W"
        }
        return result
    }

    private func step_length_string(_ meters: Double?) -> String {
        var result = "—"
        if let meters {
            result = "\(Formatters.number_string(meters, decimals: 2)) m"
        }
        return result
    }

    private func meters_string(_ meters: Double?) -> String {
        var result = "—"
        if let meters {
            result = "\(Int(meters.rounded())) m"
        }
        return result
    }

    /// Humidité relative (jamais un zéro fictif si non fournie).
    private func humidity_string(_ fraction: Double?) -> String {
        var result = "—"
        if let fraction {
            result = tr("\(Formatters.number_string(fraction * 100, decimals: 0)) %")
        }
        return result
    }

    /// Vent : vitesse + sens de déplacement (provenance => destination).
    private func wind_string(_ speedMs: Double?, from fromDegrees: Double?) -> String {
        var result = "—"
        if let speedMs, let fromDegrees {
            let speed = Formatters.number_string(WindMath.kmh(from_ms: speedMs), decimals: 0)
            let fromPoint = WindMath.cardinal_name(fromDegrees)
            result = "\(speed) km/h \(fromPoint)"
            if speedMs > 0 {
                let toPoint = WindMath.cardinal_name(WindMath.normalized_degrees(fromDegrees + 180))
                result += " → \(toPoint)"
            }
        }
        return result
    }

    private func gust_string(_ gustMs: Double?) -> String {
        var result = "—"
        if let gustMs, gustMs > 0 {
            result = "\(Formatters.number_string(WindMath.kmh(from_ms: gustMs), decimals: 0)) km/h"
        }
        return result
    }

    private func precipitation_string(_ mmPerHour: Double?) -> String {
        var result = "—"
        if let mmPerHour, mmPerHour > 0 {
            result = "\(Formatters.number_string(mmPerHour, decimals: 1)) mm/h"
        }
        return result
    }

    private func gps_accuracy_string(_ facts: SessionDetailFacts) -> String {
        var result = "—"
        if let mean = facts.gpsMeanAccuracyMeters {
            result = "±\(Int(mean.rounded())) m"
        }
        if let worst = facts.gpsWorstAccuracyMeters {
            result += tr(" (pire \(Int(worst.rounded())) m)")
        }
        return result
    }
}

#if CAN_PREVIEW
/// Séance fictive complète pour l'aperçu. La construction est volontairement
/// hors du macro #Preview : la liste de mutations dans le corps du macro
/// déclenchait un crash du compilateur Xcode (« failed to produce diagnostic
/// for expression »), bug Swift reproduit en compilation batch.
private func make_preview_session() -> RunningSession {
    var session = RunningSession(id: UUID(), startDate: .now, endDate: .now.addingTimeInterval(3000), sourceDevice: "watch")
    // Allure moyenne non affectée : propriété calculée depuis distance/temps.
    session.distanceMeters = 8400
    session.activeDuration = 2800
    session.avgHeartRate = 158
    session.maxHeartRate = 176
    session.minHeartRate = 98
    session.activeEnergyKcal = 540
    session.avgPower = 310
    session.maxPower = 420
    session.avgCadence = 178
    session.minCadence = 165
    session.avgStepLengthMeters = 1.05
    session.maxSpeedKmh = 21.4
    session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: 52.3, sampleDate: .now.addingTimeInterval(-86400), source: "healthkit")
    return session
}

#Preview(tr("Séance iWorkout")) {
    let store = SessionStore()
    let provider = SessionDetailProvider(
        store: store,
        history: WatchHistoryProvider(store: store),
        settingsStore: AppSettingsStore(),
        sync: SyncCoordinator(store: store)
    )
    return NavigationStack {
        SessionDetailView(entry: .session(make_preview_session()))
            .environment(provider)
    }
}
#endif
