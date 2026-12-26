import Foundation
import HealthKit
import Observation
import iWorkoutShared

/// Versions de watchOS et d'iOS de chaque séance, et modèle de la montre, enregistrés une fois pour toutes.
///
/// Santé note le système qui a écrit chaque mesure : les anciennes séances retrouvent ainsi leur
/// vraie version, sans rien supposer. La version actuelle de l'iPhone ne sert que le jour même.
@MainActor
@Observable
final class SystemVersionsCenter {
    private(set) var known: [UUID: SystemVersions] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var pass: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?

    private struct Request: Sendable {
        let id: UUID
        /// Activité Santé d'origine ; nil pour une copie éditée ou réunie.
        let original: UUID?
        let start: Date
        let end: Date
        let recordedWatch: String?
        /// Séance enregistrée par iWorkout sur la montre.
        let isFromWatch: Bool
    }

    func load() async {
        if let loading { return await loading.value }
        let url = Self.url
        let task = Task {
            let read = await Task.detached(priority: .utility) {
                (try? Data(contentsOf: url)).flatMap { try? PropertyListDecoder().decode([UUID: SystemVersions].self, from: $0) } ?? [:]
            }.value
            known = read.merging(known) { stored, _ in stored }
        }
        loading = task
        await task.value
    }

    /// Séance ouverte : complétée aussitôt, même si la passe de fond ne l'a pas encore atteinte.
    func complete(_ session: RunningSession) async {
        await load()
        if let versions = known[session.id], versions.watch != nil, versions.phone != nil, versions.watchModel != nil { return }
        if await complete(Self.request(session)) { save() }
    }

    /// Tout l'historique, en arrière-plan. Les séances déjà réglées ne sont plus jamais relues.
    func complete(_ entries: [HistoryEntry]) {
        guard pass == nil else { return }
        pass = Task(priority: .utility) {
            await load()
            var changes = 0
            for entry in entries {
                guard let request = Self.request(entry), known[request.id]?.isSettled != true else { continue }
                if await complete(request) { changes += 1 }
                if changes >= 500 { save(); changes = 0 }
            }
            if changes > 0 { save() }
            pass = nil
        }
    }

    /// Vrai si quelque chose a été ajouté.
    private func complete(_ request: Request) async -> Bool {
        let found: SystemVersions
        #if DEBUG
        found = LaunchArguments.is_demo_mode ? SystemVersions(watch: request.recordedWatch, phone: Self.current_phone(on: request.start), watchModel: "Watch6,9")
            : await Self.find(request)
        #else
        found = await Self.find(request)
        #endif
        let before = known[request.id]
        var versions = before ?? SystemVersions()
        versions.complete(with: found, sessionStart: request.start)
        guard versions != before, versions != SystemVersions() else { return false }
        known[request.id] = versions
        return true
    }

    // MARK: - Demandes

    private static func request(_ session: RunningSession) -> Request {
        let isImported = session.sourceDevice == HealthWorkoutImporter.sourceDevice
        return Request(id: session.id, original: session.healthKitUUID.flatMap(UUID.init(uuidString:)) ?? (isImported ? session.id : nil),
                       start: session.startDate, end: session.endDate, recordedWatch: session.deviceInfo?.watchOSVersion,
                       isFromWatch: session.sourceDevice == "watch")
    }

    private static func request(_ entry: HistoryEntry) -> Request? {
        switch entry {
        case .session(let session): request(session)
        case .healthWorkout(let workout):
            entry.sessionID.map { Request(id: $0, original: $0, start: workout.startDate, end: workout.endDate, recordedWatch: nil, isFromWatch: false) }
        }
    }

    // MARK: - Santé

    nonisolated private static func find(_ request: Request) async -> SystemVersions {
        let store = HKHealthStore()
        var watch = request.recordedWatch, phone: String?, model: String?
        if let original = request.original {
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(predicates: [.workout(HKQuery.predicateForObject(with: original))], sortDescriptors: [], limit: 1)
            if let workout = try? await descriptor.result(for: store).first {
                watch = watch ?? version(workout, of: "Watch")
                model = watch_model(workout)
                phone = version(workout, of: "iPhone")
            }
        }
        if watch == nil || (model == nil && request.isFromWatch) {
            // À défaut, la montre qui mesurait le cœur pendant la séance. Son modèle n'est retenu que si
            // c'est bien elle qui a enregistré : une autre app a pu le faire à sa place.
            let beat = await sample(.heartRate, model: "Watch", from: request.start, to: request.end, newestFirst: false, store)
            watch = watch ?? beat.flatMap { version($0, of: "Watch") }
            if request.isFromWatch { model = model ?? beat.flatMap(watch_model) }
        }
        if phone == nil {
            // Les pas comptés par l'iPhone portent sa version : la mesure la plus proche dans la journée.
            let calendar = Calendar.current, day = calendar.startOfDay(for: request.start)
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? request.end
            phone = await sample(.stepCount, model: "iPhone", from: day, to: request.start, newestFirst: true, store).flatMap { version($0, of: "iPhone") }
            if phone == nil { phone = await sample(.stepCount, model: "iPhone", from: request.start, to: next, newestFirst: false, store).flatMap { version($0, of: "iPhone") } }
        }
        return SystemVersions(watch: watch, phone: phone ?? current_phone(on: request.start), watchModel: model)
    }

    nonisolated private static func current_phone(on date: Date) -> String? {
        Calendar.current.isDateInToday(date) ? SystemVersions.text(ProcessInfo.processInfo.operatingSystemVersion) : nil
    }

    nonisolated private static func watch_model(_ sample: HKSample) -> String? {
        sample.sourceRevision.productType.flatMap { $0.hasPrefix("Watch") ? $0 : nil }
    }

    nonisolated private static func version(_ sample: HKSample, of product: String) -> String? {
        guard sample.sourceRevision.productType?.hasPrefix(product) == true else { return nil }
        return SystemVersions.text(sample.sourceRevision.operatingSystemVersion)
    }

    nonisolated private static func sample(_ identifier: HKQuantityTypeIdentifier, model: String, from start: Date, to end: Date,
                                           newestFirst: Bool, _ store: HKHealthStore) async -> HKQuantitySample? {
        guard end > start else { return nil }
        let filter = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end),
            HKQuery.predicateForObjects(withDeviceProperty: HKDevicePropertyKeyModel, allowedValues: [model])
        ])
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: filter)],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: newestFirst ? .reverse : .forward)], limit: 1)
        return try? await descriptor.result(for: store).first
    }

    // MARK: - Disque

    private static let url = StorageLocation.support.appendingPathComponent("iWorkout", isDirectory: true).appendingPathComponent("system-versions.plist")

    /// Une écriture à la fois, dans l'ordre : une ancienne copie n'écrase jamais une plus récente.
    private func save() {
        let archive = known, url = Self.url, previous = saving
        saving = Task.detached(priority: .utility) {
            await previous?.value
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? encoder.encode(archive).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
