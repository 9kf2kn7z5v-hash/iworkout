import SwiftUI
import Charts
import iWorkoutShared

/// État commun aux cartes tirées de l'historique : calcul en cours, rien à montrer, ou contenu.
struct AthleteState<Content: View>: View {
    @Environment(PhoneAppModel.self) private var model
    var rows = 3
    let label: String
    @ViewBuilder let content: (AthleteSnapshot) -> Content

    var body: some View {
        if let athlete = model.digests.athlete { content(athlete) } else { RowsSkeleton(rows: rows, label: label) }
    }
}

/// Titre de carte avec accès à la fiche explicative et, si besoin, à la page détaillée.
struct AthleteCard<Content: View, Page: View>: View {
    let title: String
    let systemImage: String
    var tint: Color = IWTheme.accent
    var guide: MetricGuide? = nil
    var identifier: String? = nil
    /// Image derrière la carte, toujours assez sombre pour un titre blanc.
    var backdrop: WeatherSky? = nil
    @ViewBuilder let page: () -> Page
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardPadding) {
            HStack(spacing: 4) {
                NavigationLink(destination: page) {
                    HStack(spacing: 8) {
                        Image(systemName: systemImage).font(IWTheme.sectionTitle()).foregroundStyle(backdrop == nil ? tint : .white).accessibilityHidden(true)
                        Text(title).font(IWTheme.sectionTitle()).foregroundStyle(backdrop == nil ? IWTheme.textPrimary : .white)
                        if backdrop == nil { DisclosureChevron().accessibilityHidden(true) }
                        else { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.88)).accessibilityHidden(true) }
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .iw_accessibility_id(identifier)
                Spacer()
                if let guide = guide ?? .named(title) { GuideButton(guide: guide) }
            }
            content.labeledContentStyle(CardValueStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IWTheme.cardPadding)
        .background { if let backdrop { backdrop.clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius, style: .continuous)) } }
        .iw_card()
    }
}

/// Une phrase simple sous le titre d'une carte.
struct PlainHint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Énergie du jour

struct ReadinessCard: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        AthleteCard(title: "Énergie du jour", systemImage: "battery.75percent", tint: IWTheme.metricElevation, guide: .readiness, identifier: "readiness-card") {
            ReadinessView()
        } content: {
            AthleteState(rows: 2, label: "Calcul de l’énergie du jour") { athlete in
                if let energy = athlete.energy {
                    EnergyGauge(energy: energy)
                    if let advice = athlete.readiness?.advice { Text(advice).font(.subheadline).foregroundStyle(IWTheme.textPrimary) }
                } else {
                    UnavailableNote(message: "Pas encore assez de nuits mesurées pour connaître ton habitude.", systemImage: "moon.zzz",
                                    unlock: "porter la montre la nuit pendant deux à trois semaines.")
                }
            }
        }
        .task { await model.refresh_wellness() }
    }
}

/// Barre qui se vide au fil de la journée, avec le niveau du matin et l'heure de la dernière mesure.
struct EnergyGauge: View {
    let energy: DayEnergy

    private static func color(_ level: Double) -> Color {
        level >= 60 ? IWTheme.dynamic(light: 0x1E9E54, dark: 0x3CCB78) : level >= 30 ? IWTheme.dynamic(light: 0xD98200, dark: 0xF5A524) : IWTheme.dynamic(light: 0xD23B3B, dark: 0xFF6B6B)
    }

    private static func word(_ level: Double) -> String { level >= 80 ? "au maximum" : level >= 60 ? "bien rempli" : level >= 30 ? "à moitié" : "presque vide" }

