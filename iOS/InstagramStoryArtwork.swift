import SwiftUI
import iWorkoutShared

/// Informations d'une story. Toutes sont affichées par défaut et chacune peut être retirée.
enum StoryElement: String, CaseIterable, Identifiable, Codable {
    case date, city, route, distance, time, pace, heart, weather, temperature, humidity
    var id: String { rawValue }
    var label: String {
        switch self {
        case .date: tr("Date")
        case .city: tr("Ville")
        case .route: tr("Tracé")
        case .distance: tr("Distance")
        case .time: tr("Temps")
        case .pace: tr("Allure moyenne")
        case .heart: tr("FC moyenne")
        case .weather: tr("Météo")
        case .temperature: tr("Température")
        case .humidity: tr("Humidité")
        }
    }
    var icon: String {
        switch self {
        case .date: "calendar"
        case .city: "mappin.and.ellipse"
        case .route: "point.topleft.down.to.point.bottomright.curvepath"
        case .distance: "ruler"
        case .time: "stopwatch"
        case .pace: "speedometer"
        case .heart: "heart.fill"
        case .weather: "cloud.sun.fill"
        case .temperature: "thermometer.medium"
        case .humidity: "humidity.fill"
        }
    }
}

/// Corrections saisies pour la story. Elles ne modifient jamais les données de la séance.
struct StoryCorrections: Codable, Equatable {
    var city: String?
    var condition: WeatherCondition?
    var temperature: Double?
    /// En pourcentage.
    var humidity: Double?

    private static func key(_ id: UUID) -> String { "story-corrections-" + id.uuidString }

    static func load(_ id: UUID) -> StoryCorrections {
        UserDefaults.standard.data(forKey: key(id)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? StoryCorrections()
    }

    func save(_ id: UUID) {
        if self == StoryCorrections() { UserDefaults.standard.removeObject(forKey: Self.key(id)) }
        else if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key(id)) }
    }
}

/// Valeurs prêtes à dessiner. Une valeur absente n'est pas remplacée : son emplacement disparaît.
struct StoryContent {
    let activity: String
    let date: Date
    let distance: String?
    let distanceUnit: String
    let time: String
    let pace: String?
    let heart: String?
    let geometry: RouteGeometry?
    let measuredCity: String?
    let measuredWeather: WeatherSnapshot?
    var corrections = StoryCorrections()
    var hidden: Set<StoryElement> = []

    init(session: RunningSession, place: String?, unitSystem: UnitSystem) {
        activity = tr(stored: session.activityTypeName)
        date = session.startDate
        let isMetric = unitSystem == .metric
        distance = session.distanceMeters > 0 ? Formatters.number_string(session.distanceMeters / (isMetric ? 1_000 : 1_609.344), decimals: 2) : nil
        distanceUnit = isMetric ? "km" : "mi"
        time = Formatters.duration_string(seconds: session.activeDuration)
        pace = session.distanceMeters > 0 ? session.avgPaceSecPerKm.map { Formatters.pace_string(sec_per_km: $0, unitSystem: unitSystem) } : nil
        heart = session.avgHeartRate.map { "\(Int($0.rounded())) bpm" }
        geometry = RouteGeometry(points: session.gpsPoints, activityTypeName: session.activityTypeName) ?? RouteGeometry(shape: session.routeShape)
        measuredCity = place?.components(separatedBy: " / ").first
        measuredWeather = session.weather.last
    }

