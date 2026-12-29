import SwiftUI
import Charts
import iWorkoutShared

/// Textes de mesure dans l'unité choisie. Une allure tracée est convertie une seule fois.
struct UnitText {
    let system: iWorkoutShared.UnitSystem
    var imperial: Bool { system == .imperial }

    /// Secondes par kilomètre → secondes par unité affichée.
    func pace(_ secondsPerKm: Double) -> Double { imperial ? UnitConversion.sec_per_mile(from_sec_per_km: secondsPerKm) : secondsPerKm }
    func paceText(_ displayed: Double) -> String { Formatters.pace_tick_string(secondsPerUnit: displayed, unitSystem: system) }
    func pace(ofSpeed speed: Double) -> String { speed > 0 ? paceText(pace(1000 / speed)) : "--" }
    func paceString(_ secondsPerKm: Double) -> String { paceText(pace(secondsPerKm)) }
    /// Écart d'allure sans signe : « 8 s/km ».
    func paceGap(_ secondsPerKm: Double) -> String { "\(number(abs(pace(secondsPerKm)))) s/\(lengthUnit)" }
    func distance(_ meters: Double) -> String { Formatters.distance_string(meters: meters, unitSystem: system) }
    func length(_ meters: Double) -> Double { imperial ? meters / 1609.344 : meters / 1000 }
    var lengthUnit: String { imperial ? "mi" : "km" }
    var metersPerUnit: Double { imperial ? 1609.344 : 1000 }
    func height(_ meters: Double) -> String { imperial ? "\(number(meters / 0.3048)) ft" : "\(number(meters)) m" }
    func number(_ value: Double, _ decimals: Int = 0) -> String { Formatters.number_string(value, decimals: decimals) }
}

extension PhoneAppModel {
    var units: UnitText { UnitText(system: settings.unitSystem) }
}

/// Page alimentée par l'historique analysé.
struct AthletePage<Content: View>: View {
    let title: String
    @ViewBuilder let content: (AthleteSnapshot) -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                AthleteState(rows: 8, label: "Lecture de l’historique", content: content)
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Niveau et seuils

struct LevelPage: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        AthletePage(title: "Niveau et seuils") { athlete in
            SectionCard(title: "VO₂max efficace", systemImage: "lungs.fill", tint: IWTheme.metricPower) {
                LevelSummary(athlete: athlete)
            }
            LevelValues(athlete: athlete)
            SectionCard(title: "Courbe de performance", systemImage: "point.topleft.down.to.point.bottomright.curvepath", tint: IWTheme.metricPace, guide: .critical) {
                PerformanceCurve(runs: model.digests.runs, now: athlete.computed)
            }
            SectionCard(title: "Efforts de référence", systemImage: "stopwatch", tint: IWTheme.accent) {
                let best = references(athlete.profile)
                if best.isEmpty {
                    UnavailableNote(message: "Aucun effort proche du maximum reconnu sur un an.", systemImage: "stopwatch",
                                    unlock: "une course déclarée dans le journal, ou un effort soutenu de plus de 3 km avec fréquence cardiaque.")
                } else {
                    ForEach(best) { item in
                        NavigationLink { RunningEffortDetails(effort: item.effort) } label: {
                            RunningResultRow(title: item.effort.target.label, value: Formatters.duration_string(seconds: item.effort.seconds),
                                             caption: "\(item.effort.summary) · niveau \(model.units.number(item.index, 1))")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            RaceProjectionsCard()
        }
    }

    /// Un effort par séance, les plus élevés de l'année.
    private func references(_ profile: PhysiologyProfile) -> [PhysiologyProfile.Performance] {
        Array(profile.performances.filter { $0.isMaximal && profile.now.timeIntervalSince($0.effort.sessionDate) <= 365 * 86_400 }
            .sorted { $0.index > $1.index }.prefix(5))
    }
}

struct LevelSummary: View {
    @Environment(PhoneAppModel.self) private var model
    let athlete: AthleteSnapshot
    var height: CGFloat = 150

    private var history: [PeriodBar] { athlete.fitness.map { PeriodBar(date: $0.date, value: $0.value) } }

    var body: some View {
        if let index = athlete.profile.index {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.units.number(index, 1)).font(IWTheme.heroValue()).foregroundStyle(IWTheme.textPrimary)
                Text("±  \(model.units.number(index * athlete.profile.uncertainty, 1))").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                Spacer(minLength: 0)
                GuideButton(guide: .effectiveVO2, value: model.units.number(index, 1), history: history) { model.units.number($0, 1) }
            }
            .accessibilityElement(children: .contain)
            if let basis = athlete.profile.basis {
                Text("Source : \(basis.rawValue.lowercased()).").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            if history.count >= 3 {
                TrendPlot(values: [], average: history, tint: IWTheme.metricPower, format: { model.units.number($0, 1) },
                          height: height, identifier: "fitness-history")
            }
        } else if model.digests.isReading {
            RowsSkeleton(rows: 3, label: "Estimation du niveau")
        } else {
            UnavailableNote(message: "Pas encore assez de sorties pour estimer ton niveau.", systemImage: "lungs",
                            unlock: "trois sorties dehors avec fréquence cardiaque en six semaines, ou une course de plus de 3 km.")
        }
    }
}

/// Repères déduits du niveau, chacun avec sa fiche.
struct LevelValues: View {
    @Environment(PhoneAppModel.self) private var model
    let athlete: AthleteSnapshot

