import CoreLocation
import Foundation
import Observation
import iWorkoutShared

/// Météo, air, pollens et commune de toutes les activités.
///
/// Chaque réponse est écrite sur le disque à côté des séances et n'est plus jamais redemandée. Au
/// lancement tout est relu en une fois ; ce qui manque est ensuite complété en arrière-plan, des
/// activités les plus récentes aux plus anciennes, au rythme que les services acceptent.
@MainActor
@Observable
final class ConditionsCenter {
    private(set) var known: [UUID: SessionConditions] = [:]
    private(set) var places: [UUID: String] = [:]
    /// Activités encore à compléter pendant la passe en cours.
    private(set) var remaining = 0

    @ObservationIgnored private let store: SessionStore
    @ObservationIgnored private var weatherTasks: [UUID: Task<[WeatherSnapshot], Never>] = [:]
    @ObservationIgnored private var airTasks: [UUID: Task<AirSnapshot?, Never>] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var pass: Task<Void, Never>?
    /// Résultats de la passe, publiés par groupes : la liste n'est pas redessinée à chaque réponse.
    @ObservationIgnored private var pending: [UUID: SessionConditions] = [:]
    /// Communes par case d'environ 500 m : les sorties d'un même quartier ne coûtent qu'une demande.
    @ObservationIgnored private var cells: [String: String] = [:]
    @ObservationIgnored private var lastGeocoding = Date.distantPast
    @ObservationIgnored private var unsavedPlaces = 0

    init(store: SessionStore) { self.store = store }

    // MARK: - Lecture

    func conditions(_ entry: HistoryEntry) -> SessionConditions? {
        var value = entry.sessionID.flatMap { known[$0] } ?? SessionConditions()
        if case .session(let session) = entry, value.weather?.isSettled != true { value.weather = session.weather.last ?? value.weather }
        return value.weather == nil && value.air == nil ? nil : value
    }

    func place(_ entry: HistoryEntry) -> String? { entry.sessionID.flatMap { places[$0] } }

    /// Relit le disque une seule fois ; les appels suivants attendent la même lecture.
    func load() async {
        if let loading { return await loading.value }
        let store = self.store, url = Self.placesURL
        let task = Task {
            let read = await Task.detached(priority: .userInitiated) { () -> ([UUID: SessionConditions], PlaceArchive) in
                (store.load_conditions(), PlaceArchive.read(url))
            }.value
            // Une réponse reçue pendant la lecture est plus récente que le disque.
            known = read.0.merging(known) { _, fresh in fresh }
            places = read.1.places.merging(places) { _, fresh in fresh }
            cells = read.1.cells.merging(cells) { _, fresh in fresh }
        }
        loading = task
        await task.value
    }

    // MARK: - Une séance

    /// Séance complétée de sa météo : celle conservée, sinon l'archive Open-Meteo. Nil quand rien
    /// n'est disponible.
    func weather(for session: RunningSession, persist: Bool) async -> RunningSession? {
        let id = session.id
        let task = weatherTasks[id] ?? Task { await find_weather(session) }
        weatherTasks[id] = task
        let found = await task.value
        weatherTasks[id] = nil
        guard !found.isEmpty else { return nil }
        if found.contains(where: \.isSettled) { note(id) { $0.weather = found.last } }
        // La météo a déjà son propre petit fichier : la séance entière (1 Mo) n'est réécrite qu'à l'ouverture de sa fiche.
        if session.weather != found, persist {
            let store = self.store
            _ = try? await Task.detached(priority: .utility) { try store.update(id: id) { $0.weather = found } }.value
        }
        var current = session
        current.weather = found
        return current
    }

    private func find_weather(_ session: RunningSession) async -> [WeatherSnapshot] {
        let store = self.store, id = session.id
        let kept = await Task.detached(priority: .userInitiated) { store.load_weather(for: id) }.value
        if kept.contains(where: \.isSettled) { return kept }
        let known = kept.isEmpty ? session.weather : kept
        // La météo portée par Santé (sans ciel ni vent) ne sert que si Open-Meteo est injoignable.
        let isSettled = known.contains(where: \.isSettled)
        guard !isSettled || known.contains(where: ArchiveWeatherService.has_missing_fields),
              let area = Self.area(session),
              let hour = await ArchiveWeatherService.fetch_hourly(latitude: area.latitude, longitude: area.longitude, referenceDate: session.startDate)
        else {
            // Météo relevée pendant la séance : rangée avec les autres pour être retrouvée sans rien relire.
            if isSettled, kept.isEmpty { await Task.detached(priority: .utility) { try? store.save_weather(known, for: id) }.value }
            return known
        }
        let weather = isSettled
            ? known.map { ArchiveWeatherService.has_missing_fields($0) ? ArchiveWeatherService.merge_missing_fields(existing: $0, incoming: hour) : $0 }
            : ArchiveWeatherService.make_snapshot_from_observation(hour, latitude: area.latitude, longitude: area.longitude).map { [$0] } ?? known
        guard !weather.isEmpty else { return [] }
        // En cas d'échec d'écriture, le résultat reste consultable pour cette ouverture.
        await Task.detached(priority: .utility) { try? store.save_weather(weather, for: id) }.value
        return weather
    }