    var city: String? { (corrections.city ?? measuredCity).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
    var condition: WeatherCondition? { corrections.condition ?? measuredWeather?.condition }
    var temperature: Double? { corrections.temperature ?? measuredWeather?.temperatureCelsius }
    var humidity: Double? { corrections.humidity ?? measuredWeather?.humidity.map { $0 * 100 } }
    var conditionSymbol: String? { condition?.symbol(night: measuredWeather?.isNight ?? false) }

    func is_available(_ element: StoryElement) -> Bool {
        switch element {
        case .date, .time: true
        case .city: city != nil
        case .route: geometry != nil
        case .distance: distance != nil
        case .pace: pace != nil
        case .heart: heart != nil
        case .weather: condition != nil
        case .temperature: temperature != nil
        case .humidity: humidity != nil
        }
    }
    func shows(_ element: StoryElement) -> Bool { !hidden.contains(element) && is_available(element) }
}

enum StoryTemplate: Int, CaseIterable, Identifiable {
    case classic, strama, morning, target, race, redTrack, orangeEvent, terracotta, cycling, whiteTrack, emptyTrack
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .classic: "iWorkout"
        case .strama: tr("Parcours sombre")
        case .morning: "Morning Run"
        case .target: tr("Objectif néon")
        case .race: "Running Race"
        case .redTrack: tr("Piste rouge")
        case .orangeEvent: "Run Event"
        case .terracotta: "Terracotta"
        case .cycling: tr("Parcours vert")
        case .whiteTrack: tr("Running blanc")
        case .emptyTrack: tr("Piste vide")
        }
    }

    enum Layout { case poster, panel, column }
    var layout: Layout {
        switch self {
        case .classic, .race, .redTrack, .whiteTrack, .emptyTrack: .poster
        case .strama, .orangeEvent, .terracotta: .panel
        case .morning, .target, .cycling: .column
        }
    }

    var accent: Color {
        switch self {
        case .classic: Color(red: 0.35, green: 0.86, blue: 1)
        case .strama: Color(red: 1, green: 0.47, blue: 0.12)
        case .morning, .whiteTrack, .emptyTrack: .white
        case .target, .race, .cycling: Color(red: 0.76, green: 1, blue: 0.10)
        case .redTrack, .terracotta: Color(red: 1, green: 0.91, blue: 0.24)
        case .orangeEvent: Color(red: 1, green: 0.55, blue: 0.20)
        }
    }

    var isCondensed: Bool { [.race, .terracotta, .whiteTrack, .emptyTrack, .morning].contains(self) }
}

/// Composition en 1080 × 1920. Les blocs se resserrent quand un élément est retiré.
struct InstagramStoryArtwork: View {
    let content: StoryContent
    let template: StoryTemplate

