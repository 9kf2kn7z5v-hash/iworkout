import SwiftUI
import Charts
import iWorkoutShared

// IW-UI-01-C04 : cartes indépendantes du détail de séance sur le système de
// graphiques commun IWMetricChart (axe [Distance | Temps] global + curseur
// synchronisé). Chaque carte : titre + icône sémantique, min/moyenne/max au
// dessus de la courbe, unités explicites, provenance affichée. Les états
// indisponibles sont signalés compactement, sans valeur inventée.

// MARK: - Briques partagées

/// Légende de provenance en pied de carte : source réelle, jamais masquée.
struct ProvenanceLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(IWTheme.label())
            .foregroundStyle(IWTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Colonne de métrique sans fond individuel (libellé + valeur de carte).
struct MetricColumn: View {
    let title: String
    let value: String
    var systemImage: String? = nil
    var tint: Color = IWTheme.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            Text(value)
                .font(IWTheme.cardValue())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Indicateurs min/moyenne/max sans fond (mise en page dense IW-UI-01-C02).
struct StatChipsRow: View {
    let stats: [(label: String, value: String)]
    var tint: Color = IWTheme.textPrimary

    var body: some View {
        HStack(spacing: IWTheme.cardSpacing) {
            ForEach(stats, id: \.label) { stat in
                VStack(alignment: .leading, spacing: 1) {
                    Text(stat.label)
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                    Text(stat.value)
                        .font(IWTheme.labelMedium())
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Aides du système de graphiques commun (IW-UI-01-C04 §3)

/// Préparation des points d'une série du graphique commun (temps écoulé depuis
/// le début de séance + km cumulés réels déjà portés par les points préparés).
private func prepare_course_points(_ points: [ChartSeriesPoint], sessionStart: Date) -> [MetricChartPoint] {
    MetricChartSeries.prepare(points, sessionStart: sessionStart)
}

private func course_pause_ranges(_ session: RunningSession) -> [ClosedRange<Double>] {
    session.pauses.compactMap { pause in
        let start = max(0, pause.start.timeIntervalSince(session.startDate))
        let end = min(session.totalDuration, pause.end.timeIntervalSince(session.startDate))
        return end > start ? start...end : nil
    }
}

/// Domaine d'abscisse réel de l'axe choisi : 0 → distance totale (km) ou
/// 0 → durée totale de la séance (s). Jamais plus court que la séance.
private func course_x_domain(data: SessionChartData, axis: MetricChartAxis) -> ClosedRange<Double> {
    var result: ClosedRange<Double> = 0...1
    if axis == .distance {
        let totalKm = max(0.01, data.totalDistanceKm)
        result = 0...totalKm
    } else {
        let totalSeconds = max(1.0, data.totalElapsedSeconds)
        result = 0...totalSeconds
    }
    return result
}

/// Axe effectif d'un graphique de course : si la série de distance est absente,
/// l'abscisse « Distance » est impossible — repli honnête sur l'axe temps
/// (aucune association fictive temps/distance n'est faite).
private func effective_course_axis(requested: MetricChartAxis, hasDistanceSeries: Bool) -> MetricChartAxis {
    var result = requested
    if requested == .distance, !hasDistanceSeries {
        result = .time
    }
    return result
}

// MARK: - Carte 1 : Résumé

/// Carte résumé (§1) : distance en valeur principale puis grille compacte à
/// deux colonnes alignées — FC moyenne/max et puissance moyenne/max sont
/// impérativement côte à côte ; couleurs cohérentes par famille de données.
struct SummaryCard: View {
    let session: RunningSession
    let unitSystem: UnitSystem
    /// Analyse (si déjà chargée) : repli sur les pas estimés par la foulée.
    var analysis: SessionAnalysis? = nil

    private let gridColumns = [
        GridItem(.flexible(), spacing: IWTheme.cardSpacing),
        GridItem(.flexible(), spacing: IWTheme.cardSpacing)
    ]

    var body: some View {
        SectionCard(title: "Résumé", systemImage: "list.bullet.rectangle", tint: IWTheme.accent) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hero_distance_string)
                        .font(IWTheme.heroValue())
                        .foregroundStyle(IWTheme.metricDistance)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text("distance parcourue")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: IWTheme.cardSpacing) {
                    MetricColumn(title: "Durée", value: Formatters.duration_string(seconds: session.activeDuration), systemImage: "timer", tint: IWTheme.accent)
                    MetricColumn(title: "Temps total", value: Formatters.duration_string(seconds: session.totalDuration), systemImage: "clock", tint: IWTheme.accent)
                    MetricColumn(title: "Allure moy.", value: Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm, unitSystem: unitSystem), systemImage: "speedometer", tint: IWTheme.metricPace)
                    MetricColumn(title: "Vitesse moy.", value: Formatters.speed_string(kmh: session.avgSpeedKmh, unitSystem: unitSystem), systemImage: "gauge.with.dots.needle.50percent", tint: IWTheme.metricPace)
                    MetricColumn(title: "FC moyenne", value: bpm_string(session.avgHeartRate), systemImage: "heart.fill", tint: IWTheme.metricHeartRate)
                    MetricColumn(title: "FC max", value: bpm_string(session.maxHeartRate), systemImage: "waveform.path.ecg", tint: IWTheme.metricHeartRate)
                    MetricColumn(title: "Puissance moy.", value: watts_string(session.avgPower), systemImage: "bolt.fill", tint: IWTheme.metricPower)
                    MetricColumn(title: "Puissance max", value: watts_string(session.maxPower), systemImage: "bolt.fill", tint: IWTheme.metricPower)
                    MetricColumn(title: "Calories", value: kcal_string(session.activeEnergyKcal), systemImage: "flame.fill", tint: IWTheme.metricPace)
                    MetricColumn(title: "Pas", value: steps_string, systemImage: "figure.walk", tint: IWTheme.metricCadence)
                }
                if session.sourceDevice != HealthWorkoutImporter.sourceDevice {
                    ProvenanceLine(text: "Source : \(session.sourceDevice)")
                }
            }
        }
    }

    private var hero_distance_string: String {
        var result = Formatters.distance_string(meters: session.distanceMeters)
        if unitSystem == .imperial {
            result = Formatters.distance_string_imperial(meters: session.distanceMeters)
        }
        return result
    }

    /// Pas enregistrés (schéma v2), sinon estimation par l'analyse de foulée.
    private var steps_string: String {
        var steps = session.totalSteps
        if steps == nil, let estimated = analysis?.strides?.totalSteps {
            steps = estimated
        }
        var result = "--"
        if let steps {
            result = "\(Int(steps.rounded()))"
        }
        return result
    }

    private func bpm_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) bpm"
        }
        return result
    }

    private func kcal_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) kcal"
        }
        return result
    }

    private func watts_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) W"
        }
        return result
    }
}

// MARK: - Carte 3 : Allure / Vitesse (§4)

/// Une seule carte avec deux sélecteurs [Allure | Vitesse] × [Distance | Temps]
/// (l'axe pilote TOUS les graphiques de course). Allure par défaut, min/km,
/// axe Y inversé (rapide en haut) ; vitesse en km/h. Mêmes données valides,
/// conversion mathématique correcte, provenance affichée.
struct PaceSpeedCard: View {
    let session: RunningSession
    let data: SessionChartData
    let unitSystem: UnitSystem
    @Binding var metric: PaceSpeedMetric
    @Binding var axis: MetricChartAxis
    @Binding var cursorX: Double?
    var showsMetricPicker: Bool = true

    var body: some View {
        SectionCard(title: showsMetricPicker ? "Allure / Vitesse" : metric.label, systemImage: "speedometer", tint: IWTheme.metricPace) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                HStack(spacing: 8) {
                    if showsMetricPicker {
                    Picker("Métrique", selection: $metric) {
                        ForEach(PaceSpeedMetric.allCases) { candidate in
                            Text(candidate.label).tag(candidate)
                        }
                    }
                    .pickerStyle(.segmented)
                    }
                    Picker("Axe", selection: $axis) {
                        ForEach(MetricChartAxis.allCases) { candidate in
                            Text(candidate.label).tag(candidate)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!data.hasDistanceSamples)
                }
                if !data.hasDistanceSamples {
                    Text("Axe temps utilisé : distance trop peu échantillonnée.")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                chart_block
                ProvenanceLine(text: resolved_source.label(unitSystem: unitSystem))
            }
        }
    }