    var body: some View {
        let profile = athlete.profile, units = model.units
        LazyVGrid(columns: guidedColumns, spacing: IWTheme.cardSpacing) {
            GuidedValue(title: "VMA", value: profile.aerobicSpeed.map { Formatters.speed_string(kmh: $0 * 3.6, unitSystem: units.system) }, guide: .aerobicSpeed,
                        note: profile.aerobicSpeed.map { "\(units.pace(ofSpeed: $0)), tenable 6 min environ" })
            GuidedValue(title: "Allure au seuil", value: profile.thresholdSpeed.map { units.pace(ofSpeed: $0) }, guide: .threshold, note: "la plus rapide tenable 1 h")
            GuidedValue(title: "FC au seuil", value: profile.thresholdHeart.map { "\(Int($0.rounded())) bpm" }, guide: .threshold,
                        note: profile.thresholdHeartBasis?.rawValue)
            GuidedValue(title: "Vitesse critique", value: profile.criticalSpeed.map { units.pace(ofSpeed: $0.value) }, guide: .critical,
                        note: profile.criticalSpeed.map { "réserve \(units.number($0.reserve)) m · écart \(units.number($0.error, 1)) %" })
            GuidedValue(title: "Puissance critique", value: profile.criticalPower.map { "\(units.number($0.value)) W" }, guide: .critical,
                        note: profile.criticalPower.map { "réserve \(units.number($0.reserve / 1000, 1)) kJ" })
            GuidedValue(title: "Puissance / poids", value: perKilogram(profile), guide: .power, note: model.bodyMassKg.map { "poids lu dans Santé : \(units.number($0, 1)) kg" } ?? "poids absent de Santé")
            GuidedValue(title: "Endurance", value: endurance(profile), guide: .endurance,
                        note: profile.enduranceSamples >= 2 ? "indice \(units.number(profile.enduranceSlope * 100, 1))" : "deux distances éloignées nécessaires")
            GuidedValue(title: "VO₂max Apple", value: model.vo2maxMlPerKgMin.map { units.number($0, 1) }, guide: .appleVO2,
                        note: model.vo2maxMlPerKgMin == nil ? "absente de Santé" : "lue dans Santé")
        }
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    private func perKilogram(_ profile: PhysiologyProfile) -> String? {
        guard let power = profile.criticalPower?.value, let mass = model.bodyMassKg, mass > 25 else { return nil }
        return "\(model.units.number(power / mass, 2)) W/kg"
    }

    private func endurance(_ profile: PhysiologyProfile) -> String? {
        guard profile.enduranceSamples >= 2 else { return nil }
        return profile.enduranceSlope <= -0.02 ? "Plutôt vitesse" : profile.enduranceSlope >= 0.02 ? "Plutôt endurance" : "Équilibrée"
    }
}

/// Meilleures allures ou puissances par durée : trois derniers mois face à l'année.
struct PerformanceCurve: View {
    @Environment(PhoneAppModel.self) private var model
    let runs: [SessionDigest]
    let now: Date
    @State private var showsPower = false
    @State private var selection: Double?

    private struct Point: Identifiable {
        let seconds: Double, value: Double, series: String
        var id: String { "\(series)\(seconds)" }
    }
    private static let names = ["3 derniers mois", "12 derniers mois"]

    private func points(_ days: Double, _ name: String) -> [Point] {
        var best: [Int: Double] = [:]
        for run in runs where run.start <= now && now.timeIntervalSince(run.start) <= days * 86_400 && run.setting != .indoor {
            for (seconds, value) in showsPower ? run.powerCurve : run.distanceCurve { best[seconds] = max(best[seconds] ?? 0, value) }
        }
        return best.filter { $0.key >= 60 && $0.value > 0 }.sorted { $0.key < $1.key }.map { seconds, value in
            Point(seconds: Double(seconds), value: showsPower ? value : model.units.pace(Double(seconds) * 1000 / value), series: name)
        }
    }