    var body: some View {
        ZStack {
            background
            Group {
                switch template.layout {
                case .poster: poster
                case .panel: panel
                case .column: column
                }
            }
            // Hauteurs réservées par Instagram à son interface.
            .padding(.top, 220).padding(.bottom, 250).padding(.horizontal, 84)
        }
        .frame(width: 1080, height: 1920)
        .clipped()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    @ViewBuilder private var background: some View {
        if template == .classic {
            LinearGradient(colors: [Color(red: 0.03, green: 0.08, blue: 0.16), Color(red: 0.07, green: 0.27, blue: 0.38)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Image("StoryPlate\(template.rawValue)").resizable().scaledToFill().frame(width: 1080, height: 1920).clipped()
            // Voile : les textes restent lisibles sur les zones claires des photos.
            // La piste vide est déjà assombrie : la moitié du voile suffit.
            LinearGradient(stops: [.init(color: .black.opacity(0.72), location: 0), .init(color: .black.opacity(0.30), location: 0.34),
                                   .init(color: .black.opacity(0.38), location: 0.58), .init(color: .black.opacity(0.84), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(template == .emptyTrack ? 0.5 : 1)
        }
    }

    // MARK: - Dispositions

    private var poster: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            Spacer(minLength: 30)
            if content.shows(.route) {
                route.frame(height: 640)
                Spacer(minLength: 30)
            }
            hero(size: 250)
            metrics.padding(.top, 34)
            weather.padding(.top, 48)
            signature.padding(.top, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            Spacer(minLength: 40)
            VStack(alignment: .leading, spacing: 40) {
                hero(size: 200)
                if content.shows(.route) { route.frame(height: 470) }
                metrics
                weather
            }
            .padding(52)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 56))
            signature.padding(.top, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            Spacer(minLength: 40)
            HStack(alignment: .bottom, spacing: 40) {
                VStack(alignment: .leading, spacing: 44) {
                    ForEach(values, id: \.0) { value in
                        VStack(alignment: .leading, spacing: 4) {
                            label(value.1, value.2)
                            Text(value.3).font(font(value.0 == .distance ? 132 : 82, .heavy)).foregroundStyle(value.0 == .distance ? template.accent : .white)
                                .lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
                        }
                    }
                }
                Spacer(minLength: 0)
                if content.shows(.route) { route.frame(width: 390, height: 720) }
            }
            weather.padding(.top, 60)
            signature.padding(.top, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Blocs

    private var date: String {
        let text = content.date.formatted(.dateTime.locale(.app).weekday(.wide).day().month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(content.activity.uppercased()).font(.system(size: 36, weight: .bold)).kerning(3).foregroundStyle(template.accent)
                .lineLimit(1).minimumScaleFactor(0.6)
            if content.shows(.city), let city = content.city {
                Text(city).font(font(104, .heavy)).lineLimit(2).minimumScaleFactor(0.5)
            }
            if content.shows(.date) {
                Text(date)
                    .font(.system(size: 44, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 12)
    }

    @ViewBuilder private func hero(size: CGFloat) -> some View {
        if content.shows(.distance), let distance = content.distance {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(distance).font(font(size, .heavy)).monospacedDigit()
                Text(content.distanceUnit).font(font(size * 0.38, .bold))
            }
            .foregroundStyle(template.accent)
            .lineLimit(1).minimumScaleFactor(0.5)
            .shadow(color: .black.opacity(0.4), radius: 14)
        }
    }

    private var values: [(StoryElement, String, String, String)] {
        var result: [(StoryElement, String, String, String)] = []
        if content.shows(.distance), let distance = content.distance { result.append((.distance, tr("Distance"), "ruler", distance + " " + content.distanceUnit)) }
        if content.shows(.time) { result.append((.time, tr("Temps"), "stopwatch", content.time)) }
        if content.shows(.pace), let pace = content.pace { result.append((.pace, tr("Allure moy."), "speedometer", pace)) }
        if content.shows(.heart), let heart = content.heart { result.append((.heart, tr("FC moyenne"), "heart.fill", heart)) }
        return result
    }

    @ViewBuilder private var metrics: some View {
        let shown = values.filter { $0.0 != .distance }
        if !shown.isEmpty {
            HStack(alignment: .top, spacing: 26) {
                ForEach(shown, id: \.0) { value in
                    VStack(alignment: .leading, spacing: 8) {
                        label(value.1, value.2)
                        Text(value.3).font(font(66, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func label(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(template.accent)
            Text(title)
        }
        .font(.system(size: 32, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(.white.opacity(0.92))
    }

    @ViewBuilder private var weather: some View {
        if content.shows(.weather) || content.shows(.temperature) || content.shows(.humidity) {
            HStack(spacing: 30) {
                if content.shows(.weather), let condition = content.condition, let symbol = content.conditionSymbol {
                    HStack(spacing: 18) {
                        Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 60))
                        Text(condition.label)
                    }
                }
                if content.shows(.temperature), let temperature = content.temperature {
                    weather_value("thermometer.medium", "\(Formatters.number_string(temperature, decimals: 0)) °C")
                }
                if content.shows(.humidity), let humidity = content.humidity {
                    weather_value("humidity.fill", tr("\(Formatters.number_string(humidity, decimals: 0)) %"))
                }
            }
            .font(.system(size: 42, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private func weather_value(_ icon: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(template.accent)
            Text(value).monospacedDigit()
        }
    }

    private var signature: some View {
        HStack(spacing: 14) {
            Image(systemName: "figure.run")
            Text("iWorkout")
        }
        .font(.system(size: 32, weight: .bold)).foregroundStyle(.white.opacity(0.75))
    }

    private var route: some View {
        StoryRoute(lines: content.geometry?.lines.map(\.coordinates) ?? [], color: template.accent)
            .frame(maxWidth: .infinity)
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        template.isCondensed ? .system(size: size, weight: weight).width(.condensed) : .system(size: size, weight: weight, design: .rounded)
    }
}

/// Tracé réel, sans relier les interruptions, avec départ et arrivée.
private struct StoryRoute: View {
    let lines: [[TrackCoordinate]]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let all = lines.flatMap { $0 }
            guard all.count >= 2, let first = all.first, let last = all.last else { return }
            let factor = max(0.01, cos(first.latitude * .pi / 180))
            let xs = all.map { $0.longitude * factor }, ys = all.map(\.latitude)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let dx = max(0.000001, maxX - minX), dy = max(0.000001, maxY - minY), inset: CGFloat = 24
            let scale = min((size.width - 2 * inset) / dx, (size.height - 2 * inset) / dy)
            guard scale > 0 else { return }
            let left = (size.width - dx * scale) / 2, top = (size.height - dy * scale) / 2
            func point(_ coordinate: TrackCoordinate) -> CGPoint {
                CGPoint(x: left + (coordinate.longitude * factor - minX) * scale, y: top + (maxY - coordinate.latitude) * scale)
            }
            var path = Path()
            for line in lines where line.count >= 2 {
                path.move(to: point(line[0]))
                for coordinate in line.dropFirst() { path.addLine(to: point(coordinate)) }
            }
            context.stroke(path, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 20, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            for (coordinate, fill) in [(first, Color.green), (last, Color.red)] {
                let center = point(coordinate)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 17, y: center.y - 17, width: 34, height: 34)), with: .color(.white))
                context.fill(Path(ellipseIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)), with: .color(fill))
            }
        }
    }
}

/// Choix du modèle, des éléments affichés et des corrections, puis partage de l'image.
struct InstagramStoryExportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    let place: String?
    @State private var content: StoryContent?
    @State private var template: StoryTemplate = .classic
    @State private var shared: SharedImage?
    @State private var failed = false
    @AppStorage("storyHiddenElements") private var storedHidden = ""
    @FocusState private var editing: Bool

    /// Assez petit pour que les données à cocher soient visibles dès l'ouverture.
    private static let preview: CGFloat = 0.165

    private struct SharedImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        NavigationStack {
            Group {
                if let content { editor(content) } else { ProgressView() }
            }
            .navigationTitle("Story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { editing = false }
                }
            }
        }
        .onAppear { if content == nil { prepare() } }
        // Le tracé ou la météo peuvent finir de se charger après l'ouverture.
        .onChange(of: [session.gpsPoints.count, session.weather.count]) { prepare() }
        .onChange(of: place) { prepare() }
        .sheet(item: $shared) { ShareSheet(items: [$0.image]) }
        .alert(tr("Image impossible à créer"), isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func prepare() {
        var value = StoryContent(session: session, place: place, unitSystem: model.settings.unitSystem)
        value.corrections = StoryCorrections.load(session.id)
        value.hidden = Set(storedHidden.split(separator: ",").compactMap { StoryElement(rawValue: String($0)) })
        content = value
    }

    private func editor(_ content: StoryContent) -> some View {
        ThemedForm {
            Section {
                InstagramStoryArtwork(content: content, template: template)
                    .scaleEffect(Self.preview, anchor: .topLeading)
                    .frame(width: 1080 * Self.preview, height: 1920 * Self.preview, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr(grouped: "Aperçu de la story, modèle \(template.name)"))
                    .accessibilityIdentifier("story-preview")
                gallery(content)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowSeparator(.hidden)
            elements(content)
            corrections(content)
        }
        .safeAreaInset(edge: .bottom) {
            if !editing {
                Button { share(content) } label: {
                    Label(tr("Partager ou enregistrer l’image"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32)
                }
                .iw_prominent()
                .padding(.horizontal).padding(.vertical, 8)
                .background(.bar)
                .accessibilityIdentifier("story-share")
            }
        }
    }

    /// Une pastille par donnée, cochée ou non : un appui l'ajoute à l'image ou l'en retire aussitôt.
    private func elements(_ content: StoryContent) -> some View {
        let available = StoryElement.allCases.filter(content.is_available)
        let absent = StoryElement.allCases.filter { !content.is_available($0) }
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Touche pour cocher ou décocher.")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                FlowLayout {
                    ForEach(available) { element in
                        let shown = content.shows(element)
                        Button { set(element, !shown) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: shown ? "checkmark.circle.fill" : "circle").foregroundStyle(shown ? IWTheme.accent : IWTheme.textSecondary)
                                Text(element.label).foregroundStyle(shown ? IWTheme.textPrimary : IWTheme.textSecondary)
                            }
                            .font(.subheadline.weight(.medium)).lineLimit(1)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .background(shown ? IWTheme.accent.opacity(0.14) : .clear, in: Capsule())
                            .overlay { Capsule().strokeBorder(shown ? IWTheme.accent.opacity(0.5) : IWTheme.separator, lineWidth: 1) }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(shown ? .isSelected : [])
                        .accessibilityIdentifier("story-element-\(element.rawValue)")
                    }
                }
                ForEach(Set(absent.map(missing)).sorted(), id: \.self) { reason in
                    Text("\(absent.filter { missing($0) == reason }.map(\.label).joined(separator: ", ")) : \(reason)").font(.caption).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .padding(.vertical, 4)
        } header: { Text(tr(grouped: "Données sur l’image · \(available.filter(content.shows).count) sur \(available.count)")) }
    }

    private func gallery(_ content: StoryContent) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(StoryTemplate.allCases) { item in
                    Button { template = item } label: {
                        VStack(spacing: 4) {
                            InstagramStoryArtwork(content: content, template: item)
                                .scaleEffect(0.06, anchor: .topLeading)
                                .frame(width: 64.8, height: 115.2, alignment: .topLeading)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(template == item ? Color.accentColor : .clear, lineWidth: 3) }
                            Text(item.name).font(.caption2).lineLimit(1)
                        }
                        .frame(width: 82)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("story-template-\(item.rawValue)")
                    .accessibilityAddTraits(template == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .frame(height: 140)
    }

    private func corrections(_ content: StoryContent) -> some View {
        Section {
            LabeledContent(tr("Ville")) {
                TextField(tr("Ville"), text: Binding(get: { content.corrections.city ?? content.measuredCity ?? "" }, set: { value in correct { $0.city = value } }))
                    .multilineTextAlignment(.trailing).focused($editing).accessibilityIdentifier("story-city")
            }
            Picker(tr("Météo"), selection: Binding(get: { content.condition }, set: { value in correct { $0.condition = value } })) {
                if content.condition == nil { Text(tr("Non renseignée")).tag(WeatherCondition?.none) }
                ForEach(WeatherCondition.allCases) { Label($0.label, systemImage: $0.symbol()).tag(WeatherCondition?.some($0)) }
            }
            .accessibilityIdentifier("story-condition")
            number(tr("Température"), unit: "°C", value: content.temperature, range: -60...60) { value in correct { $0.temperature = value } }
            number(tr("Humidité"), unit: "%", value: content.humidity, range: 0...100) { value in correct { $0.humidity = value } }
            if content.corrections != StoryCorrections() {
                Button(tr("Revenir aux données d’origine"), systemImage: "arrow.uturn.backward") { correct { $0 = StoryCorrections() } }
            }
        } header: { Text(tr("Corriger")) } footer: {
            Text(tr(grouped: "Les corrections ne changent que la story. Météo d’origine : \(content.measuredWeather?.source.label ?? tr("indisponible"))."))
        }
    }

    private func number(_ title: String, unit: String, value: Double?, range: ClosedRange<Double>, set: @escaping (Double) -> Void) -> some View {
        Stepper {
            LabeledContent(title, value: value.map { "\(Formatters.number_string($0, decimals: 0)) \(unit)" } ?? "—")
        } onIncrement: {
            set(min(range.upperBound, (value ?? 15).rounded() + 1))
        } onDecrement: {
            set(max(range.lowerBound, (value ?? 15).rounded() - 1))
        }
    }

    private func missing(_ element: StoryElement) -> String {
        switch element {
        case .city, .weather, .temperature, .humidity: tr("à renseigner dans « Corriger »")
        case .route: tr("séance sans parcours GPS")
        default: tr("non mesuré pendant cette séance")
        }
    }

    private func set(_ element: StoryElement, _ shown: Bool) {
        guard var value = content else { return }
        if shown { value.hidden.remove(element) } else { value.hidden.insert(element) }
        content = value
        storedHidden = value.hidden.map(\.rawValue).sorted().joined(separator: ",")
    }

    private func correct(_ change: (inout StoryCorrections) -> Void) {
        guard var value = content else { return }
        change(&value.corrections)
        content = value
        value.corrections.save(session.id)
    }

    private func share(_ content: StoryContent) {
        let renderer = ImageRenderer(content: InstagramStoryArtwork(content: content, template: template))
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: 1080, height: 1920)
        if let image = renderer.uiImage { shared = SharedImage(image: image) } else { failed = true }
    }
}