    /// Série résolue (points préparés + stats + provenance) pour la métrique choisie.
    private var resolved: (points: [MetricChartPoint], stats: ChartSeriesStats?, source: PaceSpeedSeries.Source) {
        let kmLookup = KMLookup(series: data.distanceSeries)
        return PaceSpeedSeries.resolve(session: session, metric: metric, kmLookup: kmLookup, sessionStart: session.startDate)
    }

    private var resolved_source: PaceSpeedSeries.Source {
        resolved.source
    }

    private var chart_block: some View {
        let resolved = resolved
        let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
        return IWMetricChart(
            tint: IWTheme.metricPace,
            points: resolved.points,
            stats: resolved.stats,
            axis: effectiveAxis,
            xDomain: course_x_domain(data: data, axis: effectiveAxis),
            formatValue: value_format,
            yTick: axis_tick_format,
            reversedYAxis: metric == .pace,
            unitLabel: unit_label,
            unavailableMessage: unavailable_message,
            pauseIntervals: course_pause_ranges(session)
        )
    }

    private var unit_label: String {
        var result = "min/km"
        if metric == .speed {
            if unitSystem == .imperial {
                result = "mph"
            } else {
                result = "km/h"
            }
        } else if unitSystem == .imperial {
            result = "min/mi"
        }
        return result
    }

    private var unavailable_message: String {
        var result = "Aucune allure calculable (tracé GPS insuffisant)."
        if metric == .speed {
            result = "Aucune vitesse ni allure exploitable pour cette séance."
        }
        return result
    }

    /// Valeur f(x) avec unité explicite (conversion d'affichage selon le système).
    private func value_format(_ value: Double) -> String {
        var result = "--"
        if metric == .speed {
            result = Formatters.speed_string(kmh: value, unitSystem: unitSystem)
        } else {
            result = Formatters.pace_string(sec_per_km: value, unitSystem: unitSystem)
        }
        return result
    }

    /// Graduations d'axe Y dans l'unité affichée (l'allure stockée est en s/km).
    private func axis_tick_format(_ raw: Double) -> String {
        var result = ""
        if metric == .speed {
            var displayed = raw
            if unitSystem == .imperial {
                displayed = UnitConversion.mph(from_kmh: raw)
            }
            result = "\(Int(displayed.rounded()))"
        } else if unitSystem == .imperial {
            result = Formatters.pace_tick_string(secondsPerUnit: UnitConversion.sec_per_mile(from_sec_per_km: raw), unitSystem: .imperial)
        } else {
            result = Formatters.pace_tick_string(secondsPerUnit: raw, unitSystem: .metric)
        }
        return result
    }
}

// MARK: - Carte 4 : Fréquence cardiaque (§5)

/// Carte FC indépendante : min/moyenne/max, courbe rouge, axe Distance/Temps
/// partagé, valeur bpm au point sélectionné, curseur synchronisé. La dérive de
/// FC et le découplage aérobie restent en complément.
struct HeartRateCard: View {
    let session: RunningSession
    let data: SessionChartData
    let analysis: SessionAnalysis
    let unitSystem: UnitSystem
    @Binding var axis: MetricChartAxis
    @Binding var cursorX: Double?

    var body: some View {
        SectionCard(title: "Fréquence cardiaque", systemImage: "heart.fill", tint: IWTheme.metricHeartRate) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
                IWMetricChart(
                    tint: IWTheme.metricHeartRate,
                    points: prepare_course_points(data.heartRatePoints, sessionStart: session.startDate),
                    stats: data.heartRateStats,
                    axis: effectiveAxis,
                    xDomain: course_x_domain(data: data, axis: effectiveAxis),
                    formatValue: bpm_format,
                    yTick: { "\(Int($0.rounded()))" },
                    unitLabel: "bpm",
                    unavailableMessage: "Aucune fréquence cardiaque enregistrée pendant cette séance.",
                    pauseIntervals: course_pause_ranges(session)
                )
                if let drift = analysis.drift {
                    drift_rows(drift)
                }
                ProvenanceLine(text: "HealthKit — fréquence cardiaque (\(session.heartRateSamples.count) échantillons)")
            }
        }
    }

    private func bpm_format(_ value: Double) -> String {
        "\(Int(value.rounded())) bpm"
    }

    private func drift_rows(_ drift: HRDriftCalculator.Report) -> some View {
        var basis = "vitesse/FC"
        if drift.usedPower {
            basis = "puissance/FC"
        }
        return VStack(spacing: 4) {
            DetailRow(title: "FC 1ʳᵉ moitié", value: "\(Int(drift.firstHalfHeartRateBpm.rounded())) bpm")
            DetailRow(title: "FC 2ᵉ moitié", value: "\(Int(drift.secondHalfHeartRateBpm.rounded())) bpm")
            DetailRow(title: "Dérive de FC", value: SignedPercentFormat.string(drift.heartRateDriftPercent))
            if let decoupling = drift.decouplingPercent {
                DetailRow(title: "Découplage aérobie (\(basis))", value: SignedPercentFormat.string(decoupling))
            }
            if let firstSpeed = drift.firstHalfSpeedKmh, let secondSpeed = drift.secondHalfSpeedKmh {
                DetailRow(
                    title: "Vitesse 1ʳᵉ / 2ᵉ moitié",
                    value: "\(Formatters.speed_string(kmh: firstSpeed, unitSystem: unitSystem)) / \(Formatters.speed_string(kmh: secondSpeed, unitSystem: unitSystem))"
                )
            }
            Text(drift.influenceFactors)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }
}

// MARK: - Carte 5 : Zones cardiaques (§6)

/// Carte zones réorganisée : quatre lignes par zone — (1) numéro et
/// signification, (2) bornes FC min/max configurées, (3) barre horizontale
/// colorée + pourcentage, (4) durée exacte alignée à droite. Couleurs : Z1
/// gris, Z2 bleu, Z3 vert, Z4 orange, Z5 rouge. Les cinq zones sont affichées
/// y compris à 0 % ; le pourcentage porte sur le temps classifiable ; le temps
/// sans mesure est affiché séparément.
struct HeartRateZonesCard: View {
    let session: RunningSession
    let analysis: SessionAnalysis

