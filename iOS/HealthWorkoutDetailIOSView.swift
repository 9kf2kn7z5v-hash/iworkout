import SwiftUI
import Charts
import MapKit
import iWorkoutShared

/// Les anciens imports peuvent contenir seulement les agrégats HealthKit.
/// Relire les séries à l'ouverture sans réécrire les données locales.
struct ImportedSessionDetailIOSView: View {
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    @State private var detail: RunningSession?

    var body: some View {
        Group {
            if let detail {
                SessionDetailIOSView(session: detail, readOnly: true)
            } else {
                ProgressView("Chargement des séries Santé…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .screen_background()
            }
        }
        .task {
            detail = await model.imported_detail_preview(session)
        }
    }
}

/// Même présentation détaillée pour les activités Santé et les séances locales.
/// La conversion reste en mémoire : consulter une activité ne l'importe pas.
struct HealthWorkoutDetailIOSView: View {
    @Environment(PhoneAppModel.self) private var model
    let workout: HealthWorkout
    @State private var session: RunningSession?
    @State private var loaded = false

    var body: some View {
        Group {
            if let session {
                SessionDetailIOSView(session: session, readOnly: true)
            } else if loaded {
                LegacyHealthWorkoutDetailView(workout: workout)
            } else {
                ProgressView("Chargement de l’activité…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .screen_background()
            }
        }
        .task {
            let full = await model.load_full_workout(workout)
            session = HealthWorkoutImporter.session(from: full, zones: model.settings.heartRateZones)
            loaded = true
        }
    }
}

/// Détail d'une activité importée de l'app Santé : statistiques, parcours,
/// météo historique et courbe cardio. Les données détaillées (courbe FC,
/// tracé GPS, séries) ne sont lues qu'à l'ouverture de la fiche : la liste
/// paginée ne porte que des résumés.
private struct LegacyHealthWorkoutDetailView: View {
    @Environment(PhoneAppModel.self) private var model
    /// Activité (résumé de la liste) ; remplacée par le détail complet lu à l'ouverture.
    @State private var workout: HealthWorkout
    /// Vrai quand les données détaillées de l'activité ont été lues (ou tentées).
    @State private var details_loaded = false

    init(workout: HealthWorkout) {
        _workout = State(initialValue: workout)
    }

    /// Météo historique chargée à l'ouverture (position de départ de l'activité).
    @State private var archivedWeather: WeatherSnapshot?
    @State private var weather_loaded = false

    /// Carte du parcours affichée en plein écran (déclenchée par un tap sur la miniature).
    @State private var map_fullscreen = false

    /// Métrique sélectionnée : son détail s'affiche en bas de page (tap sur une cellule).
    @State private var selected_metric: MetricSelection?

    /// Métriques cliquables de la grille ; chaque cas affiche sa section de détail.
    private enum MetricSelection {
        case duration
        case distance
        case pace
        case heartRate
        case energy
        case elevation
        case vo2max
        case gpsAccuracy
    }

    /// Petit indicateur chiffré (libellé + valeur) affiché sous les graphiques.
    private struct StatChip: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    /// Points de graphique identifiés par leur rang (horodatages non garantis uniques).
    private struct SamplePoint: Identifiable {
        let index: Int
        let timestamp: Date
        let value: Double
        var id: Int { index }
    }

    private static let titleDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()

    /// Heure de début de l'activité (« 12:33 »), affichée à droite de l'en-tête.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// Date courte de secours pour l'en-tête (« 13 déc. ») au-delà d'hier.
    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM"
        return formatter
    }()