    static func hour(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) ? time : Calendar.current.isDateInYesterday(date) ? "hier à \(time)" : date.formatted(.dateTime.day().month().hour().minute())
    }

    var body: some View {
        // Sans nouvelle mesure, la barre continue de descendre avec l'heure.
        TimelineView(.periodic(from: .now, by: 300)) { timeline in
            let level = energy.level(at: timeline.date), color = Self.color(level)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RisingNumber(value: level) { "\(Int($0.rounded()))" }.font(.system(.title, design: IWTheme.numbers, weight: .semibold)).foregroundStyle(IWTheme.textPrimary).monospacedDigit()
                    Text("sur 100 · \(Self.word(level))").font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textSecondary)
                    Spacer(minLength: 0)
                    Text("Estimation").font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
                if IWTheme.isLiquid {
                    LiquidGauge(level: level / 100, origin: Double(energy.morning) / 100, color: color).frame(height: 16)
                } else {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(IWTheme.separator)
                        // Ce qui a été dépensé depuis le réveil reste visible, en clair.
                        Capsule().fill(color.opacity(0.25)).frame(width: proxy.size.width * Double(energy.morning) / 100)
                        Capsule().fill(color).frame(width: max(9, proxy.size.width * level / 100))
                    }
                }
                .frame(height: 9)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(origin)
                    if let measured = energy.measuredAt { Text("Dernière mesure : \(Self.hour(measured))").accessibilityIdentifier("energy-measured") }
                }
                .font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Énergie du jour, estimation : \(Int(level.rounded())) sur 100, \(Self.word(level)). \(origin). \(energy.measuredAt.map { "Dernière mesure : \(Self.hour($0))" } ?? "")")
            .accessibilityIdentifier("energy-gauge")
        }
    }

    private var origin: String {
        let start = energy.wokeAt.map { "\(energy.morning) au réveil (\(Self.hour($0)))" } ?? "\(energy.morning) ce matin · nuit non mesurée"
        let spent = energy.efforts.reduce(0) { $0 + $1.points }
        return spent >= 1 ? "\(start) · séances −\(Int(spent.rounded()))" : start
    }
}

/// Évolution heure par heure depuis le réveil.
struct EnergyCurve: View {
    let energy: DayEnergy

    var body: some View {
        let now = Date(), points = energy.curve(until: now)
        if points.count >= 3 {
            Chart {
                ForEach(points, id: \.timestamp) { point in
                    AreaMark(x: .value("Heure", point.timestamp), y: .value("Énergie", point.value))
                        .foregroundStyle(LinearGradient(colors: [IWTheme.metricElevation.opacity(0.35), IWTheme.metricElevation.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Heure", point.timestamp), y: .value("Énergie", point.value)).foregroundStyle(IWTheme.metricElevation).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                ForEach(energy.efforts, id: \.end) { effort in
                    if effort.end >= points[0].timestamp {
                        PointMark(x: .value("Heure", effort.end), y: .value("Énergie", energy.level(at: effort.end))).foregroundStyle(IWTheme.metricHeartRate).symbolSize(60)
                            .annotation(position: .top) { Image(systemName: "figure.run").font(.caption2).foregroundStyle(IWTheme.textSecondary) }
                    }
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis { AxisMarks(values: [0, 50, 100]) { AxisGridLine().foregroundStyle(IWTheme.separator); AxisValueLabel().font(.caption2) } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.hour()).font(.caption2) } }
            .iw_draw()
            .frame(height: 130)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Énergie estimée depuis le réveil, de \(energy.morning) à \(Int(energy.level(at: now).rounded()))")
        }
    }
}

// MARK: - Condition physique

struct FitnessCard: View {
    @Environment(PhoneAppModel.self) private var model
    /// Ajoute les deux vitesses repères, qui viennent du même calcul.
    var showsThresholds = false

    var body: some View {
        AthleteCard(title: "Condition physique", systemImage: "figure.run.circle", tint: IWTheme.metricPower, guide: .fitness, identifier: "fitness-card") {
            LevelPage()
        } content: {
            AthleteState(rows: 2, label: "Calcul de la condition physique") { athlete in
                if let index = athlete.profile.index {
                    let trend = FitnessTrend(athlete.fitness)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let trend {
                            Image(systemName: trend.direction == .rising ? "arrow.up.right" : trend.direction == .falling ? "arrow.down.right" : "arrow.right")
                                .font(.title3.bold()).foregroundStyle(IWTheme.metricPower).accessibilityHidden(true)
                            Text(trend.direction.rawValue).font(.title2.bold()).foregroundStyle(IWTheme.textPrimary)
                            Spacer(minLength: 0)
                        }
                        Text("Indice").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                        Text(model.units.number(index, 1)).font(.title2.bold()).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                    PlainHint(trend.map { sentence($0) } ?? (model.digests.isReading ? "Première estimation : elle s’affine pendant la lecture de l’historique." : "Encore quelques semaines de sorties pour savoir si tu progresses."))
                    let history = athlete.fitness.suffix(26).map { PeriodBar(date: $0.date, value: $0.value) }
                    if history.count >= 3 {
                        TrendPlot(values: [], average: Array(history), tint: IWTheme.metricPower, format: { model.units.number($0, 1) },
                                  height: 90, identifier: "fitness-trend")
                    }
                    if showsThresholds {
                        LazyVGrid(columns: guidedColumns, spacing: IWTheme.cardSpacing) {
                            GuidedValue(title: "Allure au seuil", value: athlete.profile.thresholdSpeed.map { model.units.pace(ofSpeed: $0) }, guide: .threshold, note: "tenable 1 h environ")
                            GuidedValue(title: "VMA", value: athlete.profile.aerobicSpeed.map { Formatters.speed_string(kmh: $0 * 3.6, unitSystem: model.settings.unitSystem) }, guide: .aerobicSpeed, note: "tenable 6 min environ")
                        }
                    }
                } else if model.digests.isReading {
                    RowsSkeleton(rows: 2, label: "Calcul de la condition physique")
                } else {
                    UnavailableNote(message: "Pas encore assez de sorties pour l’estimer.", systemImage: "figure.run",
                                    unlock: "trois sorties dehors avec fréquence cardiaque en six semaines.")
                }
            }
        }
    }

    private func sentence(_ trend: FitnessTrend) -> String {
        let gap = "\(trend.change >= 0 ? "+" : "−")\(model.units.number(abs(trend.change), 1)) point en six semaines"
        return switch trend.direction {
        case .rising: "Ton endurance s’améliore : \(gap)."
        case .steady: "Ton endurance se maintient depuis six semaines."
        case .falling: "Ton endurance recule un peu : \(gap). Fréquent après une coupure ou de fortes chaleurs."
        }
    }
}

struct ReadinessBars: View {
    let components: [Readiness.Component]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(components) { part in
                HStack(spacing: 10) {
                    Text(part.title).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).frame(width: 128, alignment: .leading)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(IWTheme.separator)
                            if let score = part.score { Capsule().fill(IWTheme.accent).frame(width: max(5, proxy.size.width * score / 100)) }
                        }
                    }
                    .frame(height: 5)
                    Text(part.value).font(IWTheme.labelMedium()).monospacedDigit().foregroundStyle(IWTheme.textPrimary).frame(width: 64, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(part.title), \(part.score == nil ? "mesure absente" : part.value). \(part.detail)")
            }
        }
    }
}