    var body: some View {
        SectionCard(title: "Zones cardiaques", systemImage: "gauge.with.dots.needle.67percent", tint: IWTheme.metricHeartRate) {
            if has_zone_data {
                VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    Chart(zones.filter { (session.zoneSeconds[$0.index] ?? 0) > 0 }, id: \.index) { zone in
                        SectorMark(angle: .value("Durée", session.zoneSeconds[zone.index] ?? 0),
                                   innerRadius: .ratio(0.64), angularInset: 2)
                            .foregroundStyle(IWTheme.zoneColors[min(4, max(0, zone.index - 1))])
                    }
                    .chartLegend(.hidden)
                    .frame(height: 160)
                    zone_rows
                    unclassified_note
                    if let trimp = analysis.trimp {
                        trimp_rows(trimp)
                    }
                    ProvenanceLine(text: "Bornes configurées dans l'app (\(zones.count) zones) · classification par horodatage de la FC")
                }
            } else {
                UnavailableNote(message: "Fréquence cardiaque non enregistrée pendant cette séance : zones non calculables.", systemImage: "heart")
            }
        }
    }

    private var zones: [HeartRateZone] {
        session.heartRateZones.zones
    }

    private var has_zone_data: Bool {
        var result = false
        for zone in zones {
            if (session.zoneSeconds[zone.index] ?? 0) > 0 {
                result = true
            }
        }
        return result
    }

    /// Somme du temps classifié : dénominateur des pourcentages et de l'échelle
    /// commune des barres (jamais la durée active complète).
    private var classifiedSeconds: TimeInterval {
        var result: TimeInterval = 0
        for zone in zones {
            result += session.zoneSeconds[zone.index] ?? 0
        }
        return result
    }

    /// Les cinq zones, Z1 → Z5, y compris celles à 0 %.
    private var zone_rows: some View {
        VStack(spacing: 10) {
            ForEach(zones, id: \.index) { zone in
                zone_row(zone)
            }
        }
    }

    private func zone_row(_ zone: HeartRateZone) -> some View {
        let seconds = session.zoneSeconds[zone.index] ?? 0
        let fraction = fraction_for(seconds)
        let percent = percent_for(seconds)
        let color = zone_color(zone.index)
        return VStack(alignment: .leading, spacing: 3) {
            // Ligne 1 : numéro et signification de la zone.
            HStack(spacing: 6) {
                Text("Z\(zone.index)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                Text(zone.name)
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
            }
            // Ligne 2 : bornes FC min/max configurées.
            Text(bounds_label(zone))
                .font(IWTheme.label())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textSecondary)
            // Ligne 3 : barre horizontale colorée + pourcentage.
            HStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(color.opacity(0.16))
                        Rectangle()
                            .fill(color)
                            .frame(width: max(0, proxy.size.width * fraction))
                    }
                }
                .frame(height: 10)
                .clipShape(Capsule())
                Text(percent)
                    .font(IWTheme.label())
                    .monospacedDigit()
                    .foregroundStyle(IWTheme.textSecondary)
                    .frame(width: 42, alignment: .trailing)
            }
            // Ligne 4 : durée exacte, alignée à droite.
            Text(Formatters.duration_string(seconds: seconds))
                .font(IWTheme.label())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Échelle commune : fraction du temps classifiable.
    private func fraction_for(_ seconds: TimeInterval) -> Double {
        var result = 0.0
        if classifiedSeconds > 0 {
            result = min(1, seconds / classifiedSeconds)
        }
        return result
    }

    private func percent_for(_ seconds: TimeInterval) -> String {
        var result = "0 %"
        if classifiedSeconds > 0 {
            result = "\(Formatters.number_string(seconds / classifiedSeconds * 100, decimals: 0)) %"
        }
        return result
    }

    /// Bornes configurées : borne basse = borne haute de la zone précédente + 1.
    private func bounds_label(_ zone: HeartRateZone) -> String {
        let upper = Int(zone.upperBoundBpm.rounded())
        var result = "≤ \(upper) bpm"
        var lower: Int?
        for candidate in zones {
            if candidate.index == zone.index - 1 {
                lower = Int(candidate.upperBoundBpm.rounded()) + 1
            }
        }
        if let lower {
            result = "\(lower)–\(upper) bpm"
        }
        return result
    }

    /// Couleur de la zone (Z1 gris → Z5 rouge, tokens charte IW-UI-01-C04 §6).
    private func zone_color(_ index: Int) -> Color {
        var color = IWTheme.zoneCardColors[0]
        if index >= 1 && index <= IWTheme.zoneCardColors.count {
            color = IWTheme.zoneCardColors[index - 1]
        }
        return color
    }

    /// Temps actif non classifiable (aucun échantillon FC) : affiché, jamais masqué.
    private var unclassified_note: some View {
        let unclassified = max(0, session.activeDuration - classifiedSeconds)
        return Group {
            if unclassified > 5 {
                Text("\(Formatters.duration_string(seconds: unclassified)) sans mesure de FC (non classifiable).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    /// Charge TRIMP par zone (estimation Banister, non médicale).
    private func trimp_rows(_ trimp: TrimpCalculator.Report) -> some View {
        VStack(spacing: 4) {
            DetailRow(title: "TRIMP total", value: Formatters.number_string(trimp.totalTrimp, decimals: 0))
            if let perKm = trimp.trimpPerKm {
                DetailRow(title: "TRIMP / km", value: Formatters.number_string(perKm, decimals: 1))
            }
            if let perMinute = trimp.trimpPerMinute {
                DetailRow(title: "TRIMP / min active", value: Formatters.number_string(perMinute, decimals: 2))
            }
            ForEach(trimp_zones, id: \.index) { entry in
                DetailRow(title: "TRIMP zone \(entry.index)", value: Formatters.number_string(entry.value, decimals: 0))
            }
            Text("Estimation de charge cardiovasculaire (Banister) : pas une valeur médicale.")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }

    private var trimp_zones: [(index: Int, value: Double)] {
        var result: [(index: Int, value: Double)] = []
        if let trimp = analysis.trimp {
            for zone in zones {
                if let value = trimp.trimpByZone[zone.index] {
                    result.append((zone.index, value))
                }
            }
        }
        return result.sorted { $0.index < $1.index }
    }
}

// MARK: - Carte 7 : Cadence (§8)

/// Carte cadence : courbe spm dérivée par FENÊTRES DE 60 S sur les pas cumulés
/// (pas/minute réels ; pauses interrompues ; aucun pic par division sur
/// intervalle court). Min/moyenne/max, axe Distance/Temps partagé, curseur
/// synchronisé. Jamais présentée comme une mesure directe.
struct CadenceCard: View {
    let session: RunningSession
    let data: SessionChartData
    let analysis: SessionAnalysis
    @Binding var axis: MetricChartAxis
    @Binding var cursorX: Double?

    var body: some View {
        SectionCard(title: "Cadence (pas/min)", systemImage: "shoeprints.fill", tint: IWTheme.metricCadence) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
                IWMetricChart(
                    tint: IWTheme.metricCadence,
                    points: prepare_course_points(data.cadencePoints, sessionStart: session.startDate),
                    stats: data.cadenceStats,
                    axis: effectiveAxis,
                    xDomain: course_x_domain(data: data, axis: effectiveAxis),
                    formatValue: { "\(Int($0.rounded())) pas/min" },
                    yTick: { "\(Int($0.rounded()))" },
                    unitLabel: "pas/min",
                    unavailableMessage: "Aucune cadence calculable pour cette séance (pas de pas ni de longueur de pas).",
                            pauseIntervals: course_pause_ranges(session), pointCloud: true
                )
                stride_rows
                ProvenanceLine(text: "Dérivée par fenêtres de 60 s sur les pas cumulés HealthKit (pas/minute réels, pauses interrompues) — estimation documentée, jamais présentée comme mesure directe")
            }
        }
    }

    /// Extrêmes de cadence issus de l'analyse de foulée (si disponible).
    private var stride_rows: some View {
        VStack(spacing: 4) {
            if let strides = analysis.strides, let minCadence = strides.minCadenceSpm, let maxCadence = strides.maxCadenceSpm {
                DetailRow(title: "Cadence min / max (foulée)", value: "\(Int(minCadence.rounded())) / \(Int(maxCadence.rounded())) spm")
            }
        }
    }
}

// MARK: - Carte 8 : Puissance (§7)

/// Carte puissance : min/moyenne/max en W, courbe violette, axe Distance/Temps
/// partagé, valeur au curseur — uniquement si la source a réellement enregistré
/// runningPower (jamais inventée).
struct PowerCard: View {
    let session: RunningSession
    let data: SessionChartData
    @Binding var axis: MetricChartAxis
    @Binding var cursorX: Double?

    var body: some View {
        SectionCard(title: "Puissance (W)", systemImage: "bolt.fill", tint: IWTheme.metricPower) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
                IWMetricChart(
                    tint: IWTheme.metricPower,
                    points: prepare_course_points(data.powerPoints, sessionStart: session.startDate),
                    stats: data.powerStats,
                    axis: effectiveAxis,
                    xDomain: course_x_domain(data: data, axis: effectiveAxis),
                    formatValue: { "\(Int($0.rounded())) W" },
                    yTick: { "\(Int($0.rounded()))" },
                    unitLabel: "W",
                    unavailableMessage: "Aucune puissance enregistrée pour cette séance (runningPower absent de la source).",
                    pauseIntervals: course_pause_ranges(session)
                )
                ProvenanceLine(text: "HealthKit — puissance de course (runningPower, \(session.powerSamples.count) échantillons)")
            }
        }
    }
}