    /// Air et pollens de la séance. Une réponse vide est conservée aussi, une fois la journée passée.
    func air(for session: RunningSession) async -> AirSnapshot? {
        let id = session.id
        if let air = pending[id]?.air ?? known[id]?.air { return air }
        let task = airTasks[id] ?? Task { await find_air(session) }
        airTasks[id] = task
        let air = await task.value
        airTasks[id] = nil
        if let air { note(id) { $0.air = air } }
        return air
    }

    private func find_air(_ session: RunningSession) async -> AirSnapshot? {
        let store = self.store, id = session.id
        if let kept = await Task.detached(priority: .userInitiated, operation: { store.load_air(for: id) }).value { return kept }
        guard let area = Self.area(session),
              let air = await AirQualityService.fetch(latitude: area.latitude, longitude: area.longitude, at: session.startDate) else { return nil }
        if air.hasData || session.startDate < Date().addingTimeInterval(-3 * 86_400) {
            await Task.detached(priority: .utility) { try? store.save_air(air, for: id) }.value
        }
        return air
    }

    /// Commune de départ, et d'arrivée si elle diffère.
    func place(id: UUID, start: TrackCoordinate?, finish: TrackCoordinate?) async -> String? {
        await load()
        if let place = places[id] { return place }
        guard let start, let finish, let origin = await locality(start) else { return nil }
        var title = origin
        if abs(start.latitude - finish.latitude) + abs(start.longitude - finish.longitude) > 0.002,
           let destination = await locality(finish), destination != origin {
            title = origin + " / " + destination
        }
        guard !Task.isCancelled else { return nil }
        places[id] = title
        unsavedPlaces += 1
        // Pendant la passe de fond, le fichier entier n'est réécrit que toutes les 50 communes.
        if pass == nil || unsavedPlaces >= 50 { save_places() }
        return title
    }

    private func locality(_ point: TrackCoordinate) async -> String? {
        let cell = "\(Int((point.latitude * 200).rounded())),\(Int((point.longitude * 200).rounded()))"
        if let name = cells[cell] { return name }
        lastGeocoding = Date()
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let name = (try? await CLGeocoder().reverseGeocodeLocation(location))?.first?.locality else { return nil }
        cells[cell] = name
        return name
    }

    // MARK: - Tout l'historique

    /// Complète ce qui manque. Une seule passe à la fois ; elle s'arrête si le réseau ne répond plus
    /// et reprend à la prochaine ouverture, là où elle en était.
    func complete(_ entries: [HistoryEntry], shape: @escaping (HistoryEntry) async -> RouteShape?) {
        guard pass == nil else { return }
        pass = Task(priority: .utility) {
            await load()
            let missing = entries.filter { entry in entry.sessionID.map { !(known[$0]?.isComplete ?? false) } ?? false }
            remaining = missing.count
            var failures = 0
            for entry in missing {
                guard !Task.isCancelled, failures < 4 else { break }
                failures = await complete(entry, shape: await shape(entry)) ? 0 : failures + 1
                remaining -= 1
                if pending.count >= 12 { publish() }
            }
            publish()
            remaining = 0
            // Les communes viennent ensuite : Apple n'accepte que peu de recherches par minute.
            for entry in entries where failures < 4 && !Task.isCancelled {
                guard let id = entry.sessionID, places[id] == nil,
                      let geometry = RouteGeometry(shape: await shape(entry)), let start = geometry.start else { continue }
                let before = lastGeocoding
                let place = await place(id: id, start: start, finish: geometry.finish)
                if lastGeocoding != before { try? await Task.sleep(for: .seconds(place == nil ? 10 : 2)) }
            }
            save_places()
            pass = nil
        }
    }

