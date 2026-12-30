import Charts
import SwiftUI
import iWorkoutShared

/// Écritures communes à la carte et à la page météo.
struct WeatherText {
    let imperial: Bool

    init(_ settings: AppSettings) { imperial = settings.unitSystem == .imperial }

    func speedValue(_ metersPerSecond: Double) -> Double { imperial ? UnitConversion.mph(from_kmh: metersPerSecond * 3.6) : metersPerSecond * 3.6 }
    var speedUnit: String { imperial ? "mph" : "km/h" }
    func speed(_ metersPerSecond: Double) -> String { "\(Formatters.number_string(speedValue(metersPerSecond), decimals: 0)) \(speedUnit)" }
    static func degrees(_ value: Double) -> String { value.rounded().formatted(.number.locale(.app).precision(.fractionLength(0))).replacingOccurrences(of: "-0", with: "0") + "°" }
    static func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }
    static func millimeters(_ value: Double) -> String { "\(Formatters.number_string(value, decimals: value < 10 ? 1 : 0)) mm" }
    /// Probabilité ou, quand elle contredit un ciel de pluie, la quantité prévue.
    static func rain(chance: Double?, amount: Double?, condition: WeatherCondition?) -> String? {
        if condition?.isWet == true, (chance ?? 0) < 30 { return amount.flatMap { $0 >= 0.1 ? millimeters($0) : nil } }
        return chance.map(percent)
    }
    static func hour(_ date: Date) -> String { AppLanguage.hourText(Calendar.current.component(.hour, from: date)) }
    static func time(_ date: Date) -> String { date.text(date: .omitted, time: .shortened) }
    static func uv(_ value: Double) -> String {
        switch value.rounded() { case ..<3: tr("faible"); case ..<6: tr("modéré"); case ..<8: tr("élevé"); case ..<11: tr("très élevé"); default: tr("extrême") }
    }
}

/// Pointe vers où souffle le vent, comme sur la carte des parcours.
struct WindArrow: View {
    let from: Double
    var body: some View {
        Image(systemName: "arrow.up").rotationEffect(.degrees(WindMath.travel_direction(from_degrees: from)))
            .accessibilityLabel(tr(grouped: "Vent venant de \(WindMath.cardinal_name(from))"))
    }
}

/// Page détaillée : maintenant, 24 heures, mesures, semaine, air et pollens.
struct LocalConditionsPage: View {
    private enum Curve: String, CaseIterable, Identifiable {
        case temperature = "Temp.", rain = "Pluie", gusts = "Rafales", uv = "UV"
        var id: String { rawValue }
    }

    @Environment(PhoneAppModel.self) private var model
    @State private var curve = Curve.temperature

    private var text: WeatherText { WeatherText(model.settings) }