// MARK: - Carte 9 : Biomécanique (§9)

/// Carte biomécanique : la longueur de pas est affichée avec DEUX courbes
/// alignées (longueur m + allure min/km) partageant le même axe X et le même
/// curseur — deux axes Y distincts, jamais fusionnés, corrélation visuelle
/// seulement. Pas, oscillation verticale et contact au sol conservés.
struct BiomechanicsCard: View {
    let session: RunningSession
    let data: SessionChartData
    let analysis: SessionAnalysis
    let unitSystem: UnitSystem
    @Binding var axis: MetricChartAxis
    @Binding var cursorX: Double?

    var body: some View {
        SectionCard(title: "Biomécanique", systemImage: "figure.walk.motion", tint: IWTheme.metricCadence) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                stride_pace_block
                bio_block(
                    title: "Pas (cumulés)",
                    icon: "figure.walk",
                    points: prepare_course_points(data.stepCountPoints, sessionStart: session.startDate),
                    stats: nil,
                    format: { "\(Int($0.rounded()))" },
                    unit: "pas",
                    unavailable: "Aucune série de pas enregistrée."
                )
                bio_block(
                    title: "Oscillation verticale",
                    icon: "arrow.up.arrow.down",
                    points: prepare_course_points(data.verticalOscillationCmPoints, sessionStart: session.startDate),
                    stats: data.verticalOscillationCmStats,
                    format: { Formatters.number_string($0, decimals: 1) + " cm" },
                    unit: "cm",
                    unavailable: "Non fournie par la source pour cette séance."
                )
                bio_block(
                    title: "Contact au sol",
                    icon: "hand.tap",
                    points: prepare_course_points(data.groundContactMsPoints, sessionStart: session.startDate),
                    stats: data.groundContactMsStats,
                    format: { "\(Int($0.rounded())) ms" },
                    unit: "ms",
                    unavailable: "Non fournie par la source pour cette séance."
                )
                if let steps = session.totalSteps, steps.isFinite, steps >= 0 {
                    DetailRow(title: "Total des pas", value: Formatters.number_string(steps, decimals: 0))
                }
                stride_analysis_rows
                Text("Balance gauche/droite : non fournie par les capteurs Apple (indisponible).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
                ProvenanceLine(text: "HealthKit — types de course (runningStrideLength, stepCount, runningVerticalOscillation, runningGroundContactTime)")
            }
        }
    }

    /// Longueur de pas + allure : deux graphiques superposés visuellement
    /// alignés (même axe X, même domaine, même curseur partagé), chaque courbe
    /// sur son propre axe Y identifié ; les deux valeurs sont lues au point
    /// sélectionné.
    private var stride_pace_block: some View {
        let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
        let domain = course_x_domain(data: data, axis: effectiveAxis)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "ruler")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IWTheme.metricCadence)
                Text("Longueur de pas + allure")
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
            }
            if data.strideLengthPoints.isEmpty {
                UnavailableNote(message: "Longueur de pas non fournie par la source pour cette séance.", systemImage: "ruler")
            } else {
                IWMetricChart(
                    tint: IWTheme.metricCadence,
                    points: prepare_course_points(data.strideLengthPoints, sessionStart: session.startDate),
                    stats: data.strideLengthStats,
                    axis: effectiveAxis,
                    xDomain: domain,
                    formatValue: { Formatters.number_string($0, decimals: 2) + " m" },
                    yTick: { Formatters.number_string($0, decimals: 1) },
                    unitLabel: "Longueur (m)",
                    unavailableMessage: "Longueur de pas non fournie par la source pour cette séance.",
                    pauseIntervals: course_pause_ranges(session), pointCloud: true
                )
            }
            if data.pacePoints.isEmpty {
                UnavailableNote(message: "Allure non calculable (tracé GPS insuffisant).", systemImage: "speedometer")
            } else {
                IWMetricChart(
                    tint: IWTheme.metricPace,
                    points: prepare_course_points(data.pacePoints, sessionStart: session.startDate),
                    stats: data.paceStats,
                    axis: effectiveAxis,
                    xDomain: domain,
                    formatValue: { Formatters.pace_string(sec_per_km: $0, unitSystem: unitSystem) },
                    yTick: { Formatters.pace_tick_string(secondsPerUnit: $0, unitSystem: unitSystem) },
                    reversedYAxis: true,
                    unitLabel: pace_unit_label,
                    unavailableMessage: "Allure non calculable (tracé GPS insuffisant).",
                    pauseIntervals: course_pause_ranges(session), pointCloud: true
                )
            }
            Text("Deux courbes, deux axes Y distincts : corrélation visuelle, jamais causalité.")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }

    /// Unité de l'allure selon le système d'unités (min/km ou min/mi).
    private var pace_unit_label: String {
        var result = "Allure (min/km)"
        if unitSystem == .imperial {
            result = "Allure (min/mi)"
        }
        return result
    }

    /// Bloc métrique biomécanique : min/moyenne/max (ou total) + courbe, ou
    /// indisponibilité explicite.
    private func bio_block(title: String, icon: String, points: [MetricChartPoint], stats: ChartSeriesStats?, format: @escaping (Double) -> String, unit: String, unavailable: String) -> some View {
        let effectiveAxis = effective_course_axis(requested: axis, hasDistanceSeries: data.hasDistanceSamples)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IWTheme.metricCadence)
                Text(title)
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
            }
            IWMetricChart(
                tint: IWTheme.metricCadence,
                points: points,
                stats: stats,
                axis: effectiveAxis,
                xDomain: course_x_domain(data: data, axis: effectiveAxis),
                formatValue: format,
                yTick: nil,
                unitLabel: unit,
                unavailableMessage: unavailable
            )
        }
    }

    /// Complément de l'analyse de foulée : longueur de foulée complète (2 pas)
    /// et valeurs estimées quand la série HealthKit correspondante est absente.
    private var stride_analysis_rows: some View {
        VStack(spacing: 4) {
            if let strides = analysis.strides {
                if let stepLength = strides.avgStepLengthM, data.strideLengthPoints.isEmpty {
                    DetailRow(title: "Longueur moyenne du pas (foulée)", value: "\(Formatters.number_string(stepLength, decimals: 2)) m")
                }
                if let strideLength = strides.avgStrideLengthM {
                    DetailRow(title: "Longueur moyenne de foulée (2 pas)", value: "\(Formatters.number_string(strideLength, decimals: 2)) m")
                }
                if let steps = strides.totalSteps, data.stepCountPoints.count < 2 {
                    DetailRow(title: session.stepCountSource == .healthKit ? "Pas (HealthKit)" : "Pas (estimation)", value: "\(Int(steps.rounded()))")
                }
            }
        }
    }
}

// MARK: - Carte 10 : Altimétrie (§10)

/// Carte altimétrie : D+/D− avec PROVENANCE (métadonnées HealthKit en priorité
/// absolue, ou calcul GPS documenté — jamais l'inverse), altitudes min/max,
/// départ/arrivée, profil et pentes.
struct ElevationCard: View {
    let analysis: SessionAnalysis
    @State private var selectedKm: Double?