    /// Faux seulement si le service n'a pas répondu.
    private func complete(_ entry: HistoryEntry, shape: RouteShape?) async -> Bool {
        // Sans parcours, le lieu est inconnu : aucune météo n'est supposée.
        guard entry.sessionID != nil, let start = RouteGeometry(shape: shape)?.start else { return true }
        let session = Self.located(entry, start)
        async let weather = weather(for: session, persist: false)
        async let air = air(for: session)
        let answers = await (weather, air)
        // Open-Meteo accepte 600 demandes par minute ; on reste très en dessous.
        try? await Task.sleep(for: .milliseconds(400))
        return answers.0?.weather.contains(where: \.isSettled) == true || answers.1 != nil
    }

    /// Une carte affichée passe avant la passe de fond.
    func complete_visible(_ entry: HistoryEntry, shape: RouteShape?) async {
        guard let id = entry.sessionID, let start = RouteGeometry(shape: shape)?.start else { return }
        await load()
        guard !(known[id]?.isComplete ?? false) else { return }
        let session = Self.located(entry, start)
        async let weather = weather(for: session, persist: false)
        async let air = air(for: session)
        _ = await (weather, air)
        publish()
    }

    // MARK: - Outils

    private func note(_ id: UUID, _ change: (inout SessionConditions) -> Void) {
        var value = pending[id] ?? known[id] ?? SessionConditions()
        change(&value)
        pending[id] = value
        // Hors d'une passe, la réponse s'affiche aussitôt.
        if pass == nil { publish() }
    }

    private func publish() {
        guard !pending.isEmpty else { return }
        known.merge(pending) { _, fresh in fresh }
        pending = [:]
    }

    private static func located(_ entry: HistoryEntry, _ start: TrackCoordinate) -> RunningSession {
        var session: RunningSession
        switch entry {
        case .session(let value): session = value
        case .healthWorkout(let workout):
            session = RunningSession(id: entry.sessionID ?? UUID(), startDate: workout.startDate, endDate: workout.endDate, sourceDevice: HealthWorkoutImporter.sourceDevice)
        }
        if session.routeShape == nil, session.gpsPoints.isEmpty {
            session.gpsPoints = [GPSSample(timestamp: session.startDate, latitude: start.latitude, longitude: start.longitude,
                                           altitude: 0, horizontalAccuracy: 5, speedMs: 0)]
        }
        return session
    }

    /// Point de départ au centième de degré (environ 1 km) : la position exacte n'est pas transmise.
    private static func area(_ session: RunningSession) -> (latitude: Double, longitude: Double)? {
        let start = session.gpsPoints.first.map { ($0.latitude, $0.longitude) }
            ?? RouteGeometry(shape: session.routeShape)?.start.map { ($0.latitude, $0.longitude) }
            ?? session.weather.first.map { ($0.latitude, $0.longitude) }
        return start.map { (($0.0 * 100).rounded() / 100, ($0.1 * 100).rounded() / 100) }
    }

    // MARK: - Communes conservées

    private struct PlaceArchive: Codable, Sendable {
        var places: [UUID: String] = [:]
        var cells: [String: String] = [:]

        static func read(_ url: URL) -> PlaceArchive {
            var archive = (try? Data(contentsOf: url)).flatMap { try? PropertyListDecoder().decode(PlaceArchive.self, from: $0) } ?? PlaceArchive()
            // Les premières versions rangeaient chaque commune dans les réglages.
            let prefix = "workout-place-"
            for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix(prefix) {
                if let id = UUID(uuidString: String(key.dropFirst(prefix.count))), let name = value as? String, archive.places[id] == nil { archive.places[id] = name }
            }
            return archive
        }
    }

    private static let placesURL = StorageLocation.support.appendingPathComponent("iWorkout", isDirectory: true).appendingPathComponent("places.plist")

    /// Aussi appelé quand l'app passe en arrière-plan.
    func save_places() {
        guard unsavedPlaces > 0 else { return }
        unsavedPlaces = 0
        let archive = PlaceArchive(places: places, cells: cells), url = Self.placesURL
        Task.detached(priority: .utility) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try? encoder.encode(archive).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    #if DEBUG
    /// Conditions simulées des séances de démonstration, sans réseau.
    func use_demo(_ sessions: [RunningSession]) {
        for session in sessions { known[session.id] = SessionConditions(weather: session.weather.last, air: Self.demo_air(session.startDate)) }
    }

    static func demo_air(_ date: Date) -> AirSnapshot {
        AirSnapshot(observedAt: date, fetchedAt: date, europeanAQI: 34, fineParticles: 8, coarseParticles: 12, nitrogenDioxide: 20, ozone: 41,
                    pollen: [.grass: .init(hour: 62, dayMean: 54), .birch: .init(hour: 14, dayMean: 12), .olive: .init(hour: 0, dayMean: 0), .alder: .init(hour: 0, dayMean: 0)])
    }
    #endif
}