    var body: some View {
        let recent = points(90, Self.names[0]), year = points(365, Self.names[1])
        let hasPower = runs.contains { !$0.powerCurve.isEmpty }
        VStack(alignment: .leading, spacing: 8) {
            if hasPower {
                Picker("Mesure", selection: $showsPower) {
                    Text("Allure").tag(false)
                    Text("Puissance").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if year.count >= 3 {
                Text(readout(recent, year)).font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary).lineLimit(2)
                Chart {
                    ForEach(year) { mark($0, color: IWTheme.textSecondary, width: 1.5) }
                    ForEach(recent) { mark($0, color: showsPower ? IWTheme.metricPower : IWTheme.metricPace, width: 2.5) }
                    if let selection {
                        RuleMark(x: .value("Durée", selection)).foregroundStyle(IWTheme.textSecondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXScale(domain: 60...max(3_600, year.last?.seconds ?? 3_600), type: .log)
                .chartYScale(domain: .automatic(includesZero: false, reversed: !showsPower))
                .chartXAxis {
                    AxisMarks(values: [60.0, 300, 1_200, 3_600, 7_200]) { value in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel { if let raw = value.as(Double.self) { Text(label(raw)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(IWTheme.separator)
                        AxisValueLabel { if let raw = value.as(Double.self) { Text(text(raw)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                    }
                }
                .inspectChart($selection, snap: { value in year.min { abs(log($0.seconds / max(1, value))) < abs(log($1.seconds / max(1, value))) }?.seconds })
                .frame(height: 190)
                .accessibilityIdentifier("performance-curve")
                .accessibilityLabel(readout(recent, year))
                HStack(spacing: 14) {
                    legend(Self.names[0], showsPower ? IWTheme.metricPower : IWTheme.metricPace)
                    legend(Self.names[1], IWTheme.textSecondary)
                    Spacer()
                }
            } else {
                UnavailableNote(message: showsPower ? "Pas assez de séances avec puissance." : "Pas assez de sorties avec distance continue.", systemImage: "chart.xyaxis.line",
                                unlock: showsPower ? "courir dehors avec une Apple Watch sous watchOS 9 ou plus récent." : "enregistrer des sorties en extérieur.")
            }
        }
        .onChange(of: showsPower) { selection = nil }
    }

    private func mark(_ point: Point, color: Color, width: CGFloat) -> some ChartContent {
        LineMark(x: .value("Durée", point.seconds), y: .value("Valeur", point.value), series: .value("Période", point.series))
            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            .symbol { Circle().fill(color).frame(width: width * 2.4, height: width * 2.4) }
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 14, height: 3)
            Text(name).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func text(_ value: Double) -> String { showsPower ? "\(model.units.number(value)) W" : model.units.paceText(value) }
    private func label(_ seconds: Double) -> String { seconds < 3_600 ? "\(Int(seconds / 60)) min" : "\(Int(seconds / 3_600)) h" }
    private func readout(_ recent: [Point], _ year: [Point]) -> String {
        guard let seconds = selection else { return "Touche la courbe pour lire une durée." }
        let a = recent.first { $0.seconds == seconds }.map { text($0.value) } ?? "pas d’effort"
        let b = year.first { $0.seconds == seconds }.map { text($0.value) } ?? "pas d’effort"
        return "\(Formatters.duration_string(seconds: seconds)) · 3 mois : \(a) · 12 mois : \(b)"
    }
}

// MARK: - Charge

struct LoadPage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var span = 120
    @State private var runsOnly = false
    @State private var byLoad = false

    var body: some View {
        AthletePage(title: "Charge d’entraînement") { athlete in
            let load = runsOnly ? athlete.runLoad : athlete.load
            Picker("Activités", selection: $runsOnly) {
                Text("Tous les sports").tag(false)
                Text("Course").tag(true)
            }
            .pickerStyle(.segmented)
            if load.days.contains(where: { $0.load > 0 }) {
                SectionCard(title: "Fond, fatigue et forme", systemImage: "chart.line.uptrend.xyaxis", guide: .form) {
                    Picker("Durée", selection: $span) {
                        Text("4 mois").tag(120)
                        Text("6 mois").tag(182)
                        Text("1 an").tag(365)
                    }
                    .pickerStyle(.segmented)
                    LoadPlot(days: Array(load.days.suffix(span)), reliableFrom: load.reliableFrom, span: span)
                    Text("Fond : ta condition construite en six semaines. Fatigue : tes sept derniers jours. Forme : fond moins fatigue, mesurés la veille ; au-dessus de zéro, tu es frais.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
                values(load, athlete)
                SectionCard(title: "Charge par semaine", systemImage: "chart.bar.fill") {
                    PeriodBarChart(bars: weeks(load), unit: .weekOfYear, tint: IWTheme.accent, format: { model.units.number($0) }, identifier: "load-weeks", currentIsPartial: true)
                }
                SectionCard(title: "Intensités sur 28 jours", systemImage: "chart.bar.xaxis", tint: IWTheme.accent, guide: .intensity) {
                    intensity(load)
                }
                windows(load)
            } else {
                UnavailableNote(message: "Aucune charge calculable.", systemImage: "heart.slash", unlock: "enregistrer des séances avec la fréquence cardiaque de la montre.")
            }
        }
    }

    private func values(_ load: TrainingLoad, _ athlete: AthleteSnapshot) -> some View {
        let units = model.units
        let hour = athlete.profile.thresholdHeart.flatMap { TrainingLoad.thresholdHour(settings: model.settings, thresholdHeart: $0) }
        return LazyVGrid(columns: guidedColumns, spacing: IWTheme.cardSpacing) {
            GuidedValue(title: "Fatigue / fond", value: load.ratio.map { units.number($0, 2) }, guide: .ratio, note: load.ratio.map(position) ?? "42 jours nécessaires")
            GuidedValue(title: "Récupération estimée", value: load.recoveryHours.map { $0 < 1 ? "Terminée" : "\(Int($0.rounded())) h" }, guide: .recoveryTime, note: "selon la charge seule")
            GuidedValue(title: "Monotonie", value: load.monotony.map { units.number($0, 1) }, guide: .monotony, note: load.monotony.map { $0 >= 2 ? "jours très semblables" : "jours variés" } ?? "non définie cette semaine")
            GuidedValue(title: "Contrainte", value: load.strain.map { units.number($0) }, guide: .monotony, note: "7 derniers jours")
            GuidedValue(title: "Points de seuil, 7 j", value: hour.flatMap { hour in load.window(7)?.load.map { units.number(100 * $0 / hour) } }, guide: .stressPoints, note: "100 = une heure au seuil")
            GuidedValue(title: "Charge, 7 j", value: load.window(7)?.load.map { units.number($0) }, guide: .load, note: load.window(7).map(coverage))
        }
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    private func position(_ ratio: Double) -> String {
        ratio < 0.8 ? "sous ton habitude" : ratio <= 1.3 ? "proche de ton habitude" : "au-dessus de ton habitude"
    }

    private func coverage(_ window: TrainingLoad.Window) -> String {
        if window.estimated + window.missing == 0 { return "mesurée sur toutes les séances" }
        return "\(window.estimated) estimée\(window.estimated > 1 ? "s" : ""), \(window.missing) sans charge"
    }

    @ViewBuilder private func intensity(_ load: TrainingLoad) -> some View {
        if load.intensity.totalSeconds >= 600 {
            Picker("Unité", selection: $byLoad) {
                Text("Temps").tag(false)
                Text("Charge").tag(true)
            }
            .pickerStyle(.segmented)
            IntensityBar(values: byLoad ? load.intensity.load : load.intensity.seconds, labels: ["Facile", "Modérée", "Élevée"]) {
                byLoad ? model.units.number($0) : Formatters.duration_string(seconds: $0)
            }
            Divider()
            let zones = load.intensity.zoneSeconds, total = max(1, zones.values.reduce(0, +))
            ForEach(1...5, id: \.self) { zone in
                ShareBar(title: "Zone \(zone)", fraction: (zones[zone] ?? 0) / total, detail: Formatters.duration_string(seconds: zones[zone] ?? 0), color: IWTheme.zoneColors[zone - 1])
            }
            Text("Facile : tu peux parler. Modérée : quelques mots. Élevée : au-dessus de ton seuil, tu ne parles plus.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        } else {
            UnavailableNote(message: "Aucune fréquence cardiaque sur les 28 derniers jours.", systemImage: "heart.slash", unlock: "enregistrer une séance avec la montre au poignet.")
        }
    }

    private func windows(_ load: TrainingLoad) -> some View {
        SectionCard(title: "Volume et charge", systemImage: "calendar", tint: IWTheme.accent) {
            ForEach(load.windows) { window in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(window.days == 365 ? "1 an" : "\(window.days) jours").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(window.load.map { "charge \(model.units.number($0))" } ?? "charge indisponible").font(.subheadline).monospacedDigit()
                    }
                    .foregroundStyle(IWTheme.textPrimary)
                    Text("\(window.sessions) séance\(window.sessions > 1 ? "s" : "") · \(model.units.distance(window.meters)) · \(Formatters.duration_string(seconds: window.seconds)) · D+ \(model.units.height(window.ascent))")
                        .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                if window.id != load.windows.last?.id { Divider() }
            }
            Divider()
            MetricRow("Semaines actives, sur les 8 dernières", value: "\(active_weeks(load))").font(.subheadline)
        }
    }

    /// Semaines avec au moins une séance, par tranches de sept jours jusqu'à aujourd'hui.
    private func active_weeks(_ load: TrainingLoad) -> Int {
        let days = load.days.suffix(56).map(\.sessions)
        return stride(from: 0, to: days.count, by: 7).filter { index in days[index..<min(days.count, index + 7)].contains { $0 > 0 } }.count
    }

    private func weeks(_ load: TrainingLoad) -> [PeriodBar] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: load.days.suffix(7 * 26)) { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        return groups.map { PeriodBar(date: $0.key, value: $0.value.reduce(0) { $0 + $1.load }) }.sorted { $0.date < $1.date }.suffix(16).map { $0 }
    }
}

// MARK: - Endurance et efficacité

struct EfficiencyPage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var heart: Double?

    private var runs: [SessionDigest] { model.digests.runs.filter { $0.setting != .indoor && Date().timeIntervalSince($0.start) <= 365 * 86_400 }.reversed() }

    var body: some View {
        AthletePage(title: "Endurance et efficacité") { athlete in
            let runs = self.runs
            SectionCard(title: "Allure à FC identique", systemImage: "heart.text.square", tint: IWTheme.metricHeartRate, guide: .heartPace) {
                heartPace(runs)
            }
            card("Efficacité cardiaque", "heart.fill", IWTheme.metricHeartRate, .efficiency, runs.filter { $0.hasReliableHeart }.compactMap { dated($0, $0.efficiency) },
                 format: { "\(model.units.number($0, 2)) m par battement" }, tick: { model.units.number($0, 2) },
                 missing: "Moins de deux sorties avec distance et fréquence cardiaque.")
            card("Découplage, sorties d’une heure et plus", "waveform.path.ecg", IWTheme.metricPace, .decoupling,
                 runs.filter { $0.activeSeconds >= 3_600 && $0.repetitions.count < 3 && $0.hasReliableHeart }.compactMap { dated($0, $0.decoupling) },
                 format: { "\(model.units.number($0, 1)) %" }, tick: { "\(model.units.number($0)) %" },
                 missing: "Moins de deux sorties régulières d’une heure avec fréquence cardiaque.")
            card("Régularité de l’allure", "metronome", IWTheme.accent, .variability5, runs.filter { $0.repetitions.count < 3 }.compactMap { dated($0, $0.paceVariability) },
                 format: { "\(model.units.number($0, 1)) % de variation" }, tick: { "\(model.units.number($0)) %" },
                 missing: "Moins de deux sorties de trois kilomètres complets.")
        }
    }

    @ViewBuilder private func heartPace(_ runs: [SessionDigest]) -> some View {
        let choices = references(runs)
        if let first = choices.isEmpty ? nil : choices[choices.count / 2] {
            let bpm = heart ?? first
            Picker("Fréquence", selection: Binding(get: { bpm }, set: { heart = $0 })) {
                ForEach(choices, id: \.self) { Text("\(Int($0)) bpm").tag($0) }
            }
            .pickerStyle(.segmented)
            let values = runs.compactMap { run in run.speed(atHeart: bpm).map { DatedValue(id: run.id, date: run.start, value: model.units.pace(1000 / $0)) } }
            if values.count >= 2 {
                TrendPlot(values: values, average: TrendPlot.average(values), tint: IWTheme.metricHeartRate, format: model.units.paceText, tick: model.units.paceText,
                          reversed: true, height: 180, identifier: "heart-pace")
            } else {
                UnavailableNote(message: "Moins de deux sorties avec 3 minutes autour de \(Int(bpm)) bpm.", systemImage: "heart", unlock: "choisir une fréquence plus courante dans tes sorties.")
            }
            Text("Relief retiré, dix premières minutes exclues.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        } else {
            UnavailableNote(message: "Aucune sortie dehors avec fréquence cardiaque continue.", systemImage: "heart.slash", unlock: "courir dehors avec la montre au poignet.")
        }
    }

    /// Quatre fréquences réellement courues, espacées de 10 bpm.
    private func references(_ runs: [SessionDigest]) -> [Double] {
        var time: [Int: Double] = [:]
        for run in runs { for band in run.pulseBands { time[band.bpm / 10 * 10, default: 0] += band.seconds } }
        return time.filter { $0.value >= 1_800 }.sorted { $0.value > $1.value }.prefix(4).map { Double($0.key) + 5 }.sorted()
    }

    private func dated(_ run: SessionDigest, _ value: Double?) -> DatedValue? {
        value.flatMap { $0.isFinite ? DatedValue(id: run.id, date: run.start, value: $0) : nil }
    }

    private func card(_ title: String, _ icon: String, _ tint: Color, _ guide: MetricGuide, _ values: [DatedValue],
                      format: @escaping (Double) -> String, tick: @escaping (Double) -> String, missing: String) -> some View {
        SectionCard(title: title, systemImage: icon, tint: tint, guide: guide) {
            if values.count >= 2 {
                TrendPlot(values: values, average: TrendPlot.average(values), tint: tint, format: format, tick: tick, identifier: guide.id)
            } else { UnavailableNote(message: missing, systemImage: icon, unlock: "quelques sorties de plus.") }
        }
    }
}

// MARK: - Technique

struct TechniquePage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var measure: Measure = .cadence

    enum Measure: String, CaseIterable, Identifiable {
        case cadence = "Cadence", stride = "Foulée", contact = "Contact", oscillation = "Oscillation", ratio = "Ratio vertical", power = "Puissance"
        var id: String { rawValue }
        var guide: MetricGuide {
            switch self {
            case .cadence: .cadence
            case .stride: .stride
            case .contact: .contact
            case .oscillation, .ratio: .oscillation
            case .power: .power
            }
        }
        func value(_ run: SessionDigest) -> Double? {
            switch self {
            case .cadence: run.cadence
            case .stride: run.stride
            case .contact: run.contact
            case .oscillation: run.oscillation
            case .ratio: run.oscillation.flatMap { rise in run.stride.flatMap { $0 > 0.3 ? rise / $0 : nil } }
            case .power: run.power
            }
        }
        func text(_ value: Double) -> String {
            switch self {
            case .cadence: "\(Formatters.number_string(value, decimals: 0)) pas/min"
            case .stride: "\(Formatters.number_string(value, decimals: 2)) m"
            case .contact: "\(Formatters.number_string(value, decimals: 0)) ms"
            case .oscillation: "\(Formatters.number_string(value, decimals: 1)) cm"
            case .ratio: "\(Formatters.number_string(value, decimals: 1)) %"
            case .power: "\(Formatters.number_string(value, decimals: 0)) W"
            }
        }
        func tick(_ value: Double) -> String {
            switch self {
            case .stride: Formatters.number_string(value, decimals: 2)
            case .oscillation, .ratio: Formatters.number_string(value, decimals: 1)
            default: Formatters.number_string(value, decimals: 0)
            }
        }
    }

    var body: some View {
        AthletePage(title: "Technique de course") { _ in
            let runs = Array(model.digests.runs.filter { Date().timeIntervalSince($0.start) <= 365 * 86_400 && $0.meters >= 1_000 }.reversed())
            let known = Measure.allCases.filter { item in runs.filter { item.value($0) != nil }.count >= 2 }
            if known.isEmpty {
                UnavailableNote(message: "Aucune mesure de foulée dans tes sorties de l’année.", systemImage: "figure.run",
                                unlock: "enregistrer une sortie avec l’Apple Watch, sous watchOS 9 ou plus récent pour le contact au sol, l’oscillation et la puissance.")
            } else {
                let current = known.contains(measure) ? measure : known[0]
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(known) { item in
                            Button(item.rawValue) { measure = item }
                                .font(IWTheme.labelMedium())
                                .padding(.horizontal, 12).frame(minHeight: 36)
                                .foregroundStyle(item == current ? IWTheme.onAccent : IWTheme.textPrimary)
                                .background(item == current ? IWTheme.accent : IWTheme.surface, in: Capsule())
                                .accessibilityAddTraits(item == current ? .isSelected : [])
                        }
                    }
                }
                SectionCard(title: "\(current.rawValue) sur un an", systemImage: "chart.xyaxis.line", tint: IWTheme.metricCadence, guide: current.guide) {
                    let values = runs.compactMap { run in current.value(run).map { DatedValue(id: run.id, date: run.start, value: $0) } }
                    TrendPlot(values: values, average: TrendPlot.average(values), tint: IWTheme.metricCadence, format: current.text, tick: current.tick, identifier: "technique-trend")
                }
                SectionCard(title: "\(current.rawValue) selon l’allure", systemImage: "circle.dotted", tint: IWTheme.metricCadence) {
                    TechniqueScatter(runs: runs, measure: current)
                }
                fatigue(runs)
            }
        }
    }

    private func fatigue(_ runs: [SessionDigest]) -> some View {
        let long = runs.filter { $0.activeSeconds >= 3_600 && $0.repetitions.count < 3 && Date().timeIntervalSince($0.start) <= 120 * 86_400 }
        let labels = [("cadence", "Cadence"), ("stride", "Foulée"), ("contact", "Contact au sol"), ("oscillation", "Oscillation"), ("power", "Puissance")]
        let rows = labels.compactMap { key, title -> (String, Double, Int)? in
            let values = long.compactMap { $0.fades[key]?.percent }
            return RunningMath.mean(values).flatMap { values.count >= 3 ? (title, $0, values.count) : nil }
        }
        return SectionCard(title: "Avec la fatigue", systemImage: "arrow.right.to.line", tint: IWTheme.metricPace) {
            if rows.isEmpty {
                UnavailableNote(message: "Moins de trois sorties d’une heure avec ces mesures sur quatre mois.", systemImage: "figure.run", unlock: "quelques sorties longues.")
            } else {
                Text("Dernier tiers comparé au premier, sorties d’une heure et plus.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                ForEach(rows, id: \.0) { row in
                    LabeledContent(row.0) { Text("\(SignedPercentFormat.string(row.1)) · \(row.2) sorties").monospacedDigit() }.font(.subheadline)
                }
            }
        }
    }
}

private struct TechniqueScatter: View {
    @Environment(PhoneAppModel.self) private var model
    let runs: [SessionDigest]
    let measure: TechniquePage.Measure
    @State private var selection: Double?

    private struct Point: Identifiable {
        let id: UUID, date: Date, pace: Double, value: Double, recent: Bool
    }

    var body: some View {
        let points = runs.compactMap { run -> Point? in
            guard let pace = run.pace, let value = measure.value(run) else { return nil }
            return Point(id: run.id, date: run.start, pace: model.units.pace(pace), value: value, recent: Date().timeIntervalSince(run.start) <= 60 * 86_400)
        }
        let selected = selection.flatMap { x in points.min { abs($0.pace - x) < abs($1.pace - x) } }
        Text(selected.map { "\($0.date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR")))) · \(model.units.paceText($0.pace)) · \(measure.text($0.value))" }
             ?? "Chaque point est une sortie.")
            .font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(selected == nil ? IWTheme.textSecondary : IWTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.75)
        Chart(points) { point in
            PointMark(x: .value("Allure", point.pace), y: .value(measure.rawValue, point.value))
                .foregroundStyle(point.recent ? IWTheme.accent : IWTheme.textSecondary.opacity(0.55))
                .symbol(point.recent ? .circle : .diamond)
                .symbolSize(point.id == selected?.id ? 110 : point.recent ? 36 : 24)
        }
        .chartXScale(domain: .automatic(includesZero: false, reversed: true), range: .plotDimension(padding: 24))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: PaceTicks.values(points.map(\.pace).min() ?? 240, points.map(\.pace).max() ?? 480)) { value in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel { if let raw = value.as(Double.self) { Text(model.units.paceText(raw)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(IWTheme.separator)
                AxisValueLabel { if let raw = value.as(Double.self) { Text(measure.tick(raw)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
            }
        }
        .inspectChart($selection)
        .frame(height: 190)
        .accessibilityIdentifier("technique-scatter")
        HStack(spacing: 14) {
            Label("60 derniers jours", systemImage: "circle.fill").foregroundStyle(IWTheme.accent)
            Label("Avant", systemImage: "diamond.fill").foregroundStyle(IWTheme.textSecondary)
        }
        .font(IWTheme.label())
        Text("Plus rapide vers la droite.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
    }
}

// MARK: - Terrain et météo

struct TerrainPage: View {
    @Environment(PhoneAppModel.self) private var model

    private struct Ascent: Identifiable {
        let run: SessionDigest, climb: Climb
        var id: String { run.id.uuidString + "\(climb.startMeters)" }
    }

    var body: some View {
        AthletePage(title: "Terrain et météo") { athlete in
            let runs = model.digests.runs.filter { Date().timeIntervalSince($0.start) <= 365 * 86_400 }
            SectionCard(title: "Dénivelé par mois", systemImage: "mountain.2.fill", tint: IWTheme.metricElevation) {
                let bars = months(runs)
                if bars.contains(where: { $0.value > 0 }) {
                    PeriodBarChart(bars: bars, unit: .month, tint: IWTheme.metricElevation, format: { model.units.height($0) }, identifier: "ascent-months", currentIsPartial: true)
                } else { UnavailableNote(message: "Aucun dénivelé mesuré sur un an.", systemImage: "mountain.2", unlock: "courir dehors avec le GPS et l’altimètre de la montre.") }
            }
            SectionCard(title: "Meilleures montées", systemImage: "arrow.up.right", tint: IWTheme.metricElevation, guide: .ascentRate) {
                let climbs = runs.flatMap { run in run.climbs.filter { $0.gain >= 20 && ($0.ascentRate ?? 0) > 0 }.map { Ascent(run: run, climb: $0) } }
                if climbs.isEmpty {
                    UnavailableNote(message: "Aucune montée d’au moins 20 m à 3 % sur un an.", systemImage: "arrow.up.right", unlock: "une sortie vallonnée.")
                } else {
                    ForEach(climbs.sorted { ($0.climb.ascentRate ?? 0) > ($1.climb.ascentRate ?? 0) }.prefix(6)) { item in
                        NavigationLink { DigestDestination(id: item.run.id) } label: {
                            RunningResultRow(title: "\(model.units.height(item.climb.gain)) à \(model.units.number(item.climb.grade * 100, 1)) %",
                                             value: "\(model.units.number(item.climb.ascentRate ?? 0)) m/h",
                                             caption: "\(item.run.start.formatted(.dateTime.day().month(.abbreviated).year())) · \(model.units.distance(item.climb.length))")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            SectionCard(title: "Effet de la température", systemImage: "thermometer.sun", tint: IWTheme.metricPace) {
                HeatPlot(athlete: athlete, runs: runs)
            }
            SectionCard(title: "Acclimatation", systemImage: "sun.max", tint: IWTheme.metricPace) {
                let warm = model.digests.digests.filter { Date().timeIntervalSince($0.start) <= 14 * 86_400 && ($0.temperature ?? -99) >= 22 }
                Text(warm.isEmpty ? "Aucune séance à 22 °C ou plus sur 14 jours."
                     : "\(warm.count) séance\(warm.count > 1 ? "s" : "") à 22 °C ou plus sur 14 jours, soit \(Formatters.duration_string(seconds: warm.reduce(0) { $0 + $1.activeSeconds })).")
                    .font(.subheadline)
                Text("L’adaptation à la chaleur demande en général une à deux semaines d’expositions répétées. Ce compte décrit ton exposition, pas ton adaptation réelle.")
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private func months(_ runs: [SessionDigest]) -> [PeriodBar] {
        let calendar = Calendar.current
        guard let current = calendar.dateInterval(of: .month, for: Date())?.start else { return [] }
        let groups = Dictionary(grouping: runs) { calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        return (0..<12).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: current) }.map { month in
            PeriodBar(date: month, value: groups[month]?.reduce(0) { $0 + ($1.ascent ?? 0) } ?? 0)
        }
    }
}

/// Efficacité de chaque sortie, ramenée à la forme du moment, selon la température.
private struct HeatPlot: View {
    @Environment(PhoneAppModel.self) private var model
    let athlete: AthleteSnapshot
    let runs: [SessionDigest]
    @State private var selection: Double?

    private struct Point: Identifiable { let id: UUID, date: Date, temperature: Double, change: Double }

    var body: some View {
        let known = Dictionary(runs.compactMap { run in run.temperature.map { (run.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let points = athlete.profile.trend.samples.compactMap { sample -> Point? in
            guard let temperature = known[sample.id], let level = athlete.profile.trend.level(at: sample.date) else { return nil }
            return Point(id: sample.id, date: sample.date, temperature: temperature, change: 100 * (sample.value / level.value - 1))
        }
        if points.count >= 5 {
            let selected = selection.flatMap { x in points.min { abs($0.temperature - x) < abs($1.temperature - x) } }
            Text(selected.map { "\($0.date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR")))) · \(model.units.number($0.temperature)) °C · \(SignedPercentFormat.string($0.change))" }
                 ?? "Efficacité de chaque sortie par rapport à ta forme du moment.")
                .font(IWTheme.labelMedium()).foregroundStyle(selected == nil ? IWTheme.textSecondary : IWTheme.textPrimary)
            Chart {
                RuleMark(y: .value("Habitude", 0)).foregroundStyle(IWTheme.textSecondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1))
                ForEach(points) { point in
                    PointMark(x: .value("Température", point.temperature), y: .value("Écart", point.change))
                        .foregroundStyle(IWTheme.metricPace.opacity(0.75)).symbolSize(point.id == selected?.id ? 110 : 30)
                }
            }
            .chartXScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisValueLabel { if let raw = value.as(Double.self) { Text("\(model.units.number(raw)) °C").font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(IWTheme.separator)
                    AxisValueLabel { if let raw = value.as(Double.self) { Text("\(model.units.number(raw)) %").font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .inspectChart($selection)
            .frame(height: 170)
            .accessibilityIdentifier("heat-plot")
            if let item = athlete.observations.first(where: { $0.topic == .heat }) { Text(item.title + ".").font(.subheadline) }
        } else {
            UnavailableNote(message: "Moins de cinq sorties avec température connue.", systemImage: "thermometer", unlock: "des sorties dehors enregistrées avec la montre, qui note la météo.")
        }
    }
}

/// Ouvre une séance à partir de son identifiant.
struct DigestDestination: View {
    @Environment(PhoneAppModel.self) private var model
    let id: UUID
    var body: some View {
        if let session = (model.statistics_sessions + model.other_activities).first(where: { $0.id == id }) {
            SessionDetailIOSView(session: session)
        } else {
            ContentUnavailableView("Séance introuvable", systemImage: "figure.run", description: Text("Elle n’est plus dans l’historique."))
        }
    }
}