    var body: some View {
        SectionCard(title: "Altimétrie", systemImage: "mountain.2", tint: IWTheme.metricElevation) {
            if let elevation = analysis.elevation {
                VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                        MetricColumn(title: "D+ positif", value: elevation.positiveElevationAvailable == false ? "—" : "+\(Formatters.number_string(elevation.positiveElevationM, decimals: 0)) m", systemImage: "arrow.up.right", tint: IWTheme.metricElevation)
                        MetricColumn(title: "D− négatif", value: elevation.negativeElevationAvailable == false ? "—" : "−\(Formatters.number_string(elevation.negativeElevationM, decimals: 0)) m", systemImage: "arrow.down.right", tint: IWTheme.metricElevation)
                        MetricColumn(title: "Alt. min / max", value: altitude_min_max(elevation), systemImage: "mountain.2", tint: IWTheme.metricElevation)
                    }
                    if !elevation.profile.isEmpty {
                        elevation_profile(elevation)
                        if let selectedKm, let point = elevation.profile.min(by: {
                            abs($0.distanceAlongTrackM / 1000 - selectedKm) < abs($1.distanceAlongTrackM / 1000 - selectedKm)
                        }) {
                            Text("\(Formatters.number_string(point.distanceAlongTrackM / 1000, decimals: 2)) km · \(Formatters.number_string(point.elevationM, decimals: 2)) m")
                                .font(.caption.monospacedDigit()).foregroundStyle(IWTheme.metricElevation)
                        }
                    } else {
                        UnavailableNote(message: "Profil indisponible (aucune altitude GPS exploitable).", systemImage: "mountain.2")
                    }
                    elevation_rows(elevation)
                    ProvenanceLine(text: elevation_source_text(elevation))
                }
            } else {
                UnavailableNote(message: "Profil altimétrique indisponible pour cette séance.", systemImage: "mountain.2")
            }
        }
    }

    /// Profil (surface + ligne), axe distance (km).
    @ViewBuilder
    private func elevation_profile(_ elevation: ElevationAnalyzer.Report) -> some View {
        if let domain = profile_y_domain(elevation) {
            // Altitude constante : domaine Y élargi (assertion Charts sur un
            // domaine dégénéré à une seule valeur).
            profile_chart(elevation).chartYScale(domain: domain)
        } else {
            profile_chart(elevation)
        }
    }

    private func profile_chart(_ elevation: ElevationAnalyzer.Report) -> some View {
        let profileEnd = elevation.profile.map(\.distanceAlongTrackM).max() ?? 0
        let sessionEnd = analysis.distanceSamples.map(\.value).filter { $0.isFinite }.max() ?? 0
        let end = max(0.001, max(profileEnd, sessionEnd) / 1000)
        let selected = selectedKm.flatMap { km in
            elevation.profile.min { abs($0.distanceAlongTrackM / 1000 - km) < abs($1.distanceAlongTrackM / 1000 - km) }
        }
        return Chart {
            ForEach(elevation.profile, id: \.distanceAlongTrackM) { point in
                AreaMark(x: .value("Distance (km)", point.distanceAlongTrackM / 1000),
                         y: .value("Altitude (m)", point.elevationM))
                    .foregroundStyle(IWTheme.metricElevation.opacity(0.15))
                LineMark(x: .value("Distance (km)", point.distanceAlongTrackM / 1000),
                         y: .value("Altitude (m)", point.elevationM))
                    .foregroundStyle(IWTheme.metricElevation)
            }
            if let selected {
                RuleMark(x: .value("Sélection", selected.distanceAlongTrackM / 1000))
                    .foregroundStyle(IWTheme.textSecondary)
                PointMark(x: .value("Distance", selected.distanceAlongTrackM / 1000),
                          y: .value("Altitude", selected.elevationM))
                    .foregroundStyle(IWTheme.metricElevation)
            }
        }
        .chartXScale(domain: 0...end)
        .selectable_metric_chart($selectedKm) { x in
            elevation.profile.min { abs($0.distanceAlongTrackM / 1000 - x) < abs($1.distanceAlongTrackM / 1000 - x) }.map { $0.distanceAlongTrackM / 1000 }
        }
        .chartXAxis {
            AxisMarks(values: WorkoutChartTicks.values(total: end, distance: true)) { _ in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel().font(.system(size: 10))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { _ in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel().font(.system(size: 10))
            }
        }
        .frame(height: 190)
    }

    /// Domaine Y du profil : ±1 m quand l'altitude est parfaitement constante.
    private func profile_y_domain(_ elevation: ElevationAnalyzer.Report) -> ClosedRange<Double>? {
        var result: ClosedRange<Double>?
        if let minM = elevation.minElevationM, let maxM = elevation.maxElevationM, minM == maxM {
            result = (minM - 1)...(maxM + 1)
        }
        return result
    }

    private func altitude_min_max(_ elevation: ElevationAnalyzer.Report) -> String {
        var result = "--"
        if let minM = elevation.minElevationM, let maxM = elevation.maxElevationM {
            result = "\(Formatters.number_string(minM, decimals: 0)) / \(Formatters.number_string(maxM, decimals: 0)) m"
        }
        return result
    }

    private func elevation_rows(_ elevation: ElevationAnalyzer.Report) -> some View {
        var netLabel = ""
        var hasNet = false
        if let net = elevation.netElevationM {
            hasNet = true
            var sign = ""
            if net >= 0 {
                sign = "+"
            }
            netLabel = "\(sign)\(Formatters.number_string(net, decimals: 0)) m"
        }
        return VStack(spacing: 4) {
            if hasNet {
                DetailRow(title: "Dénivelé net", value: netLabel)
            }
            if let start = elevation.startElevationM, let end = elevation.endElevationM {
                DetailRow(title: "Altitude départ / arrivée", value: "\(Formatters.number_string(start, decimals: 0)) m / \(Formatters.number_string(end, decimals: 0)) m")
            }
            if let slope = elevation.meanSlope {
                DetailRow(title: "Pente moyenne", value: "\(Formatters.number_string(slope * 100, decimals: 1)) %")
            }
            if let uphill = elevation.maxUphillSlope {
                DetailRow(title: "Plus forte montée", value: "+\(Formatters.number_string(uphill * 100, decimals: 1)) %")
            }
            if elevation.uphillDistanceM + elevation.downhillDistanceM + elevation.flatDistanceM > 0 {
                DetailRow(title: "Distance montée / descente / plat", value: "\(Formatters.number_string(elevation.uphillDistanceM, decimals: 0)) / \(Formatters.number_string(elevation.downhillDistanceM, decimals: 0)) / \(Formatters.number_string(elevation.flatDistanceM, decimals: 0)) m")
            }
        }
    }

    /// Provenance du dénivelé : métadonnées HealthKit (priorité absolue)
    /// ou calcul GPS documenté (repli).
    private func elevation_source_text(_ elevation: ElevationAnalyzer.Report) -> String {
        var result = "Dénivelé calculé depuis le tracé GPS (estimation documentée, deadband \(Int(ElevationAnalyzer.deadbandMeters)) m)"
        if elevation.elevationSource == .healthKit {
            result = "Dénivelé déclaré par la source (métadonnées HealthKit de l'activité) ; profil et pentes depuis le tracé GPS"
        }
        if elevation.elevationSource == .calculated || elevation.elevationSource == .unavailable {
            result = elevation.trace.limitations ?? "Dénivelé indisponible"
        }
        return result
    }
}

// MARK: - Carte 11 : VO2max

/// Carte VO2max : valeur connue à la date de la séance, source et nature
/// (estimation de la source pour l'activité, ou mesure réelle).
struct Vo2maxCard: View {
    let session: RunningSession

    var body: some View {
        SectionCard(title: "VO2max", systemImage: "lungs.fill", tint: IWTheme.metricPower) {
            if let vo2max = session.vo2maxAtDate {
                VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Formatters.number_string(vo2max.valueMlPerKgMin, decimals: 1))
                            .font(IWTheme.heroValue())
                            .foregroundStyle(IWTheme.metricPower)
                        Text("mL/(kg·min)")
                            .font(IWTheme.label())
                            .foregroundStyle(IWTheme.textSecondary)
                    }
                    ProvenanceLine(text: "Valeur Santé du \(vo2max.sampleDate.formatted(date: .abbreviated, time: .shortened)) · source : \(vo2max.source)")
                }
            } else {
                UnavailableNote(message: "Aucun VO2max connu à la date de cette séance.", systemImage: "lungs")
            }
        }
    }
}

// MARK: - Carte 12 : Météo (§12)

/// Carte météo : observations de la séance avec PROVENANCE par donnée
/// (enregistrée par iWorkout / métadonnées Santé / archive Open-Meteo),
/// complétion champ par champ datée, tous les champs disponibles et vent relatif.
/// Jamais la météo actuelle à la place d'une météo historique.
struct WeatherCard: View {
    let session: RunningSession
    let analysis: SessionAnalysis

