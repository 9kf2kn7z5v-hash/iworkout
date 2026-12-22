import SwiftUI
import Charts
import iWorkoutShared

/// Formatage d'un pourcentage signé (ex. "+10,0 %"), sans valeur inventée.
enum SignedPercentFormat {
    static func string(_ value: Double) -> String {
        var sign = ""
        if value > 0 {
            sign = "+"
        }
        return "\(sign)\(Formatters.number_string(value, decimals: 1)) %"
    }
}

// MARK: - Performance (§11)

/// Section performance (IW-UI-01-C04 §11) : tableau compact des splits
/// kilométriques — Km | Allure | FC | D+ | D− | Cadence | Puissance — puis
/// meilleur/plus lent/dernier km partiel, régularité et meilleurs temps sur
/// distances standards (400 m, 800 m, 1 km, 1 mile, 3 km, 5 km, 10 km, demi).
/// Jamais au-delà de la distance totale HealthKit, aucune extrapolation.
struct PerformanceSection: View {
    let session: RunningSession
    let analysis: SessionAnalysis
    let unitSystem: UnitSystem

    var body: some View {
        SectionCard(title: "Performance", systemImage: "chart.line.flattrend.xyaxis", tint: IWTheme.metricPace) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                if analysis.distanceSeriesSource == .derivedFromGps {
                    UnavailableNote(message: "Série de distance dérivée du tracé GPS (séance antérieure au schéma v2) : splits et temps standards calculés sur ce tracé.", systemImage: "map")
                }
                if analysis.kilometerSplits.isEmpty {
                    UnavailableNote(message: "Splits indisponibles : aucune série de distance exploitable pour cette séance (ni distance système, ni tracé GPS suffisant).", systemImage: "tablecells")
                } else {
                    splits_table
                }
                if let performance = analysis.performance {
                    if performance.standardTimes.isEmpty && performance.bestKilometerPaceSecPerKm == nil {
                        UnavailableNote(message: "Aucun temps de référence calculable sur la distance enregistrée.", systemImage: "timer")
                    }
                    performance_rows(performance)
                } else {
                    UnavailableNote(message: "Analyse de performance indisponible.", systemImage: "timer")
                }
            }
        }
    }

    /// Tableau compact : en-tête + une ligne par segment réel (interpolation au
    /// franchissement du seuil), jamais durée totale ÷ nombre de km.
    private var splits_table: some View {
        VStack(spacing: 2) {
            Text("Allure en min/km · FC en bpm · D+/D− en m · Cadence en pas/min · Puissance en W")
                .font(.system(size: 10))
                .foregroundStyle(IWTheme.textSecondary)
                .padding(.horizontal, 8)
            HStack(spacing: 6) {
                Text("Km").frame(width: 34, alignment: .leading)
                Text("Allure").frame(maxWidth: .infinity, alignment: .leading)
                Text("FC").frame(width: 30, alignment: .trailing)
                Text("D+").frame(width: 30, alignment: .trailing)
                Text("D−").frame(width: 30, alignment: .trailing)
                Text("Cad").frame(width: 30, alignment: .trailing)
                Text("Pui").frame(width: 30, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(IWTheme.textSecondary)
            .padding(.horizontal, 8)
            ForEach(visible_splits) { split in
                split_row(split)
            }
        }
    }

    /// Ligne compacte d'un split : les unités sont portées par l'en-tête.
    private func split_row(_ split: SessionSplit) -> some View {
        HStack(spacing: 6) {
            Text(km_label(split))
                .frame(width: 34, alignment: .leading)
            Text(compact_pace(split.paceSecPerKm))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(compact_number(split.avgHeartRate)).frame(width: 30, alignment: .trailing)
            Text(signed_meters(split.elevationGainM)).frame(width: 30, alignment: .trailing)
            Text(negative_meters(split.elevationLossM)).frame(width: 30, alignment: .trailing)
            Text(compact_number(split.avgCadence)).frame(width: 30, alignment: .trailing)
            Text(compact_number(split.avgPowerW)).frame(width: 30, alignment: .trailing)
        }
        .font(.system(size: 10))
        .monospacedDigit()
        .foregroundStyle(IWTheme.textPrimary)
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(row_background(for: split))
    }

    /// Fond de la ligne : accentuation douce sur le meilleur kilomètre.
    private func row_background(for split: SessionSplit) -> Color {
        var result = Color.clear
        if is_best_kilometer(split) {
            result = IWTheme.accent.opacity(0.12)
        }
        return result
    }

    /// Kilomètres complets + fraction finale éventuelle.
    private var visible_splits: [SessionSplit] {
        var result: [SessionSplit] = []
        for split in analysis.kilometerSplits {
            if split.kind == .kilometer || split.kind == .finalPartial {
                result.append(split)
            }
        }
        return result
    }

    /// Colonne Km : numéro du km complet, ou borne haute décimale de la fraction
    /// finale (ex. « 13,4 » pour le dernier tronçon jusqu'à 13,4 km).
    private func km_label(_ split: SessionSplit) -> String {
        var result = "\(split.index)"
        if split.kind == .finalPartial {
            result = Formatters.number_string(split.distanceEndM / 1000.0, decimals: 1)
        }
        return result
    }

    /// Allure compacte sans unité (l'en-tête porte min/km).
    private func compact_pace(_ secPerKm: Double?) -> String {
        var result = "--"
        if let secPerKm, secPerKm > 0 {
            let total = Int(secPerKm.rounded())
            result = String(format: "%d'%02d\"", total / 60, total % 60)
        }
        return result
    }

    private func compact_number(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded()))"
        }
        return result
    }

    private func signed_meters(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "+\(Int(value.rounded()))"
        }
        return result
    }

    private func negative_meters(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "−\(Int(value.rounded()))"
        }
        return result
    }

    /// Met en avant le meilleur kilomètre (allure minimale réelle).
    private func is_best_kilometer(_ split: SessionSplit) -> Bool {
        var result = false
        if split.kind == .kilometer, let best = analysis.performance?.bestKilometerPaceSecPerKm, let pace = split.paceSecPerKm {
            result = abs(pace - best) < 0.5
        }
        return result
    }

    private func performance_rows(_ performance: SessionRecords.Report) -> some View {
        VStack(spacing: 4) {
            if let best = performance.bestKilometerPaceSecPerKm {
                DetailRow(title: "Meilleur kilomètre", value: Formatters.pace_string(sec_per_km: best, unitSystem: unitSystem))
            }
            if let slowest = performance.slowestKilometerPaceSecPerKm {
                DetailRow(title: "Kilomètre le plus lent", value: Formatters.pace_string(sec_per_km: slowest, unitSystem: unitSystem))
            }
            if let partial = final_partial_split {
                DetailRow(title: "Dernier km partiel (\(Int(partial.distanceM.rounded())) m)", value: Formatters.pace_string(sec_per_km: partial.paceSecPerKm, unitSystem: unitSystem))
            }
            if let gap = performance.kilometerGapSecPerKm {
                DetailRow(title: "Écart meilleur/lent", value: "\(Int(gap.rounded())) s/km")
            }
            if let consistency = performance.consistencyScore {
                DetailRow(title: "Régularité", value: "\(Formatters.number_string(consistency, decimals: 0)) / 100")
            }
            standard_times_rows(performance.standardTimes)
        }
    }

    /// Fraction finale après le dernier kilomètre complet (nil si la séance se
    /// termine exactement sur un seuil).
    private var final_partial_split: SessionSplit? {
        var result: SessionSplit?
        for split in analysis.kilometerSplits {
            if split.kind == .finalPartial {
                result = split
            }
        }
        return result
    }

    /// Temps aux distances standards (interpolés, plafonnés à la distance
    /// totale HealthKit, non homologués).
    private func standard_times_rows(_ times: [SessionRecords.StandardTime]) -> some View {
        VStack(spacing: 4) {
            ForEach(times, id: \.distanceMeters) { time in
                DetailRow(title: "Temps sur \(standard_distance_label(time.distanceMeters))", value: Formatters.duration_string(seconds: time.seconds))
            }
            if !times.isEmpty {
                Text("Temps interpolés sur la distance système, jamais au-delà de la distance totale HealthKit (non homologués).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private func standard_distance_label(_ meters: Double) -> String {
        var result = ""
        if abs(meters - 1609.344) < 1 {
            result = "1 mile"
        } else if abs(meters - 21097.5) < 1 {
            result = "demi-marathon (21,1 km)"
        } else if meters >= 1000 {
            result = "\(Formatters.number_string(meters / 1000.0, decimals: 0)) km"
        } else {
            result = "\(Int(meters.rounded())) m"
        }
        return result
    }
}

// MARK: - Qualité des données

/// Section qualité des données (IW-UI-01) : appareil, versions, batterie,
/// connectivité et fiabilité des métriques. Seules les informations réellement
/// accessibles sont affichées.
struct TechnicalSection: View {
    let session: RunningSession
    let analysis: SessionAnalysis

    var body: some View {
        SectionCard(title: "Qualité des données", systemImage: "checklist", tint: IWTheme.metricCadence) {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                device_rows
                battery_rows
                connectivity_summary
                data_quality_rows
                if let quality = session.gpsQuality {
                    gps_quality_rows(quality)
                }
            }
        }
    }

    private var device_rows: some View {
        var watchModel: String?
        var watchOSVersion: String?
        var appLabel: String?
        var gpsLabel: String?
        var externalSensors = false
        if let device = session.deviceInfo {
            watchModel = device.watchModel
            watchOSVersion = device.watchOSVersion
            if let appVersion = device.appVersion {
                appLabel = appVersion
                if let build = device.appBuild {
                    appLabel = "\(appVersion) (build \(build))"
                }
            }
            gpsLabel = device.gpsSource
            if device.gpsSource == "watch" {
                gpsLabel = "Apple Watch"
            }
            externalSensors = device.externalSensorsDetected
        }
        return VStack(spacing: 4) {
            if let watchModel {
                DetailRow(title: "Apple Watch", value: watchModel)
            }
            if let watchOSVersion {
                DetailRow(title: "watchOS", value: watchOSVersion)
            }
            if let appLabel {
                DetailRow(title: "iWorkout", value: appLabel)
            }
            if let gpsLabel {
                DetailRow(title: "Source GPS", value: gpsLabel)
            }
            if externalSensors {
                DetailRow(title: "Capteurs externes", value: "détectés")
            }
            if session.deviceInfo != nil {
                Text("Modèle/version de l'iPhone : non accessibles depuis la montre (limitation API).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            } else {
                UnavailableNote(message: "Métadonnées appareil indisponibles (séance antérieure au schéma v2).", systemImage: "cpu")
            }
        }
    }

    /// Variation de batterie signée (ex. "-8 %"), positive si la charge a augmenté.
    private func battery_delta_label(_ start: Double, _ end: Double) -> String {
        let delta = end - start
        return String(format: "%+d %%", Int(delta.rounded()))
    }

    private var battery_rows: some View {
        VStack(spacing: 4) {
            if let start = session.watchBatteryStart?.percent, let end = session.watchBatteryEnd?.percent {
                DetailRow(title: "Batterie montre", value: "\(Int(start.rounded())) % → \(Int(end.rounded())) % (\(battery_delta_label(start, end)))")
            }
            if let start = session.phoneBatteryStart?.percent, let end = session.phoneBatteryEnd?.percent {
                DetailRow(title: "Batterie iPhone", value: "\(Int(start.rounded())) % → \(Int(end.rounded())) % (\(battery_delta_label(start, end)))")
            }
            if session.watchBatteryStart == nil && session.phoneBatteryStart == nil {
                UnavailableNote(message: "Batteries : indisponibles pour cette séance.", systemImage: "battery.0")
            } else {
                Text("Consommation observée pendant la séance (GPS, écran, capteurs et autres apps inclus) : non attribuable précisément à iWorkout.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private var connectivity_summary: some View {
        let samples = session.connectivitySamples
        var hasSamples = false
        var summary = ""
        var lostLinks = 0
        if !samples.isEmpty {
            hasSamples = true
            if let last = samples.last {
                var parts: [String] = []
                if last.wifiConnected {
                    parts.append("Wi-Fi")
                }
                if last.cellularConnected {
                    parts.append("cellulaire")
                }
                if last.internetAvailable == false {
                    parts.append("internet coupé")
                }
                if let link = last.watchLinkReachable {
                    if link {
                        parts.append("lien montre OK")
                    } else {
                        parts.append("lien montre perdu")
                    }
                }
                if !parts.isEmpty {
                    summary = parts.joined(separator: ", ")
                } else {
                    summary = "aucun chemin"
                }
            }
            for sample in samples {
                if sample.watchLinkReachable == false {
                    lostLinks += 1
                }
            }
        }
        return VStack(spacing: 4) {
            if hasSamples {
                DetailRow(title: "Connectivité (dernier état)", value: summary)
                if lostLinks > 0 {
                    DetailRow(title: "Périodes sans lien montre", value: "\(lostLinks) échantillon(s)")
                }
            } else {
                UnavailableNote(message: "Connectivité : non échantillonnée pour cette séance.", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
    }

    private var data_quality_rows: some View {
        VStack(spacing: 4) {
            if let quality = analysis.dataQuality {
                ForEach(quality.metrics.prefix(8), id: \.metricName) { metric in
                    DetailRow(
                        title: "\(metric.metricName) (\(metric.source.label))",
                        value: "\(metric.reliability.label), \(metric.sampleCount) échantillons"
                    )
                }
                if let delta = quality.gpsTrackDeltaMeters {
                    DetailRow(title: "Écart distance système / tracé GPS", value: "\(Int(delta.rounded())) m")
                }
            }
        }
    }

    private func gps_quality_rows(_ quality: GPSQualityReport) -> some View {
        VStack(spacing: 4) {
            DetailRow(title: "Qualité GPS", value: quality.level.label)
            if let mean = quality.meanAccuracy {
                DetailRow(title: "Précision moyenne", value: "\(Int(mean.rounded())) m")
            }
            DetailRow(title: "Points valides / rejetés", value: "\(quality.validPointCount) / \(quality.rejectedPointCount)")
            if quality.interruptionCount > 0 {
                DetailRow(title: "Coupures GPS", value: "\(quality.interruptionCount)")
            }
        }
    }
}

// MARK: - Médias

/// Section médias : événements RÉELLEMENT OBSERVÉS pendant la séance
/// (centre Now Playing uniquement — limitation iOS documentée).
struct MediaSection: View {
    let session: RunningSession

    var body: some View {
        SectionCard(title: "Médias", systemImage: "music.note", tint: IWTheme.accent) {
            if session.mediaEvents.isEmpty {
                UnavailableNote(message: "Aucun média observé pendant la séance.", systemImage: "music.note")
            } else {
                ForEach(media_entries) { entry in
                    media_row(entry.media)
                }
            }
            Text("Seul le centre Now Playing est lisible sur iOS/watchOS : les morceaux lancés par d'autres applications ne sont pas accessibles (limitation API publique).")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }

    private struct MediaEntry: Identifiable {
        let id: Int
        let media: MediaEvent
    }

    private var media_entries: [MediaEntry] {
        var result: [MediaEntry] = []
        for (index, media) in session.mediaEvents.enumerated() {
            result.append(MediaEntry(id: index, media: media))
        }
        return result
    }

    private func media_row(_ media: MediaEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(Self.mediaDateFormatter.string(from: media.observedAt))
                    .foregroundStyle(IWTheme.textSecondary)
                Spacer()
                if let kind = media.mediaKind {
                    Text(kind)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(IWTheme.background, in: Capsule())
                        .foregroundStyle(IWTheme.textSecondary)
                }
            }
            .font(IWTheme.label())
            .monospacedDigit()
            Text(media.title ?? "Titre inconnu")
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textPrimary)
            if let artist = media.artist {
                Text(artist)
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private static let mediaDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

