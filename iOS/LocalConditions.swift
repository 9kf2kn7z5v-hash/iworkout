import CoreLocation
import Observation
import SwiftUI
import iWorkoutShared

/// Météo, air et pollens de l'endroit où se trouve l'iPhone, pour l'accueil.
/// Une seule position approximative est demandée ; rien n'est conservé.
@MainActor
@Observable
final class LocalConditions: NSObject, CLLocationManagerDelegate {
    enum Phase { case needsPermission, denied, loading, ready, failed }

    private(set) var phase = Phase.loading
    private(set) var outlook: WeatherOutlook?
    private(set) var air: AirSnapshot?
    private(set) var place: String?
    var weather: WeatherSnapshot? { outlook?.now }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var updatedAt = Date.distantPast
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var waiting: CheckedContinuation<CLLocation?, Never>?
    @ObservationIgnored private var locality: ((TrackCoordinate) async -> String?)?

    override init() {
        super.init()
        manager.delegate = self
        // Une météo locale n'a pas besoin de mieux, et la réponse est bien plus rapide.
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Question du système, posée seulement quand la personne le demande.
    func allow() { manager.requestWhenInUseAuthorization() }

    /// Relit les conditions si elles ont plus d'un quart d'heure, ou tout de suite avec `force`.
    func refresh(force: Bool = false, locality: @escaping (TrackCoordinate) async -> String?) async {
        self.locality = locality
        #if DEBUG
        if LaunchArguments.is_demo_mode, LaunchArguments.value("--demo-network") == nil { return use_demo() }
        #endif
        switch manager.authorizationStatus {
        case .notDetermined: phase = .needsPermission; return
        case .denied, .restricted: phase = .denied; return
        default: break
        }
        guard force || weather == nil || Date().timeIntervalSince(updatedAt) > 15 * 60 else { return }
        let task = refreshing ?? Task { await load() }
        refreshing = task
        await task.value
        refreshing = nil
    }

    private func load() async {
        if weather == nil { phase = .loading }
        guard let position = await position() else { return fail() }
        // Un dixième de degré, environ dix kilomètres : la position exacte ne quitte pas l'iPhone.
        let latitude = (position.coordinate.latitude * 10).rounded() / 10
        let longitude = (position.coordinate.longitude * 10).rounded() / 10
        async let sky = WeatherOutlook.fetch(latitude: latitude, longitude: longitude)
        async let breath = AirQualityService.fetch(latitude: latitude, longitude: longitude, at: Date())
        let answers = await (sky, breath)
        guard answers.0 != nil || answers.1 != nil else { return fail() }
        outlook = answers.0
        air = answers.1
        updatedAt = Date()
        phase = .ready
        place = await locality?(TrackCoordinate(latitude: position.coordinate.latitude, longitude: position.coordinate.longitude))
    }

    /// Un relevé récent reste affiché quand le réseau manque ; au-delà de trois heures il serait trompeur.
    private func fail() {
        guard weather == nil || Date().timeIntervalSince(updatedAt) > 3 * 3_600 else { return }
        outlook = nil
        air = nil
        phase = .failed
    }

    private func position() async -> CLLocation? {
        if let known = manager.location, known.timestamp.timeIntervalSinceNow > -30 * 60 { return known }
        guard waiting == nil else { return nil }
        return await withCheckedContinuation { waiting = $0; manager.requestLocation() }
    }

    private func answer(_ location: CLLocation?) {
        waiting?.resume(returning: location)
        waiting = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in answer(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in answer(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if let locality { await refresh(locality: locality) } }
    }

    #if DEBUG
    private func use_demo() {
        let now = Date()
        let weather = WeatherSnapshot(observedAt: now, fetchedAt: now, latitude: 48.8, longitude: 2.4, temperatureCelsius: 17.6, apparentTemperatureCelsius: 16.2,
                                  humidity: 0.58, windSpeedMs: 3.9, windGustMs: 7.8, windFromDegrees: 240, conditionCode: LaunchArguments.value("--demo-sky") ?? "wmo-2", symbolName: "cloud.sun")
        outlook = .demo(weather)
        air = ConditionsCenter.demo_air(now)
        place = "Vincennes"
        phase = .ready
    }
    #endif
}

// MARK: - Carte de l'accueil

struct LocalConditionsCard: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @ScaledMetric(relativeTo: .largeTitle) private var degreeSize = 42.0
    private var local: LocalConditions { model.local }

    var body: some View {
        AthleteCard(title: tr("Météo et pollens"), systemImage: backdrop == nil ? "cloud.sun" : local.weather?.displaySymbol ?? "cloud.sun", identifier: "conditions-card", backdrop: backdrop,
                    opensWhole: local.phase == .ready) {
            LocalConditionsPage()
        } content: {
            switch local.phase {
            case .loading: RowsSkeleton(rows: 2, label: tr("Lecture de la météo"))
            case .needsPermission:
                invitation(tr("Ta position approximative sert à trouver la météo et les pollens autour de toi."), tr("Afficher la météo d’ici")) { local.allow() }
            case .denied:
                invitation(tr("La position est refusée : la météo d’ici ne peut pas être lue."), tr("Ouvrir Réglages")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .failed:
                invitation(tr("La météo est injoignable pour le moment."), tr("Réessayer")) { Task { await model.refresh_local(force: true) } }
            case .ready:
                VStack(alignment: .leading, spacing: 12) {
                    if let weather = local.weather { sky(weather) }
                    if let air = local.air { breath(air) }
                }
            }
        }
        // Au retour dans l'app aussi : la météo du matin ne vaut plus le soir.
        .task(id: scenePhase) { if scenePhase == .active { await model.refresh_local() } }
    }

    /// Ciel du moment. Sans état du ciel connu, la carte reste unie : rien n'est inventé.
    private var backdrop: WeatherSky? {
        guard local.phase == .ready, let weather = local.weather, let condition = weather.condition else { return nil }
        var light = SkyLight(date: Date(), latitude: weather.latitude, longitude: weather.longitude)
        #if DEBUG
        if let wanted = LaunchArguments.value("--demo-light").flatMap(SkyLight.init) { light = wanted }
        #endif
        return WeatherSky(condition: condition, light: light)
    }

    private var primary: Color { backdrop == nil ? IWTheme.textPrimary : .white }
    private var secondary: Color { backdrop == nil ? IWTheme.textSecondary : .white.opacity(0.88) }
    private var accent: Color { backdrop == nil ? IWTheme.accent : .white }

    private var text: WeatherText { WeatherText(model.settings) }

    private func sky(_ weather: WeatherSnapshot) -> some View {
        let day = local.outlook?.today(Date())
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .center, spacing: 14) {
                    Text(WeatherText.degrees(weather.temperatureCelsius)).font(.system(size: degreeSize, weight: .light, design: IWTheme.numbers)).monospacedDigit().foregroundStyle(primary)
                        .accessibilityLabel("\(WeatherText.degrees(weather.temperatureCelsius))C")
                    wind(weather)
                    Spacer(minLength: 0)
                    if backdrop == nil { WeatherGlyph(symbol: weather.displaySymbol).font(.system(size: 26)).accessibilityHidden(true) }
                }
                Text([weather.condition?.label, tr("ressenti \(WeatherText.degrees(weather.apparentTemperatureCelsius))"), local.place].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.footnote).foregroundStyle(secondary)
            }
            if let day {
                Rectangle().fill(backdrop == nil ? IWTheme.separator : .white.opacity(0.3)).frame(height: 0.5)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { facts(day, spread: true) }
                    VStack(alignment: .leading, spacing: 6) { facts(day, spread: false) }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("conditions-weather")
    }

    /// Les rafales d'abord ; le vent moyen seulement si elles manquent.
    @ViewBuilder private func wind(_ weather: WeatherSnapshot) -> some View {
        if let speed = weather.windGustMs ?? weather.windSpeedMs {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if let from = weather.windFromDegrees { WindArrow(from: from).font(.caption2.weight(.semibold)).foregroundStyle(accent) }
                    Text(text.speed(speed)).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(primary)
                }
                Text([weather.windGustMs == nil ? tr("vent") : tr("rafales"), weather.windFromDegrees.map(WindMath.cardinal_name)].compactMap { $0 }.joined(separator: " "))
                    .font(.caption2).foregroundStyle(secondary)
            }
        }
    }

    @ViewBuilder private func facts(_ day: WeatherOutlook.Day, spread: Bool) -> some View {
        fact("thermometer.low", "\(WeatherText.degrees(day.low)) / \(WeatherText.degrees(day.high))", tr("Minimum et maximum"))
        if let rain = WeatherText.rain(chance: day.rainChance, amount: day.rain, condition: day.condition) {
            if spread { Spacer(minLength: 8) }
            fact("drop", rain, tr("Pluie"))
        }
        if let sunrise = day.sunrise, let sunset = day.sunset {
            if spread { Spacer(minLength: 8) }
            fact("sunrise", WeatherText.time(sunrise), tr("Lever du soleil"))
            if spread { Spacer(minLength: 8) }
            fact("sunset", WeatherText.time(sunset), tr("Coucher du soleil"))
        }
    }

    private func fact(_ symbol: String, _ value: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 12, weight: .light)).foregroundStyle(accent)
            Text(value).font(.caption).monospacedDigit().foregroundStyle(primary)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(label) \(value)")
    }

    private func breath(_ air: AirSnapshot) -> some View {
        let present = air.species.filter { $0.level != .none }
        let pollen = present.first.map { tr("Pollen \($0.level.label.lowercased())") } ?? (air.hasPollen ? tr("Aucun pollen") : nil)
        return HStack(spacing: 6) {
            if let pollen {
                dot(present.first?.level.color ?? IWTheme.metricElevation)
                Text(pollen).foregroundStyle(primary)
                if !present.isEmpty { Text(present.map { $0.species.label.lowercased() }.joined(separator: ", ")).foregroundStyle(secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if let quality = air.quality {
                dot(quality.color)
                Text(tr(grouped: "Air \(quality.label.lowercased())")).foregroundStyle(primary).layoutPriority(1)
            }
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("conditions-pollen")
    }

    /// Cerclé de blanc sur un ciel : la couleur reste nette quel que soit le fond.
    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6).padding(backdrop == nil ? 0 : 1).background { if backdrop != nil { Circle().fill(.white) } }
    }

    private func invitation(_ message: String, _ action: String, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            UnavailableNote(message: message, systemImage: "location")
            Button(action, action: perform).font(.subheadline.weight(.semibold)).frame(minHeight: IWTheme.touchTarget).accessibilityIdentifier("conditions-action")
        }
    }
}