    var body: some View {
        SectionCard(title: "Météo", systemImage: "cloud.sun", tint: IWTheme.accent) {
            if session.weather.isEmpty {
                UnavailableNote(message: "Aucune observation météo ni archive récupérée pour cette séance (jamais la météo actuelle à la place).", systemImage: "cloud")
            } else {
                VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    ForEach(weather_entries) { entry in
                        weather_block(entry.snapshot, index: entry.id)
                    }
                    wind_rows
                }
            }
        }
    }

    private struct WeatherEntry: Identifiable {
        let id: Int
        let snapshot: WeatherSnapshot
    }

    private var weather_entries: [WeatherEntry] {
        var result: [WeatherEntry] = []
        for (index, snapshot) in session.weather.enumerated() {
            result.append(WeatherEntry(id: index, snapshot: snapshot))
        }
        return result
    }

    private func weather_block(_ weather: WeatherSnapshot, index: Int) -> some View {
        let now = Date()
        let ageLabel = WeatherPresentation.age_label(fetched_at: weather.fetchedAt, now: now)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: weather.symbolName)
                    .font(.title2)
                    .foregroundStyle(.yellow)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Formatters.number_string(weather.temperatureCelsius, decimals: 0))°C")
                        .font(IWTheme.cardValue())
                        .monospacedDigit()
                        .foregroundStyle(IWTheme.textPrimary)
                    Text("ressenti \(Formatters.number_string(weather.apparentTemperatureCelsius, decimals: 0))°C")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                Spacer()
                Text(ageLabel)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                weather_column("Humidité", value: humidity_string(weather.humidity), icon: "humidity")
                weather_column("Vent", value: wind_string(weather.windSpeedMs), icon: "wind")
                weather_column("Rafales", value: gust_string(weather.windGustMs), icon: "wind.circle")
            }
            HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                weather_column("Direction", value: direction_string(weather.windFromDegrees), icon: "location.north")
                weather_column("Pression", value: pressure_string(weather.pressureHpa), icon: "gauge.medium")
                weather_column("Précipitations", value: precipitation_string(weather.precipitationIntensityMmH), icon: "cloud.rain")
            }
            weather_column("Indice UV", value: uv_string(weather.uvIndex), icon: "sun.max")
            ProvenanceLine(text: provenance_text(weather))
            if index > 0 {
                Text("Observation \(index + 1) (position de la séance — pas une mesure locale).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    /// Source + date d'observation + mention de la complétion champ par champ
    /// (IW-UI-01-C04 §12) quand elle a eu lieu.
    private func provenance_text(_ weather: WeatherSnapshot) -> String {
        var result = "\(weather.source.label) · observation du \(Self.observedDateFormatter.string(from: weather.observedAt))"
        if let backfilledAt = weather.archiveBackfilledAt {
            result = result + " · champs manquants complétés depuis l'archive Open-Meteo le \(Self.observedDateFormatter.string(from: backfilledAt))"
        }
        return result
    }

    private func weather_column(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
            Text(value)
                .font(IWTheme.labelMedium())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func humidity_string(_ humidity: Double?) -> String {
        var result = "--"
        if let humidity {
            result = "\(Formatters.number_string(humidity * 100, decimals: 0)) %"
        }
        return result
    }

    private func uv_string(_ uvIndex: Double?) -> String {
        var result = "--"
        if let uvIndex {
            result = Formatters.number_string(uvIndex, decimals: 0)
        }
        return result
    }

    private func wind_string(_ windSpeedMs: Double?) -> String {
        var result = "--"
        if let windSpeedMs {
            result = "\(Formatters.number_string(WindMath.kmh(from_ms: windSpeedMs), decimals: 0)) km/h"
        }
        return result
    }

    private func gust_string(_ windGustMs: Double?) -> String {
        var result = "--"
        if let windGustMs, windGustMs > 0 {
            result = "\(Formatters.number_string(WindMath.kmh(from_ms: windGustMs), decimals: 0)) km/h"
        }
        return result
    }

    private func direction_string(_ windFromDegrees: Double?) -> String {
        var result = "--"
        if let windFromDegrees {
            result = WindMath.cardinal_name(windFromDegrees)
        }
        return result
    }

    private func pressure_string(_ pressureHpa: Double?) -> String {
        var result = "--"
        if let pressureHpa {
            result = "\(Formatters.number_string(pressureHpa, decimals: 0)) hPa"
        }
        return result
    }

    private func precipitation_string(_ mmPerHour: Double?) -> String {
        var result = "--"
        if let mmPerHour, mmPerHour > 0 {
            result = "\(Formatters.number_string(mmPerHour, decimals: 1)) mm/h"
        }
        return result
    }

    /// Vent relatif par observation (composante axiale, cap lissé GPS).
    private var wind_rows: some View {
        VStack(spacing: 4) {
            ForEach(analysis.wind?.samples ?? [], id: \.timestamp) { sample in
                wind_sample_row(sample)
            }
            if let trace = analysis.wind?.trace, trace.sampleCount > 0 {
                Text("Vent relatif : composante dans l'axe du déplacement (> 0 = favorable). Cap lissé des points GPS fiables.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    /// Ligne d'un échantillon de vent relatif ; la couleur signale favorable (vert) ou défavorable (rouge).
    private func wind_sample_row(_ sample: WindSample) -> some View {
        var hasAlong = false
        var alongText = ""
        var alongColor = IWTheme.textSecondary
        if let along = sample.alongMs {
            hasAlong = true
            var sign = ""
            if along > 0 {
                sign = "+"
            }
            if along >= 0 {
                alongColor = IWTheme.metricElevation
            } else {
                alongColor = IWTheme.metricHeartRate
            }
            alongText = "\(sign)\(Formatters.number_string(along, decimals: 1)) m/s axial"
        }
        return HStack {
            Text(Self.windDateFormatter.string(from: sample.timestamp))
                .foregroundStyle(IWTheme.textSecondary)
            Spacer()
            Text(sample.label)
                .foregroundStyle(IWTheme.textPrimary)
            if hasAlong {
                Text(alongText)
                    .foregroundStyle(alongColor)
            }
        }
        .font(IWTheme.label())
        .monospacedDigit()
    }

    private static let observedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()

    private static let windDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

// MARK: - Cartes 13 / 14 : Sommeil précédent / suivant

/// Carte de nuit complète (IW-UI-01-C02) : synthèse (date, endormissement,
/// réveil, durée), hypnogramme sur vrais intervalles avec sélection interactive,
/// répartition par stade + réveils, mesures nocturnes avec graphique.
struct SleepNightCard: View {
    let title: String
    let systemImage: String
    let detail: NightDetail?
    let isWindowClosed: Bool
    /// Message affiché quand la fenêtre est fermée mais qu'aucun épisode n'a été trouvé.
    let noEpisodeMessage: String
    /// Récupération (carte « nuit suivante » uniquement) : écarts aux baselines.
    var recoveryReport: RecoveryReport? = nil
    let onRefresh: () -> Void

    @State private var selectedMeasure: NightMeasure = .heartRate

    enum NightMeasure: String, CaseIterable, Identifiable {
        case heartRate = "FC"
        case hrv = "HRV"
        case respiration = "Respi"
        case spo2 = "SpO2"
        case wristTemperature = "T° poignet"

        var id: String { rawValue }
    }

    var body: some View {
        SectionCard(title: title, systemImage: systemImage, tint: IWTheme.accent) {
            if let detail {
                night_content(detail)
            } else if isWindowClosed {
                VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                    UnavailableNote(message: noEpisodeMessage, systemImage: systemImage)
                    Button {
                        onRefresh()
                    } label: {
                        Label("Recalculer cette nuit (données Santé)", systemImage: "arrow.clockwise")
                            .font(IWTheme.labelMedium())
                            .foregroundStyle(IWTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                    }
                }
            } else {
                UnavailableNote(message: "La fenêtre de recherche de cette nuit n'est pas encore fermée ; elle sera calculée automatiquement plus tard.", systemImage: "moon.zzz")
            }
        }
    }

    private func night_content(_ detail: NightDetail) -> some View {
        let report = detail.report
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            summary_rows(report)
            HypnogramChart(segments: detail.segments, episodeStart: report.episodeStart, episodeEnd: report.episodeEnd)
            distribution_rows(detail)
            measures_block(detail)
            ProvenanceLine(text: "Source : \(report.sourceName) · tendances, jamais un diagnostic")
            recovery_block
        }
    }

    /// Écarts aux niveaux habituels (baselines 7/28 nuits) — tendances.
    @ViewBuilder
    private var recovery_block: some View {
        if let report = recoveryReport {
            VStack(spacing: 4) {
                if let deviation = report.hrDeviation7DaysPercent, let baseline = report.baselineHR7DaysBpm {
                    DetailRow(title: "FC nocturne vs 7 nuits", value: "\(SignedPercentFormat.string(deviation)) (base \(Int(baseline.rounded())) bpm)")
                }
                if let deviation = report.hrDeviation28DaysPercent, let baseline = report.baselineHR28DaysBpm {
                    DetailRow(title: "FC nocturne vs 28 nuits", value: "\(SignedPercentFormat.string(deviation)) (base \(Int(baseline.rounded())) bpm)")
                }
                if let deviation = report.hrvDeviation7DaysPercent, let baseline = report.baselineHRV7DaysMs {
                    DetailRow(title: "HRV vs 7 nuits", value: "\(SignedPercentFormat.string(deviation)) (base \(Int(baseline.rounded())) ms)")
                }
                ForEach(report.otherNights, id: \.start) { episode in
                    DetailRow(
                        title: "Autre nuit (\(Self.nightDateFormatter.string(from: episode.start)))",
                        value: Formatters.duration_string(seconds: episode.duration)
                    )
                }
                Text("Tendances de récupération : le stress, l'alcool, la maladie, la chaleur et d'autres facteurs influencent ces mesures. Jamais un diagnostic.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    /// Synthèse : date, endormissement, réveil, durée totale.
    private func summary_rows(_ report: SleepRecoveryMath.NightReport) -> some View {
        VStack(spacing: 4) {
            DetailRow(title: "Nuit du", value: Self.dateFormatter.string(from: report.episodeStart))
            DetailRow(title: "Début de l’épisode", value: Self.timeFormatter.string(from: report.episodeStart))
            DetailRow(title: "Fin de l’épisode", value: Self.timeFormatter.string(from: report.episodeEnd))
            DetailRow(title: "Sommeil mesuré", value: Formatters.duration_string(seconds: report.totalSleepSeconds))
        }
    }

    /// Les intervalles contigus d'un même stade forment une seule phase.
    private func phase_intervals(_ stage: String, detail: NightDetail) -> [DateInterval] {
        let segments = detail.segments.filter { $0.stageName == stage && $0.end > $0.start }
            .sorted { $0.start < $1.start }
        var result: [DateInterval] = []
        for segment in segments {
            if let last = result.last, segment.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, segment.end))
            } else {
                result.append(DateInterval(start: segment.start, end: segment.end))
            }
        }
        return result
    }

    private func distribution_rows(_ detail: NightDetail) -> some View {
        let stages = [("éveillé", "Éveil", Color(red: 1, green: 0.46, blue: 0.38)),
                      ("paradoxal", "Sommeil paradoxal", Color(red: 0, green: 0.72, blue: 0.84)),
                      ("essentiel", "Lent", Color(red: 0, green: 0.52, blue: 1)),
                      ("profond", "Profond", Color(red: 0.20, green: 0.20, blue: 0.66)),
                      ("non spécifié", "Non spécifié", Color.gray),
                      ("indéterminé", "Indéterminé", Color.gray)]
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(stages, id: \.0) { stage in
                let intervals = phase_intervals(stage.0, detail: detail)
                if !intervals.isEmpty {
                    let duration = intervals.reduce(0.0) { $0 + $1.duration }
                    DisclosureGroup {
                        ForEach(intervals.indices, id: \.self) { index in
                            let interval = intervals[index]
                            DetailRow(title: "\(index + 1). \(Self.timeFormatter.string(from: interval.start)) – \(Self.timeFormatter.string(from: interval.end))",
                                      value: Formatters.duration_string(seconds: interval.duration))
                        }
                    } label: {
                        HStack {
                            Text(stage.1).foregroundStyle(stage.2)
                            Spacer()
                            Text("\(intervals.count) · \(Formatters.duration_string(seconds: duration))")
                                .monospacedDigit()
                        }
                    }
                }
            }
            DetailRow(title: "Score de sommeil Apple", value: "Indisponible via HealthKit")
        }
    }

    private func percent(_ seconds: Double, _ total: TimeInterval) -> String {
        var result = "0 %"
        if total > 0 {
            result = "\(Formatters.number_string(seconds / total * 100, decimals: 0)) %"
        }
        return result
    }

    /// Mesures nocturnes : sélection FC/HRV/respiration/SpO2/T° poignet,
    /// min/max/moyenne + graphique (vides si non mesurés).
    private func measures_block(_ detail: NightDetail) -> some View {
        let (series, unit, format) = measure_series(detail)
        return VStack(alignment: .leading, spacing: 6) {
            Picker("Mesure", selection: $selectedMeasure) {
                ForEach(NightMeasure.allCases) { measure in
                    Text(measure.rawValue).tag(measure)
                }
            }
            .pickerStyle(.segmented)
            if series.isEmpty {
                UnavailableNote(message: "\(selectedMeasure.rawValue) : non mesurée pendant cette nuit.", systemImage: "waveform.path.ecg")
            } else {
                StatChipsRow(
                    stats: [
                        (label: "Min", value: chip(series.map(\.value).min(), format: format)),
                        (label: "Moyenne", value: chip(series.map(\.value).mean_or_nil(), format: format)),
                        (label: "Max", value: chip(series.map(\.value).max(), format: format))
                    ]
                )
                measure_chart(series, unit: unit)
            }
        }
    }

    /// Courbe de mesure nocturne ; domaine Y explicite élargi si toutes les
    /// valeurs sont identiques (assertion Charts sur domaine dégénéré).
    @ViewBuilder
    private func measure_chart(_ series: [MetricSample], unit: String) -> some View {
        let base = Chart(series, id: \.timestamp) { sample in
            LineMark(x: .value("Heure", sample.timestamp), y: .value(unit, sample.value))
                .foregroundStyle(IWTheme.accent)
                .interpolationMethod(.monotone)
        }
        .selectable_date_metric_chart(series) { Formatters.number_string($0, decimals: 1) + " " + unit }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(.system(size: 10))
            }
        }
        .frame(height: 110)
        if let domain = constant_series_domain(series) {
            base.chartYScale(domain: domain)
        } else {
            base.chartYScale(domain: .automatic(includesZero: false))
        }
    }

    /// Domaine à deux bornes quand la série est parfaitement constante.
    private func constant_series_domain(_ series: [MetricSample]) -> ClosedRange<Double>? {
        var result: ClosedRange<Double>?
        if let first = series.first {
            var isConstant = true
            for sample in series {
                if sample.value != first.value {
                    isConstant = false
                    break
                }
            }
            if isConstant {
                let padding = max(1.0, abs(first.value) * 0.05)
                result = (first.value - padding)...(first.value + padding)
            }
        }
        return result
    }

    private func measure_series(_ detail: NightDetail) -> (samples: [MetricSample], unit: String, format: (Double) -> String) {
        var samples: [MetricSample] = []
        var unit = ""
        var format: (Double) -> String = { _ in "--" }
        if selectedMeasure == .heartRate {
            samples = detail.heartRateSamples
            unit = "bpm"
            format = { "\(Int($0.rounded())) bpm" }
        } else if selectedMeasure == .hrv {
            samples = detail.hrvSdnnSamples
            unit = "ms"
            format = { "\(Int($0.rounded())) ms" }
        } else if selectedMeasure == .respiration {
            samples = detail.respiratoryRateSamples
            unit = "/min"
            format = { "\(Formatters.number_string($0, decimals: 0)) /min" }
        } else if selectedMeasure == .spo2 {
            samples = detail.spo2Samples
            unit = "%"
            format = { "\(Formatters.number_string($0, decimals: 0)) %" }
        } else {
            samples = detail.wristTemperatureCelsiusSamples
            unit = "°C"
            format = { Formatters.number_string($0, decimals: 1) + " °C" }
        }
        return (samples, unit, format)
    }

    private func chip(_ value: Double?, format: (Double) -> String) -> String {
        var result = "--"
        if let value {
            result = format(value)
        }
        return result
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let nightDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM · HH:mm"
        return formatter
    }()
}

private extension Array where Element == Double {
    /// Moyenne simple (nil si vide) — utilisée pour les indicateurs nocturnes.
    func mean_or_nil() -> Double? {
        var result: Double?
        if !isEmpty {
            result = reduce(0, +) / Double(count)
        }
        return result
    }
}

// MARK: - Hypnogramme

/// Hypnogramme : RectangleMark sur les VRAIS intervalles de sommeil, 4 rangées
/// (éveil, paradoxal, lent, profond), légende et sélection interactive.
/// Les stades non classifiés (« au lit », « non spécifié ») restent visibles
/// en gris sur la rangée éveil : aucun stade n'est inventé.
struct HypnogramChart: View {
    let segments: [SleepRecoveryMath.SleepSegment]
    let episodeStart: Date
    let episodeEnd: Date

    @State private var selectedMinute: Double?

    /// Ordre des rangées (haut → bas).
    private static let rowOrder = ["Éveillé", "Paradoxal", "Lent", "Profond", "Autre"]

    private var rows: [String] {
        segments.contains { row_for($0.stageName) == "Autre" } ? Self.rowOrder : Array(Self.rowOrder.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                GeometryReader { geo in
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        Text(row)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(IWTheme.textSecondary)
                            .frame(width: geo.size.width, height: geo.size.height / CGFloat(rows.count), alignment: .trailing)
                            .position(x: geo.size.width / 2, y: (CGFloat(index) + 0.5) * geo.size.height / CGFloat(rows.count))
                    }
                }
                .frame(width: 55, height: 148)
                chart
            }
            HStack(spacing: 8) {
                Color.clear.frame(width: 55, height: 1)
                GeometryReader { geo in
                    ForEach(0..<4, id: \.self) { index in
                        let fraction = Double(index) / 3
                        let date = episodeStart.addingTimeInterval(episodeEnd.timeIntervalSince(episodeStart) * fraction)
                        Text(Self.timeFormatter.string(from: date))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(IWTheme.textSecondary)
                            .position(x: min(max(20, geo.size.width * fraction), max(20, geo.size.width - 20)), y: 7)
                    }
                }
                .frame(height: 14)
            }
            selection_readout
        }
        .onChange(of: selectedMinute.flatMap { segment_at($0)?.start }) { _, _ in
            ChartSelectionFeedback.shared.changed()
        }
    }

    private var chart: some View {
        GeometryReader { geometry in
            let duration = max(1, episodeEnd.timeIntervalSince(episodeStart))
            let width = geometry.size.width
            let height = geometry.size.height
            let laneHeight = height / CGFloat(rows.count)
            let ordered = segments.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
            let x: (Date) -> CGFloat = { date in
                width * min(1, max(0, date.timeIntervalSince(episodeStart) / duration))
            }
            let y: (String) -> CGFloat = { stage in
                (CGFloat(rows.firstIndex(of: row_for(stage)) ?? 0) + 0.5) * laneHeight
            }
            ZStack(alignment: .topLeading) {
                ForEach(0..<rows.count, id: \.self) { index in
                    Rectangle().fill(IWTheme.separator.opacity(0.55))
                        .frame(width: width, height: 0.5)
                        .position(x: width / 2, y: CGFloat(index + 1) * laneHeight)
                }
                ForEach(0..<5, id: \.self) { index in
                    Rectangle().fill(IWTheme.separator.opacity(0.5))
                        .frame(width: 0.5, height: height)
                        .position(x: width * CGFloat(index) / 4, y: height / 2)
                }
                ForEach(Array(ordered.enumerated()), id: \.offset) { index, segment in
                    let left = x(segment.start)
                    let right = x(segment.end)
                    let center = y(segment.stageName)
                    let tint = color(for: segment.stageName, row: row_for(segment.stageName))
                    if index > 0 {
                        let previous = ordered[index - 1]
                        let oldY = y(previous.stageName)
                        if abs(segment.start.timeIntervalSince(previous.end)) < 1 && oldY != center {
                            Capsule().fill(tint.opacity(0.40))
                                .frame(width: 3, height: abs(center - oldY))
                                .position(x: left, y: (oldY + center) / 2)
                        }
                    }
                    RoundedRectangle(cornerRadius: 5)
                        .fill(tint.gradient)
                        .frame(width: max(1, right - left), height: min(16, laneHeight * 0.55))
                        .position(x: (left + right) / 2, y: center)
                }
                if let selectedMinute {
                    Rectangle().fill(IWTheme.textSecondary.opacity(0.7))
                        .frame(width: 1, height: height)
                        .position(x: x(date(at_minute: selectedMinute)), y: height / 2)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard width > 0 else { return }
                selectedMinute = Double(min(width, max(0, value.location.x)) / width) * duration / 60
            })
        }
        .frame(height: 148)
    }

    /// Rangée d'un stade canonique ; les stades génériques restent distincts de l'éveil.
    private func row_for(_ stageName: String) -> String {
        var result = "Autre"
        if stageName == "éveillé" {
            result = "Éveillé"
        } else if stageName == "paradoxal" {
            result = "Paradoxal"
        } else if stageName == "essentiel" {
            result = "Lent"
        } else if stageName == "profond" {
            result = "Profond"
        }
        return result
    }

    private func segments_in_row(_ row: String) -> [SleepRecoveryMath.SleepSegment] {
        var result: [SleepRecoveryMath.SleepSegment] = []
        for segment in segments {
            if row_for(segment.stageName) == row {
                result.append(segment)
            }
        }
        return result
    }

    private func color(for stageName: String, row: String) -> Color {
        var color = Color.gray.opacity(0.5)
        if stageName == "éveillé" {
            color = Color(red: 1, green: 0.46, blue: 0.38)
        } else if stageName == "paradoxal" {
            color = Color(red: 0, green: 0.72, blue: 0.84)
        } else if stageName == "essentiel" {
            color = Color(red: 0, green: 0.52, blue: 1)
        } else if stageName == "profond" {
            color = Color(red: 0.20, green: 0.20, blue: 0.66)
        }
        return color
    }

    private var legend: some View {
        HStack(spacing: 10) {
            legend_swatch(color: .orange, label: "Éveillé")
            legend_swatch(color: .purple, label: "Paradoxal")
            legend_swatch(color: .blue, label: "Lent")
            legend_swatch(color: .indigo, label: "Profond")
            legend_swatch(color: Color.gray.opacity(0.5), label: "Autre")
        }
    }

    private func legend_swatch(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 12, height: 8)
            Text(label)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }

    @ViewBuilder
    private var selection_readout: some View {
        if let selectedMinute, let segment = segment_at(selectedMinute) {
            HStack(spacing: 8) {
                Text(stage_display_name(segment.stageName))
                    .foregroundStyle(IWTheme.textPrimary)
                Text(Self.timeFormatter.string(from: date(at_minute: selectedMinute)))
                Spacer()
            }
            .font(IWTheme.label())
            .monospacedDigit()
            .foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func segment_at(_ atMinute: Double) -> SleepRecoveryMath.SleepSegment? {
        var result: SleepRecoveryMath.SleepSegment?
        for segment in segments {
            let start = minute(segment.start)
            let end = minute(segment.end)
            if atMinute >= start && atMinute <= end {
                result = segment
            }
        }
        return result
    }

    private func stage_display_name(_ stageName: String) -> String {
        var result = stageName
        if stageName == "essentiel" {
            result = "lent"
        }
        return result
    }

    private func minute(_ date: Date) -> Double {
        date.timeIntervalSince(episodeStart) / 60.0
    }

    private func date(at_minute minute: Double) -> Date {
        episodeStart.addingTimeInterval(minute * 60.0)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