    private let metrics_columns = [GridItem(.adaptive(minimum: 105), spacing: 8)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    header
                    if details_loaded {
                        if workout.routePoints.count >= 2 {
                            track_map
                        }
                        weather_section
                        metrics_card
                        metric_detail_section
                    } else {
                        detail_loading
                    }
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .onChange(of: selected_metric) { _, newValue in
                if newValue != nil {
                    withAnimation {
                        proxy.scrollTo("metric-detail", anchor: .bottom)
                    }
                }
            }
            .navigationTitle(Self.titleDateFormatter.string(from: workout.startDate))
            // Tab bar masquée sur le détail (IW-UI-01-C01) ; retour natif conservé.
            .toolbar(.hidden, for: .tabBar)
            .task {
                await load_full_details()
            }
            .fullScreenCover(isPresented: $map_fullscreen) {
                fullscreen_map
            }
        }
    }

    // MARK: - En-tête (présentation inspirée de l'app Fitness)

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 6) {
                Image(systemName: ActivityTypePresentation.icon(for: workout.activityTypeName))
                    .font(.title2)
                    .foregroundStyle(IWTheme.accent)
                Circle()
                    .fill(IWTheme.metricElevation)
                    .frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(day_label)
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textSecondary)
                Text(workout.activityTypeName)
                    .font(IWTheme.sectionTitle())
                    .foregroundStyle(IWTheme.textPrimary)
                Text(primary_measure_line)
                    .font(IWTheme.cardValue())
                    .monospacedDigit()
                    .foregroundStyle(IWTheme.metricDistance)
                Text("Enregistrée par \(workout.sourceName)")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            Spacer()
            Text(Self.timeFormatter.string(from: workout.startDate))
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textSecondary)
        }
    }

    /// Libellé de jour relatif (« Aujourd'hui », « Hier ») ou date courte.
    private var day_label: String {
        var result = Self.shortDateFormatter.string(from: workout.startDate)
        let calendar = Calendar.current
        if calendar.isDateInToday(workout.startDate) {
            result = "Aujourd'hui"
        } else if calendar.isDateInYesterday(workout.startDate) {
            result = "Hier"
        }
        return result
    }

    /// Mesure principale sous le titre : distance si disponible, sinon durée.
    private var primary_measure_line: String {
        var result = Formatters.duration_string(seconds: workout.duration)
        if let distance = workout.distanceMeters {
            result = Formatters.distance_string(meters: distance)
        }
        return result
    }

    // MARK: - Statistiques

    private var metrics_card: some View {
        SectionCard(title: "Statistiques", systemImage: "list.bullet.rectangle", tint: IWTheme.accent) {
            LazyVGrid(columns: metrics_columns, spacing: IWTheme.cardSpacing) {
                metric_cell("Durée", Formatters.duration_string(seconds: workout.duration), selection: .duration)
                metric_cell("Distance", distance_string(), selection: .distance)
                metric_cell("Allure moy.", pace_string(), selection: .pace)
                metric_cell("FC min", bpm_string(workout.minHeartRate), selection: .heartRate)
                metric_cell("FC moyenne", bpm_string(workout.avgHeartRate), selection: .heartRate)
                metric_cell("FC max", bpm_string(workout.maxHeartRate), selection: .heartRate)
                metric_cell("Calories actives", kcal_string(workout.activeEnergyKcal), selection: .energy)
                metric_cell("Dénivelé positif", elevation_string(), selection: .elevation)
                metric_cell("VO2max", vo2max_string(), selection: .vo2max)
                metric_cell("Précision GPS moy.", accuracy_string(workout.gpsMeanAccuracyMeters), selection: .gpsAccuracy)
                metric_cell("Précision GPS max.", accuracy_string(workout.gpsWorstAccuracyMeters), selection: .gpsAccuracy)
            }
        }
    }

    /// Cellule de métrique cliquable : sélectionne (ou désélectionne) son détail.
    private func metric_cell(_ title: String, _ value: String, selection: MetricSelection) -> some View {
        Button {
            toggle_selection(selection)
        } label: {
            MetricCard(title: title, value: value, size: .secondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(cell_border_color(for: selection), lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
    }

    /// Bordure d'accentuation quand la métrique est sélectionnée.
    private func cell_border_color(for selection: MetricSelection) -> Color {
        var result = Color.clear
        if selected_metric == selection {
            result = IWTheme.accent
        }
        return result
    }

    /// Bascule la sélection : retap sur la même métrique masque le détail.
    private func toggle_selection(_ selection: MetricSelection) {
        if selected_metric == selection {
            selected_metric = nil
        } else {
            selected_metric = selection
        }
    }

    // MARK: - Parcours

    private var track_map: some View {
        SectionCard(title: "Parcours", systemImage: "map", tint: IWTheme.metricDistance) {
            if let region = GPSMath.bounding_region(points: workout.routePoints) {
                track_map_view(region: region)
                    .frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
                    .onTapGesture {
                        map_fullscreen = true
                    }
            }
        }
    }

    /// Carte du parcours, réutilisée en miniature et en plein écran.
    private func track_map_view(region: MKCoordinateRegion) -> some View {
        Map(initialPosition: .region(region)) {
            MapPolyline(coordinates: workout.routePoints.map { $0.coordinate })
                .stroke(IWTheme.metricDistance, lineWidth: 3)
            if let first = workout.routePoints.first {
                Marker("Départ", systemImage: "circle.fill", coordinate: first.coordinate)
                    .tint(.green)
            }
            if let last = workout.routePoints.last {
                Marker("Arrivée", systemImage: "flag.checkered", coordinate: last.coordinate)
                    .tint(.red)
            }
        }
    }

    /// Carte en plein écran avec croix de fermeture en haut à droite.
    private var fullscreen_map: some View {
        ZStack(alignment: .topTrailing) {
            if let region = GPSMath.bounding_region(points: workout.routePoints) {
                track_map_view(region: region)
            }
            Button {
                map_fullscreen = false
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .padding(.top, 66)
            .padding(.trailing, 16)
            .accessibilityLabel("Fermer la carte")
        }
        .ignoresSafeArea()
    }

    // MARK: - Météo historique (archive Open-Meteo, chargée à l'ouverture)

    private var weather_section: some View {
        SectionCard(title: "Météo (archive Open-Meteo)", systemImage: "cloud.sun", tint: IWTheme.accent) {
            if !weather_loaded {
                ProgressView()
            } else if let weather = archivedWeather {
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        "\(Formatters.number_string(weather.temperatureCelsius, decimals: 0))°C (ressenti \(Formatters.number_string(weather.apparentTemperatureCelsius, decimals: 0))°C)",
                        systemImage: weather.symbolName
                    )
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
                    Label(wind_line(weather), systemImage: "wind")
                    if let humidity = weather.humidity {
                        Label("Humidité \(Formatters.number_string(humidity * 100, decimals: 0)) %", systemImage: "humidity")
                    }
                    Text("Observation du \(Self.titleDateFormatter.string(from: weather.observedAt))")
                        .font(IWTheme.label())
                        .foregroundStyle(IWTheme.textSecondary)
                }
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
            } else {
                UnavailableNote(message: "Météo indisponible pour cette activité.", systemImage: "cloud")
            }
        }
    }

    /// Charge le détail complet de l'activité (cache mémoire ou relecture
    /// ciblée HealthKit ±1 j), puis la météo archivée (positionnée sur le
    /// premier point du tracé, donc après le chargement des points GPS).
    private func load_full_details() async {
        let full = await model.load_full_workout(workout)
        workout = full
        details_loaded = true
        await load_archived_weather()
    }

    /// Indicateur de chargement discret affiché pendant la lecture des
    /// données détaillées de l'activité.
    private var detail_loading: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("Chargement des données de l'activité…")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    /// Charge la météo horaire la plus proche du début de l'activité
    /// (position : premier point du tracé ; sans tracé, pas de météo).
    /// Une seule requête par activité pendant la session (cache mémoire) ;
    /// le résultat est définitivement persisté à l'import de la séance.
    private func load_archived_weather() async {
        var snapshot: WeatherSnapshot?
        if let cached = await ArchivedWeatherCache.shared.cached(workout) {
            snapshot = cached
        } else {
            if let first = workout.routePoints.first {
                snapshot = await ArchiveWeatherService.fetch_closest(
                    latitude: first.latitude,
                    longitude: first.longitude,
                    referenceDate: workout.startDate
                )
                if let snapshot {
                    await ArchivedWeatherCache.shared.store(snapshot, for: workout)
                }
            }
        }
        archivedWeather = snapshot
        weather_loaded = true
    }

    // MARK: - Détail de la métrique sélectionnée

    /// Section sous les métriques : détail de la métrique sélectionnée.
    /// Absente par défaut (le graphique cardio n'est plus affiché automatiquement).
    @ViewBuilder
    private var metric_detail_section: some View {
        if let selection = selected_metric {
            metric_detail_view(selection)
                .id("metric-detail")
        }
    }

    @ViewBuilder
    private func metric_detail_view(_ selection: MetricSelection) -> some View {
        switch selection {
        case .duration:
            duration_detail
        case .distance:
            distance_detail
        case .pace:
            pace_detail
        case .heartRate:
            heart_rate_detail
        case .energy:
            energy_detail
        case .elevation:
            elevation_detail
        case .vo2max:
            vo2max_detail
        case .gpsAccuracy:
            gps_accuracy_detail
        }
    }

    /// En-tête commun des détails : titre à gauche, valeur principale à droite.
    private func detail_header(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(IWTheme.sectionTitle())
                .foregroundStyle(IWTheme.textPrimary)
            Spacer()
            Text(value)
                .font(IWTheme.cardValue())
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
        }
    }

    /// Rangée d'indicateurs (min / moyenne / max…) sous le graphique.
    private func stat_chips(_ chips: [StatChip], tint: Color = IWTheme.textSecondary) -> some View {
        let stats = chips.map { (label: $0.label, value: $0.value) }
        return ChartStatChips(stats: stats, tint: tint)
    }

    /// Ligne libellé / valeur pour les détails sans graphique.
    private func info_row(_ label: String, _ value: String) -> some View {
        DetailRow(title: label, value: value)
    }

    // -- Fréquence cardiaque

    private var heart_rate_detail: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Fréquence cardiaque", value: bpm_string(workout.avgHeartRate))
            if workout.heartRateSamples.isEmpty {
                UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "heart")
            } else {
                Chart(sample_points(workout.heartRateSamples)) { point in
                    LineMark(
                        x: .value("Temps", point.timestamp),
                        y: .value("bpm", point.value)
                    )
                    .foregroundStyle(IWTheme.metricHeartRate)
                    .interpolationMethod(.monotone)
                }
                .selectable_date_metric_chart(workout.heartRateSamples) { Formatters.number_string($0, decimals: 0) + " bpm" }
                .chartXAxis {
                    AxisMarks(format: .dateTime.hour().minute())
                }
                .chartYAxisLabel("bpm")
                .frame(height: 180)
                stat_chips([
                    StatChip(label: "Min", value: bpm_string(workout.minHeartRate)),
                    StatChip(label: "Moyenne", value: bpm_string(workout.avgHeartRate)),
                    StatChip(label: "Max", value: bpm_string(workout.maxHeartRate))
                ], tint: IWTheme.metricHeartRate)
            }
        }
    }

    // -- Allure

    private var pace_detail: some View {
        let paces = TrackSeries.filtered_pace_samples(from: workout.routePoints)
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Allure", value: pace_string())
            if paces.count < 2 {
                UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "speedometer")
            } else {
                Chart(sample_points(paces)) { point in
                    LineMark(
                        x: .value("Temps", point.timestamp),
                        y: .value("Allure", point.value)
                    )
                    .foregroundStyle(IWTheme.metricPace)
                    .interpolationMethod(.monotone)
                }
                .selectable_date_metric_chart(paces) { Formatters.pace_string(sec_per_km: $0) }
                .chartXAxis {
                    AxisMarks(format: .dateTime.hour().minute())
                }
                // Axe inversé : les allures rapides (petites valeurs) en haut.
                .chartYScale(domain: .automatic(reversed: true))
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let seconds = value.as(Double.self) {
                                Text(Formatters.pace_string(sec_per_km: seconds))
                            }
                        }
                    }
                }
                .frame(height: 180)
                stat_chips(pace_chips(), tint: IWTheme.metricPace)
                if let halves = TrackSeries.half_pace_split(from: workout.routePoints) {
                    half_pace_section(halves)
                }
            }
        }
    }

    /// Allures des deux moitiés et écart (split) signé avec pourcentage.
    private func half_pace_section(_ halves: HalfPaceSplit) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            info_row("1re moitié", Formatters.pace_string(sec_per_km: halves.firstHalfPaceSecPerKm))
            info_row("2e moitié", Formatters.pace_string(sec_per_km: halves.secondHalfPaceSecPerKm))
            info_row("Split (2e − 1re)", split_string(halves))
        }
        .padding(10)
        .background(IWTheme.background, in: RoundedRectangle(cornerRadius: 10))
    }

    /// Écart d'allure signé entre les deux moitiés, suivi de son pourcentage.
    private func split_string(_ halves: HalfPaceSplit) -> String {
        let split = halves.splitSecPerKm
        var sign = "+"
        if split < 0 {
            sign = "-"
        }
        var result = "\(sign)\(Int(abs(split).rounded())) s/km"
        if let percent = halves.splitPercent {
            var percentSign = "+"
            if percent < 0 {
                percentSign = "-"
            }
            result += " (\(percentSign)\(Formatters.number_string(abs(percent), decimals: 1)) %)"
        }
        return result
    }

    /// Indicateurs allure : moyenne officielle, allure ajustée à la pente et meilleur kilomètre.
    private func pace_chips() -> [StatChip] {
        var chips = [
            StatChip(label: "Moyenne", value: pace_string())
        ]
        if let adjusted = TrackSeries.grade_adjusted_pace_sec_per_km(from: workout.routePoints) {
            chips.append(StatChip(label: "Ajustée à la pente", value: Formatters.pace_string(sec_per_km: adjusted)))
        }
        if let bestKm = TrackSeries.best_kilometer_pace_sec_per_km(from: workout.routePoints) {
            chips.append(StatChip(label: "Meilleur km", value: Formatters.pace_string(sec_per_km: bestKm)))
        }
        return chips
    }

    // -- Distance

    private var distance_detail: some View {
        let distances = TrackSeries.cumulative_distance_samples(from: workout.routePoints)
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Distance", value: distance_string())
            if distances.count < 2 {
                UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "map")
            } else {
                Chart(sample_points(distances)) { point in
                    LineMark(
                        x: .value("Temps", point.timestamp),
                        y: .value("km", point.value / 1000.0)
                    )
                    .foregroundStyle(IWTheme.metricDistance)
                    .interpolationMethod(.monotone)
                }
                .selectable_date_metric_chart(distances) { Formatters.distance_string(meters: $0) }
                .chartXAxis {
                    AxisMarks(format: .dateTime.hour().minute())
                }
                .chartYAxisLabel("km")
                .frame(height: 180)
                stat_chips(distance_chips(totalMeters: workout.distanceMeters ?? 0), tint: IWTheme.metricDistance)
            }
        }
    }

    /// Indicateurs distance : total et vitesse moyenne.
    private func distance_chips(totalMeters: Double) -> [StatChip] {
        var chips = [StatChip(label: "Total", value: Formatters.distance_string(meters: totalMeters))]
        if workout.duration > 0 && totalMeters > 0 {
            let kmh = (totalMeters / 1000.0) / (workout.duration / 3600.0)
            chips.append(StatChip(label: "Vitesse moy.", value: "\(Formatters.number_string(kmh, decimals: 1)) km/h"))
        }
        return chips
    }

    // -- Altitude / dénivelé

    private var elevation_detail: some View {
        let altitudes = TrackSeries.altitude_samples(from: workout.routePoints)
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Altitude", value: elevation_string())
            if altitudes.count < 2 {
                UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "mountain.2")
            } else {
                Chart(sample_points(altitudes)) { point in
                    LineMark(
                        x: .value("Temps", point.timestamp),
                        y: .value("m", point.value)
                    )
                    .foregroundStyle(IWTheme.metricElevation)
                    .interpolationMethod(.monotone)
                }
                .selectable_date_metric_chart(altitudes) { Formatters.number_string($0, decimals: 1) + " m" }
                .chartXAxis {
                    AxisMarks(format: .dateTime.hour().minute())
                }
                .chartYAxisLabel("m")
                .frame(height: 180)
                stat_chips(elevation_chips(from: altitudes), tint: IWTheme.metricElevation)
            }
        }
    }

    /// Indicateurs altitude : min, max et dénivelé positif cumulé.
    private func elevation_chips(from altitudes: [MetricSample]) -> [StatChip] {
        let values = altitudes.map { $0.value }
        return [
            StatChip(label: "Min", value: meters_string(values.min())),
            StatChip(label: "Max", value: meters_string(values.max())),
            StatChip(label: "Dénivelé +", value: elevation_string())
        ]
    }

    // -- Précision GPS

    private var gps_accuracy_detail: some View {
        let accuracies = TrackSeries.accuracy_samples(from: workout.routePoints)
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Précision GPS", value: accuracy_string(workout.gpsMeanAccuracyMeters))
            if accuracies.count < 2 {
                UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "location.circle")
            } else {
                Chart(sample_points(accuracies)) { point in
                    LineMark(
                        x: .value("Temps", point.timestamp),
                        y: .value("m", point.value)
                    )
                    .foregroundStyle(IWTheme.accent)
                    .interpolationMethod(.monotone)
                }
                .selectable_date_metric_chart(accuracies) { Formatters.number_string($0, decimals: 1) + " m" }
                .chartXAxis {
                    AxisMarks(format: .dateTime.hour().minute())
                }
                // Axe inversé : la meilleure précision (petite valeur) en haut.
                .chartYScale(domain: .automatic(reversed: true))
                .chartYAxisLabel("m")
                .frame(height: 180)
                stat_chips(accuracy_chips(from: accuracies), tint: IWTheme.accent)
            }
        }
    }

    /// Indicateurs précision : moyenne, meilleure (min) et pire (max).
    private func accuracy_chips(from accuracies: [MetricSample]) -> [StatChip] {
        let values = accuracies.map { $0.value }
        return [
            StatChip(label: "Moyenne", value: accuracy_string(RunningMath.mean(values))),
            StatChip(label: "Meilleure", value: accuracy_string(values.min())),
            StatChip(label: "Pire", value: accuracy_string(values.max()))
        ]
    }

    // -- Détails sans graphique (durée, calories, VO2max)

    private var duration_detail: some View {
        let endDate = workout.endDate
        return VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Durée", value: Formatters.duration_string(seconds: workout.duration))
            info_row("Début", Self.timeFormatter.string(from: workout.startDate))
            info_row("Fin", Self.timeFormatter.string(from: endDate))
        }
    }

    private var energy_detail: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "Calories actives", value: kcal_string(workout.activeEnergyKcal))
            energy_rows
        }
    }

    @ViewBuilder
    private var energy_rows: some View {
        if let kcal = workout.activeEnergyKcal {
            if workout.duration > 0 {
                info_row("Par heure", "\(Formatters.number_string(kcal / (workout.duration / 3600.0), decimals: 0)) kcal/h")
            }
            if let distance = workout.distanceMeters, distance > 0 {
                info_row("Par kilomètre", "\(Formatters.number_string(kcal / (distance / 1000.0), decimals: 0)) kcal/km")
            }
        } else {
            UnavailableNote(message: "Aucune donnée enregistrée.", systemImage: "flame")
        }
    }

    private var vo2max_detail: some View {
        VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
            detail_header(title: "VO2max", value: vo2max_string())
            if workout.vo2maxMlPerKgMin != nil {
                Text("Estimation calculée par la source à l'issue de l'activité.")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            } else {
                Text("Non disponible pour cette activité (seule la montre calcule cette estimation).")
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private func sample_points(_ samples: [MetricSample]) -> [SamplePoint] {
        var points: [SamplePoint] = []
        for (index, sample) in samples.enumerated() {
            points.append(SamplePoint(index: index, timestamp: sample.timestamp, value: sample.value))
        }
        return points
    }

    // MARK: - Valeurs dérivées

    /// Dénivelé positif cumulé depuis le tracé GPS (mètres, nil si non calculable).
    private var elevation_gain_meters: Double? {
        var result: Double?
        if workout.routePoints.count >= 2 {
            var gain = 0.0
            var previousAltitude: Double?
            for point in workout.routePoints {
                if point.altitude >= 0 {
                    if let previousAltitude {
                        let delta = point.altitude - previousAltitude
                        if delta > 0 {
                            gain += delta
                        }
                    }
                    previousAltitude = point.altitude
                }
            }
            if gain > 0 {
                result = gain
            }
        }
        return result
    }

    /// Ligne vent : vitesse, sens de déplacement (provenance => destination) et rafales.
    /// Les champs absents ne sont pas affichés (jamais un zéro fictif).
    private func wind_line(_ weather: WeatherSnapshot) -> String {
        var line = "Vent --"
        if let windSpeedMs = weather.windSpeedMs, let windFromDegrees = weather.windFromDegrees {
            let speed = Formatters.number_string(WindMath.kmh(from_ms: windSpeedMs), decimals: 0)
            let fromPoint = WindMath.cardinal_name(windFromDegrees)
            line = "Vent \(speed) km/h, \(fromPoint)"
            if let travelDegrees = weather.travelDirectionDegrees {
                let toPoint = WindMath.cardinal_name(travelDegrees)
                line += " => \(toPoint)"
            }
            if let windGustMs = weather.windGustMs, windGustMs > 0 {
                let gusts = Formatters.number_string(WindMath.kmh(from_ms: windGustMs), decimals: 0)
                line += " · rafales \(gusts) km/h"
            }
        }
        return line
    }

    // MARK: - Formats locaux

    private func distance_string() -> String {
        var result = "--"
        if let distance = workout.distanceMeters {
            result = Formatters.distance_string(meters: distance)
        }
        return result
    }

    private func pace_string() -> String {
        var result = "--"
        if let pace = workout.avgPaceSecPerKm {
            result = Formatters.pace_string(sec_per_km: pace)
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

    private func vo2max_string() -> String {
        var result = "--"
        if let value = workout.vo2maxMlPerKgMin {
            result = "\(Formatters.number_string(value, decimals: 1)) mL/min/kg"
        }
        return result
    }

    private func meters_string(_ meters: Double?) -> String {
        var result = "--"
        if let meters {
            result = "\(Int(meters.rounded())) m"
        }
        return result
    }

    private func accuracy_string(_ meters: Double?) -> String {
        meters_string(meters)
    }

    private func elevation_string() -> String {
        var result = "--"
        if let gain = elevation_gain_meters {
            result = "\(Formatters.number_string(gain, decimals: 0)) m"
        }
        return result
    }
}

/// Cache mémoire de la météo archivée (IW-UI-01-C02) : le détail pré-import ne
/// re-demande pas Open-Meteo à chaque ouverture (résultat persisté à l'import).
private actor ArchivedWeatherCache {
    static let shared = ArchivedWeatherCache()
    private let store = SessionStore()

    func cached(_ workout: HealthWorkout) -> WeatherSnapshot? {
        guard let id = UUID(uuidString: workout.id) else { return nil }
        return store.load_weather(for: id).first
    }

    func store(_ snapshot: WeatherSnapshot, for workout: HealthWorkout) {
        guard let id = UUID(uuidString: workout.id) else { return }
        try? store.save_weather([snapshot], for: id)
    }
}
