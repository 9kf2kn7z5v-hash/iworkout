import SwiftUI
import Charts
import iWorkoutShared

// Cartes détaillées de la fiche de séance : zones, VO₂max, météo et sommeil. Chacune
// affiche la provenance de ses données et signale ce qui manque, sans valeur inventée.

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
                    .font(.system(size: 13, weight: .bold, design: IWTheme.numbers))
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
            VStack(alignment: .trailing, spacing: 2) {
                Text(percent)
                    .font(IWTheme.label().weight(.semibold))
                    .monospacedDigit()
                Text(Formatters.duration_string(seconds: seconds))
                    .font(IWTheme.label())
                    .monospacedDigit()
                    .foregroundStyle(IWTheme.textPrimary)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.18))
                        Rectangle()
                            .fill(color)
                            .frame(width: max(0, proxy.size.width * fraction))
                    }
                }
                .frame(height: 4)
                .clipShape(Capsule())
            }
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
        var color = IWTheme.zoneColors[0]
        if index >= 1 && index <= IWTheme.zoneColors.count {
            color = IWTheme.zoneColors[index - 1]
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
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("Observation", systemImage: weather.displaySymbol)
                    .font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary)
                Spacer()
                Text(weather.observedAt.formatted(date: .omitted, time: .shortened))
                    .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
            HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                weather_column("Ressenti", value: "\(Formatters.number_string(weather.apparentTemperatureCelsius, decimals: 0))°C", icon: "thermometer")
                weather_column("Rafales", value: gust_string(weather.windGustMs), icon: "wind.circle")
            }
            HStack(alignment: .top, spacing: IWTheme.cardSpacing) {
                weather_column("Humidité", value: humidity_string(weather.humidity), icon: "humidity")
                weather_column("Température", value: "\(Formatters.number_string(weather.temperatureCelsius, decimals: 0))°C", icon: "thermometer")
                weather_column("Vent", value: wind_string(weather.windSpeedMs), icon: "wind")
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
        if let windGustMs, windGustMs >= 0 {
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
        case hrv = "VFC"
        case respiration = "Respi"
        case spo2 = "SpO₂"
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
        let stages = [("éveillé", SleepStage.awake), ("paradoxal", .rem), ("essentiel", .core), ("profond", .deep)]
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
                            Circle().fill(stage.1.color).frame(width: 9, height: 9)
                            Text("Détail · " + stage.1.label).foregroundStyle(IWTheme.textPrimary)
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
            samples = detail.oxygenSamples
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