    var body: some View {
        ScrollView {
            VStack(spacing: IWTheme.sectionSpacing) {
                if let weather = model.local.weather {
                    let outlook = model.local.outlook
                    now(weather, outlook)
                    if let outlook, !outlook.upcoming(24, from: Date()).isEmpty {
                        if let best = outlook.bestHour(from: Date()) { advice(best) }
                        hours(outlook)
                    }
                    measures(weather, outlook)
                    if let outlook, outlook.days.count > 1 { week(outlook.days) }
                }
                if let air = model.local.air { AirPanel(air: air) }
                if model.local.weather == nil, model.local.air == nil {
                    UnavailableNote(message: tr("Aucune mesure pour le moment. Reviens à l’accueil pour l’activer ou réessayer."), systemImage: "cloud")
                }
                if let weather = model.local.weather {
                    Text(tr(grouped: "Prévisions Open-Meteo pour une zone d’environ dix kilomètres, relevé de \(WeatherText.time(weather.observedAt))."))
                        .font(.caption).foregroundStyle(IWTheme.textSecondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, IWTheme.marginH).padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(tr("Météo et pollens")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh_local(force: true) }
    }

    private func heading(_ title: String, _ symbol: String, guide: MetricGuide? = nil) -> some View {
        HStack(spacing: 4) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent).accessibilityAddTraits(.isHeader)
            GuideDot(title: title, guide: guide)
        }
    }

    // MARK: - Maintenant

    private func now(_ weather: WeatherSnapshot, _ outlook: WeatherOutlook?) -> some View {
        OverviewPanel {
            heading(model.local.place ?? tr("Autour de toi"), "location.fill", guide: .temperature)
            HStack(spacing: 16) {
                WeatherGlyph(symbol: weather.displaySymbol).font(.system(size: 52)).frame(width: 72)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(WeatherText.degrees(weather.temperatureCelsius))C").font(.system(size: 46, weight: .semibold, design: IWTheme.numbers)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                    Text([weather.condition?.label, tr("ressenti \(WeatherText.degrees(weather.apparentTemperatureCelsius))")].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                    if let day = outlook?.today(Date()) {
                        Text(tr(grouped: "Min \(WeatherText.degrees(day.low)) · max \(WeatherText.degrees(day.high))")).font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                    }
                }
            }
            if let outlook {
                let rain = rainNote(weather, outlook)
                Label(rain ?? tr("Pas de pluie annoncée dans les 24 h"), systemImage: rain == nil ? "umbrella" : "umbrella.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(IWTheme.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weather-now")
    }

    private func rainNote(_ weather: WeatherSnapshot, _ outlook: WeatherOutlook) -> String? {
        let date = Date()
        if weather.condition?.isWet == true || (weather.precipitationIntensityMmH ?? 0) > 0 {
            let end = outlook.nextDry(from: date).map { tr(", jusque vers \(WeatherText.hour($0.date))") } ?? tr(", au moins 24 h")
            return (weather.condition == .snow ? tr("Neige") : tr("Pluie")) + tr(" en ce moment") + end
        }
        return outlook.nextRain(from: date).map { ($0.condition == .snow ? tr("Neige") : tr("Pluie")) + tr(" probable vers \(WeatherText.hour($0.date))") }
    }

    private func advice(_ hour: WeatherOutlook.Hour) -> some View {
        let today = Calendar.current.isDateInToday(hour.date)
        let facts = [tr("ressenti \(WeatherText.degrees(hour.feels ?? hour.temperature))"), hour.rainChance.map { tr("pluie \(WeatherText.percent($0))") },
                     hour.gustMs.map { tr("rafales \(text.speed($0))") }].compactMap { $0 }
        return OverviewPanel {
            heading(tr("Meilleur moment pour courir"), "figure.run")
            Text(tr(grouped: "\(today ? tr("Aujourd’hui") : tr("Demain")) vers \(WeatherText.hour(hour.date))")).font(.title3.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            Text(facts.joined(separator: " · ")).font(.subheadline).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            Text(tr("Suggestion d’iWorkout pour les 24 h à venir, de jour : température douce, peu de pluie, peu de vent et UV modérés."))
                .font(.caption).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weather-advice")
    }

    // MARK: - 24 heures

    private func hours(_ outlook: WeatherOutlook) -> some View {
        let hours = outlook.upcoming(24, from: Date())
        return OverviewPanel {
            heading(tr("Les 24 prochaines heures"), "clock")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(hours) { hour in
                        VStack(spacing: 7) {
                            Text(hour.id == hours.first?.id ? tr("Maint.") : WeatherText.hour(hour.date)).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            WeatherGlyph(symbol: hour.symbol).font(.title3).frame(height: 26)
                            Text(WeatherText.degrees(hour.temperature)).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                            Text(WeatherText.rain(chance: hour.rainChance, amount: hour.rain, condition: hour.condition) ?? "–").font(.caption2).foregroundStyle(IWTheme.metricRain)
                            if let from = hour.windFrom { WindArrow(from: from).font(.caption.weight(.bold)).foregroundStyle(IWTheme.accent) }
                            Text((hour.gustMs ?? hour.windMs).map { Formatters.number_string(text.speedValue($0), decimals: 0) } ?? "–").font(.caption2).foregroundStyle(IWTheme.textSecondary)
                        }
                        .monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([WeatherText.hour(hour.date), hour.condition?.label, "\(WeatherText.degrees(hour.temperature))C", WeatherText.rain(chance: hour.rainChance, amount: hour.rain, condition: hour.condition).map { tr("pluie \($0)") },
                                             hour.gustMs.map { tr("rafales \(text.speed($0))") }].compactMap { $0 }.joined(separator: ", "))
                    }
                }
                .padding(.vertical, 2)
            }
            Text(tr(grouped: "Température, pluie (probabilité ou quantité), direction et force des rafales en \(text.speedUnit).")).font(.caption).foregroundStyle(IWTheme.textSecondary)
            Divider()
            Picker(tr("Courbe"), selection: $curve) { ForEach(Curve.allCases) { Text(tr(stored: $0.rawValue)).tag($0) } }.pickerStyle(.segmented)
            plot(hours)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weather-hours")
    }

    @ViewBuilder private func plot(_ hours: [WeatherOutlook.Hour]) -> some View {
        let points: [(date: Date, value: Double)] = hours.compactMap { hour in
            let value: Double? = switch curve {
            case .temperature: hour.temperature
            case .rain: hour.rainChance
            case .gusts: hour.gustMs.map(text.speedValue)
            case .uv: hour.uv
            }
            return value.map { (hour.date, $0) }
        }
        let color = switch curve { case .temperature: IWTheme.metricPace; case .rain: IWTheme.metricRain; case .gusts: IWTheme.metricCadence; case .uv: IWTheme.metricPower }
        let unit = switch curve { case .temperature: "°"; case .rain: tr(" %"); case .gusts: " \(text.speedUnit)"; case .uv: "" }
        if points.count > 1, let high = points.max(by: { $0.value < $1.value }), let low = points.min(by: { $0.value < $1.value }) {
            let ceiling = curve == .rain ? 100 : max(high.value * 1.1, curve == .uv ? 3 : 10)
            Text(high.value == 0 ? tr("Zéro sur toute la période") : tr("Maximum \(Formatters.number_string(high.value, decimals: 0))\(unit) vers \(WeatherText.hour(high.date))"))
                .font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textSecondary)
            Chart(points, id: \.date) { point in
                if curve == .temperature {
                    LineMark(x: .value(tr("Heure"), point.date), y: .value(curve.rawValue, point.value)).interpolationMethod(.monotone).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                } else {
                    BarMark(x: .value(tr("Heure"), point.date, unit: .hour), y: .value(curve.rawValue, point.value), width: .ratio(0.62)).foregroundStyle(color).cornerRadius(2)
                }
            }
            .chartYScale(domain: curve == .temperature ? (low.value - 2).rounded(.down)...(high.value + 2).rounded(.up) : 0...ceiling)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                    AxisGridLine().foregroundStyle(IWTheme.separator)
                    AxisValueLabel { if let date = value.as(Date.self) { Text(WeatherText.hour(date)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(IWTheme.separator)
                    AxisValueLabel { if let raw = value.as(Double.self) { Text(Formatters.number_string(raw, decimals: 0)).font(.caption2).foregroundStyle(IWTheme.textSecondary) } }
                }
            }
            .frame(height: 140)
            .accessibilityLabel(tr(grouped: "\(tr(stored: curve.rawValue)) : de \(Formatters.number_string(low.value, decimals: 0)) à \(Formatters.number_string(high.value, decimals: 0))\(unit)"))
        } else {
            UnavailableNote(message: tr("Aucune prévision pour cette mesure."), systemImage: "chart.xyaxis.line")
        }
    }

    // MARK: - Mesures

    private struct Tile: Identifiable {
        let title: String, symbol: String, value: String
        var note: String?
        var id: String { title }
    }

    private func tiles(_ weather: WeatherSnapshot, _ outlook: WeatherOutlook?) -> [Tile] {
        let date = Date(), hour = outlook?.upcoming(1, from: date).first, day = outlook?.today(date)
        var tiles: [Tile] = []
        if let gust = weather.windGustMs { tiles.append(Tile(title: tr("Rafales"), symbol: "wind", value: text.speed(gust), note: day?.gustMs.map { tr("jusqu’à \(text.speed($0)) aujourd’hui") })) }
        if let wind = weather.windSpeedMs { tiles.append(Tile(title: tr("Vent moyen"), symbol: "wind.circle", value: text.speed(wind), note: weather.windFromDegrees.map { tr("vient de \(WindMath.cardinal_name($0))") })) }
        if let humidity = weather.humidity { tiles.append(Tile(title: tr("Humidité"), symbol: "humidity", value: WeatherText.percent(humidity * 100), note: hour?.dewPoint.map { tr("point de rosée \(WeatherText.degrees($0))") })) }
        if let rain = day?.rain { tiles.append(Tile(title: tr("Pluie du jour"), symbol: "drop", value: WeatherText.millimeters(rain), note: day?.rainChance.flatMap { $0 < 30 && rain >= 0.1 ? nil : tr("probabilité \(WeatherText.percent($0))") })) }
        if let uv = hour?.uv { tiles.append(Tile(title: tr("Indice UV"), symbol: "sun.max", value: Formatters.number_string(uv, decimals: 0), note: "\(WeatherText.uv(uv))\(day?.uv.map { tr(" · max \(Formatters.number_string($0, decimals: 0))") } ?? "")")) }
        if let clouds = hour?.clouds { tiles.append(Tile(title: tr("Nuages"), symbol: "cloud", value: WeatherText.percent(clouds * 100))) }
        if let meters = hour?.visibilityMeters { tiles.append(Tile(title: tr("Visibilité"), symbol: "eye", value: Formatters.distance_string(meters: meters, unitSystem: model.settings.unitSystem))) }
        if let pressure = weather.pressureHpa {
            let trend = outlook?.pressureTrend(at: date).map { abs($0) < 1 ? tr("stable") : $0 > 0 ? tr("en hausse") : tr("en baisse") }
            tiles.append(Tile(title: tr("Pression"), symbol: "barometer", value: "\(Int(pressure.rounded())) hPa", note: trend))
        }
        if let sunrise = day?.sunrise, let sunset = day?.sunset {
            let light = Int(sunset.timeIntervalSince(sunrise) / 60)
            tiles.append(Tile(title: tr("Lever du soleil"), symbol: "sunrise", value: WeatherText.time(sunrise), note: tr("\(light / 60) h \(String(format: "%02d", light % 60)) de jour")))
            tiles.append(Tile(title: tr("Coucher du soleil"), symbol: "sunset", value: WeatherText.time(sunset), note: remaining(sunset)))
        }
        return tiles
    }

    private func remaining(_ sunset: Date) -> String {
        let minutes = Int(sunset.timeIntervalSinceNow / 60)
        return minutes <= 0 ? tr("déjà couché") : minutes < 60 ? tr("dans \(minutes) min") : tr("dans \(minutes / 60) h \(String(format: "%02d", minutes % 60))")
    }

    private func measures(_ weather: WeatherSnapshot, _ outlook: WeatherOutlook?) -> some View {
        OverviewPanel {
            heading(tr("En détail"), "list.bullet.rectangle")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 18) {
                ForEach(tiles(weather, outlook)) { tile in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Label(tile.title, systemImage: tile.symbol).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            GuideDot(title: tile.title, value: tile.value)
                        }
                        Text(tile.value).font(.system(.title3, design: IWTheme.numbers, weight: .semibold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                        if let note = tile.note { Text(note).font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weather-measures")
    }

    // MARK: - Semaine

    private func week(_ days: [WeatherOutlook.Day]) -> some View {
        let low = days.map(\.low).min() ?? 0, span = max(1, (days.map(\.high).max() ?? 1) - low)
        return OverviewPanel {
            heading(tr("Les jours à venir"), "calendar")
            ForEach(days) { day in
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Text(Calendar.current.isDateInToday(day.date) ? tr("Auj.") : day.date.formatted(.dateTime.locale(.app).weekday(.abbreviated)).capitalized)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).frame(width: 44, alignment: .leading)
                        WeatherGlyph(symbol: day.condition?.symbol() ?? "cloud.fill").font(.body).frame(width: 28)
                        Text(WeatherText.degrees(day.low)).foregroundStyle(IWTheme.textSecondary).frame(width: 32, alignment: .trailing)
                        GeometryReader { bar in
                            Capsule().fill(IWTheme.separator)
                            Capsule().fill(LinearGradient(colors: [IWTheme.metricRain, IWTheme.metricPace], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, bar.size.width * (day.high - day.low) / span)).offset(x: bar.size.width * (day.low - low) / span)
                        }
                        .frame(height: 6)
                        Text(WeatherText.degrees(day.high)).foregroundStyle(IWTheme.textPrimary).frame(width: 32, alignment: .leading)
                    }
                    .font(.subheadline).monospacedDigit()
                    HStack(spacing: 14) {
                        let amount = day.rain.flatMap { $0 >= 0.1 ? WeatherText.millimeters($0) : nil }
                        let chance = day.rainChance.flatMap { $0 < 30 && amount != nil ? nil : WeatherText.percent($0) }
                        if chance != nil || amount != nil { Label([chance, amount].compactMap { $0 }.joined(separator: " · "), systemImage: "drop.fill").foregroundStyle(IWTheme.metricRain) }
                        if let gust = day.gustMs {
                            HStack(spacing: 4) {
                                if let from = day.windFrom { WindArrow(from: from).fontWeight(.bold).foregroundStyle(IWTheme.accent) }
                                Text(tr(grouped: "rafales \(text.speed(gust))"))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary).padding(.leading, 54)
                }
                .accessibilityElement(children: .combine)
                if day.id != days.last?.id { Divider() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weather-week")
    }
}

extension WeatherOutlook {
    func today(_ date: Date) -> Day? { days.first { Calendar.current.isDate($0.date, inSameDayAs: date) } }

    #if DEBUG
    /// Prévisions simulées, seulement pour les vérifications.
    static func demo(_ now: WeatherSnapshot) -> WeatherOutlook {
        let start = Calendar.current.startOfDay(for: now.observedAt)
        let hours = (0..<168).map { index -> Hour in
            let clock = Double(index % 24), warm = sin((clock - 9) / 24 * 2 * .pi)
            var hour = Hour(date: start.addingTimeInterval(Double(index) * 3_600), temperature: 14 + 5 * warm, isDay: (8..<18).contains(index % 24))
            hour.feels = hour.temperature - 1.5; hour.humidity = 0.6 - 0.15 * warm; hour.dewPoint = 8
            hour.rainChance = max(0, 60 * sin(Double(index) / 9)); hour.rain = (hour.rainChance ?? 0) > 45 ? 0.7 : 0
            hour.code = (hour.rain ?? 0) > 0 ? 61 : index % 5 == 0 ? 0 : 2
            hour.windMs = 3.9; hour.gustMs = 6 + 3 * cos(Double(index) / 6); hour.windFrom = 220 + 3 * clock
            hour.uv = max(0, 4 * sin((clock - 8) / 10 * .pi)) * (hour.isDay ? 1 : 0); hour.clouds = 0.55; hour.visibilityMeters = 18_000; hour.pressure = 1_018 - clock / 3
            return hour
        }
        let days = (0..<7).map { index -> Day in
            let date = start.addingTimeInterval(Double(index) * 86_400)
            var day = Day(date: date, low: 9 - Double(index % 3), high: 19 - Double(index % 4) * 1.5)
            day.code = [2, 61, 3, 0, 80, 2, 1][index]; day.sunrise = date.addingTimeInterval(8.75 * 3_600); day.sunset = date.addingTimeInterval(17.02 * 3_600)
            day.uv = 4; day.rain = [0, 4.2, 0.4, 0, 6.1, 0, 0][index]; day.rainChance = [20, 85, 40, 5, 90, 10, 0][index]; day.gustMs = 8 + Double(index); day.windFrom = 200 + Double(index) * 25
            return day
        }
        return WeatherOutlook(now: now, hours: hours, days: days)
    }
    #endif
}