struct ReadinessView: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                AthleteState(rows: 6, label: "Lecture des nuits") { athlete in
                    if let state = athlete.readiness {
                        summary(state)
                        if let energy = athlete.energy {
                            SectionCard(title: "Au fil de la journée", systemImage: "chart.line.downtrend.xyaxis", tint: IWTheme.metricElevation) {
                                EnergyGauge(energy: energy)
                                EnergyCurve(energy: energy)
                                PlainHint("Estimation : la barre descend de 3 points par heure depuis ton réveil, et davantage après une séance.")
                            }
                        }
                        if !state.unusual.isEmpty { unusual(state.unusual) }
                        ForEach(state.components) { component($0, state) }
                        history(athlete.wellness)
                        recovery(athlete.load)
                    } else {
                        UnavailableNote(message: "Aucune nuit ni mesure de repos lisible dans Santé.", systemImage: "moon.zzz",
                                        unlock: "porter la montre la nuit et autoriser iWorkout à lire sommeil, variabilité et FC au repos dans Santé.")
                    }
                }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("Énergie du jour").navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh_wellness() }
    }

    private func summary(_ state: Readiness) -> some View {
        SectionCard(title: "Récupération", systemImage: "bed.double", tint: IWTheme.metricElevation) {
            if let score = state.score {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(score)").font(.largeTitle.bold().monospacedDigit())
                    Text("sur 100 · \(state.label.lowercased())").font(.headline).foregroundStyle(IWTheme.textSecondary)
                    Spacer()
                    GuideButton(guide: .readiness, value: "\(score) / 100")
                }
                if let advice = state.advice { Text(advice).font(.subheadline) }
                if state.components.contains(where: { $0.score == nil }) {
                    Text("Calculée sans les repères manquants.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            } else {
                UnavailableNote(message: "Il manque des nuits de référence.", systemImage: "moon.zzz", unlock: "14 jours de mesures, dont 3 cette semaine.")
            }
        }
    }

    private func unusual(_ items: [String]) -> some View {
        SectionCard(title: "Inhabituel cette semaine", systemImage: "exclamationmark.circle", tint: IWTheme.metricPace) {
            ForEach(items, id: \.self) { Text($0).font(.subheadline) }
            Text("Repères comparés à tes deux derniers mois. Ce n’est pas un diagnostic.").font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func component(_ part: Readiness.Component, _ state: Readiness) -> some View {
        let guide: MetricGuide = switch part.kind {
        case .variability: .variability
        case .restingHeart: .restingHeart
        case .sleep: .sleep
        case .load: .ratio
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(part.title).font(IWTheme.sectionTitle())
                Spacer()
                Text(part.value).font(IWTheme.cardValue())
                GuideButton(guide: guide, value: part.value)
            }
            if part.kind == .variability, state.variability != nil { VariabilityRange(reading: nil).padding(.vertical, 6) }
            Text(part.detail).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(IWTheme.textPrimary)
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    @ViewBuilder private func history(_ days: [WellnessDay]) -> some View {
        let hrv = days.compactMap { day in day.hrv.map { DatedValue(date: day.day, value: $0) } }
        let rest = days.compactMap { day in day.restingHeart.map { DatedValue(date: day.day, value: $0) } }
        let sleep = days.suffix(30).compactMap { day in day.sleepSeconds.map { PeriodBar(date: day.day, value: $0 / 3_600) } }
        SectionCard(title: "Variabilité cardiaque", systemImage: "waveform.path.ecg", tint: IWTheme.metricPower) {
            if hrv.count >= 2 { NightTrend(values: hrv, tint: IWTheme.metricPower) { "\(Int($0.rounded())) ms" } }
            else { UnavailableNote(message: "Moins de deux nuits avec variabilité.", systemImage: "waveform.path.ecg", unlock: "porter la montre la nuit.") }
        }
        SectionCard(title: "FC au repos", systemImage: "heart.fill", tint: IWTheme.metricHeartRate) {
            if rest.count >= 2 { NightTrend(values: rest, tint: IWTheme.metricHeartRate) { "\(Int($0.rounded())) bpm" } }
            else { UnavailableNote(message: "Aucune FC au repos lisible.", systemImage: "heart", unlock: "autoriser « Fréquence cardiaque au repos » dans Santé.") }
        }
        SectionCard(title: "Sommeil sur 30 nuits", systemImage: "moon.zzz.fill", tint: IWTheme.accent) {
            if sleep.count >= 2 {
                PeriodBarChart(bars: sleep, unit: .day, tint: IWTheme.accent, format: { Formatters.short_hours($0) }, identifier: "sleep-bars", isDuration: true)
            } else { UnavailableNote(message: "Aucune nuit mesurée.", systemImage: "moon.zzz", unlock: "porter la montre la nuit.") }
        }
    }

    @ViewBuilder private func recovery(_ load: TrainingLoad) -> some View {
        SectionCard(title: "Après l’entraînement", systemImage: "hourglass", tint: IWTheme.accent) {
            if let hours = load.recoveryHours {
                HStack {
                    Text(hours < 1 ? "Récupération terminée selon la charge" : "Encore environ \(Int(hours.rounded())) h avant l’équilibre").font(.subheadline)
                    Spacer()
                    GuideButton(guide: .recoveryTime)
                }
            } else { UnavailableNote(message: "Moins de 42 jours d’historique.", systemImage: "calendar", unlock: "poursuivre les séances avec fréquence cardiaque.") }
        }
    }
}

/// Points quotidiens et moyenne sur sept jours.
struct NightTrend: View {
    let values: [DatedValue]
    let tint: Color
    let format: (Double) -> String

    var body: some View {
        TrendPlot(values: values, average: Self.average(values), tint: tint, format: format)
    }

    /// Fenêtre glissante, sur des valeurs triées par date.
    private static func average(_ values: [DatedValue]) -> [PeriodBar] {
        var result: [PeriodBar] = [], first = 0, sum = 0.0
        for (index, item) in values.enumerated() {
            sum += item.value
            while item.date.timeIntervalSince(values[first].date) >= 7 * 86_400 { sum -= values[first].value; first += 1 }
            let count = index - first + 1
            if count >= 3 { result.append(PeriodBar(date: item.date, value: sum / Double(count))) }
        }
        return result
    }
}

// MARK: - Observations

struct ObservationRow: View {
    let item: Insight

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: item.symbol).font(.subheadline).foregroundStyle(tint).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                Text(item.detail).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        switch item.tone {
        case .progress: IWTheme.metricElevation
        case .caution: IWTheme.metricPace
        case .neutral: IWTheme.accent
        }
    }
}

struct ObservationsCard: View {
    @Environment(PhoneAppModel.self) private var model
    var limit = 3

    var body: some View {
        AthleteCard(title: "Ce que disent tes données", systemImage: "sparkle.magnifyingglass", identifier: "observations-card") {
            ObservationsView()
        } content: {
            AthleteState(rows: 3, label: "Recherche d’évolutions") { athlete in
                if !athlete.observations.isEmpty {
                    ForEach(athlete.observations.prefix(limit)) { item in
                        NavigationLink { ObservationDetail(item: item) } label: { ObservationRow(item: item) }.buttonStyle(.plain)
                    }
                } else if model.digests.isWorking {
                    RowsSkeleton(rows: 3, label: "Recherche d’évolutions")
                } else {
                    UnavailableNote(message: "Pas encore assez d’historique pour une observation fiable.", systemImage: "clock",
                                    unlock: "quelques semaines de sorties avec fréquence cardiaque.")
                }
            }
        }
    }
}

struct ObservationsView: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                AthleteState(rows: 8, label: "Recherche d’évolutions") { athlete in
                    if athlete.observations.isEmpty {
                        if model.digests.isPreparing { IndexingNote(done: model.digests.done, total: model.digests.total) }
                        else { UnavailableNote(message: "Aucune évolution nette pour l’instant.", systemImage: "equal.circle") }
                    }
                    ForEach(athlete.observations) { item in
                        NavigationLink { ObservationDetail(item: item) } label: {
                            ObservationRow(item: item).padding(IWTheme.cardPadding)
                                .iw_card()
                        }
                        .buttonStyle(IWCardPressStyle())
                    }
                    if !athlete.pending.isEmpty {
                        SectionCard(title: "Pas encore possible", systemImage: "lock", tint: IWTheme.textSecondary) {
                            ForEach(athlete.pending, id: \.self) { Text($0).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary) }
                        }
                    }
                    Text("Une observation n’apparaît que si l’écart dépasse les variations habituelles entre tes sorties. Tout est calculé sur l’iPhone.")
                        .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("Observations").navigationBarTitleDisplayMode(.inline)
    }
}

struct ObservationDetail: View {
    @Environment(PhoneAppModel.self) private var model
    let item: Insight

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                Text(item.title).font(.title2.bold()).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                Text(item.detail).font(.body).foregroundStyle(IWTheme.textPrimary)
                SectionCard(title: "Les chiffres", systemImage: "number", tint: IWTheme.accent) {
                    ForEach(item.evidence, id: \.self) { fact in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.label).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                            Text(fact.value).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let caveat = item.caveat {
                    SectionCard(title: "À garder en tête", systemImage: "exclamationmark.bubble", tint: IWTheme.textSecondary) {
                        Text(caveat).font(.subheadline).foregroundStyle(IWTheme.textPrimary)
                    }
                }
                ForEach(item.sessions.compactMap { id in model.statistics_sessions.first { $0.id == id } }) { session in
                    NavigationLink { SessionDetailIOSView(session: session) } label: {
                        Label("Séance du \(session.startDate.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))))", systemImage: "figure.run")
                            .frame(minHeight: IWTheme.touchTarget)
                    }
                }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("Observation").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Valeurs repères

/// Valeur avec son nom et sa fiche, pour les grilles de repères.
struct GuidedValue: View {
    let title: String
    let value: String?
    let guide: MetricGuide
    var note: String? = nil
    var history: [PeriodBar] = []
    var format: (Double) -> String = { Formatters.number_string($0, decimals: 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(title).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).lineLimit(2)
                Spacer(minLength: 0)
                GuideButton(guide: guide, value: value, history: history, format: format)
            }
            Text(value ?? "Pas encore").font(value == nil ? IWTheme.labelMedium() : IWTheme.cardValue())
                .foregroundStyle(value == nil ? IWTheme.textSecondary : IWTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
            if let note { Text(note).font(.caption2).foregroundStyle(IWTheme.textSecondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, 10).padding(.vertical, 6)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius))
    }
}

let guidedColumns = [GridItem(.flexible(), spacing: IWTheme.cardSpacing), GridItem(.flexible(), spacing: IWTheme.cardSpacing)]
