import Foundation
import Observation
import UIKit
import iWorkoutShared

/// Empreintes de l'historique : chaque séance est analysée une seule fois, hors de
/// l'interface, puis conservée. Records, statistiques, tendances, projections et
/// observations lisent tous cette même source.
///
/// Les empreintes déjà en cache sont publiées aussitôt ; les séances manquantes sont
/// traitées des plus récentes aux plus anciennes, par lots et sur tous les cœurs. Une
/// interruption ne fait perdre que la séance en cours.
///
/// Une actualisation ne recommence jamais la passe en cours : elle la complète. Une séance que
/// Santé ne fournit pas entière est retentée de plus en plus rarement, pas à chaque ouverture.
@MainActor
@Observable
final class DigestCenter {
    /// Empreintes connues, de la plus récente à la plus ancienne, tous sports confondus.
    private(set) var digests: [SessionDigest] = []
    private(set) var phase: LoadPhase = .loading
    /// Séances traitées et à traiter dans la passe en cours.
    private(set) var done = 0
    private(set) var total = 0
    /// Séances dont la lecture a échoué. Elles seront retentées.
    private(set) var unreadable = 0
    /// Change à chaque publication : clé des calculs qui en dépendent.
    private(set) var revision = 0
    /// Charge, repères physiologiques et projections tirés des empreintes publiées.
    /// Nil jusqu'au premier calcul.
    private(set) var athlete: AthleteSnapshot?
    /// FC de repos et maximale tirées des mesures. Nil tant que l'historique n'est pas entièrement lu.
    private(set) var heartProfile: HeartProfile?
    @ObservationIgnored var onHeartProfile: ((HeartProfile) -> Void)?
    @ObservationIgnored private var ageYears: Int?

    var isWorking: Bool { total > 0 && done < total }
    /// L'historique est encore en cours de lecture : une valeur absente n'est pas une donnée qui manque.
    var isReading: Bool { phase.isLoading || isWorking }
    /// Vraie préparation, à montrer. Une ou deux séances récentes se complètent en silence.
    var isPreparing: Bool { isWorking && total >= Self.visiblePass }
    private nonisolated static let visiblePass = 6
    var runs: [SessionDigest] { digests.filter(\.isRun) }

    @ObservationIgnored private let store: DigestStore
    @ObservationIgnored private let sessions: SessionStore
    @ObservationIgnored private let reader: HealthKitActivityReader
    @ObservationIgnored private var catalog: [RunningSession] = []
    @ObservationIgnored private var catalogIsComplete = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var known: [UUID: SessionDigest] = [:]
    @ObservationIgnored private var published = Date.distantPast
    @ObservationIgnored private var settings = AppSettings()
    @ObservationIgnored private var wellness: [WellnessDay] = []
    @ObservationIgnored private var synthesis: Task<Void, Never>?
    @ObservationIgnored private var synthesisRequested = false
    /// Le dernier calcul portait sur un historique entièrement analysé.
    @ObservationIgnored private var settled = false
    /// Le catalogue a changé pendant la passe : elle se termine proprement puis se complète.
    @ObservationIgnored private var catalogChanged = false

    init(sessions: SessionStore, reader: HealthKitActivityReader, store: DigestStore = DigestStore()) {
        self.sessions = sessions
        self.reader = reader
        self.store = store
    }

    /// Remplace le catalogue suivi. `complete` : l'historique Santé a bien été lu, les
    /// empreintes des séances disparues peuvent être retirées du cache.
    func refresh(catalog: [RunningSession], complete: Bool) {
        self.catalog = catalog
        catalogIsComplete = complete
        if task == nil { start() } else { catalogChanged = true }
    }

    /// Les réglages cardiaques changent charge et repères, pas les empreintes.
    func use(_ settings: AppSettings) {
        // L'affichage de la montre ne change aucun calcul.
        var settings = settings
        settings.watchLayouts = nil
        guard settings != self.settings else { return }
        self.settings = settings
        synthesize()
    }

    func use(_ wellness: [WellnessDay]) {
        guard wellness != self.wellness else { return }
        self.wellness = wellness
        synthesize()
    }

    func use(ageYears: Int) {
        guard ageYears != self.ageYears else { return }
        self.ageYears = ageYears
        synthesize()
    }

    /// Un seul calcul à la fois ; les demandes reçues entre-temps en déclenchent un dernier.
    private func synthesize() {
        guard phase == .ready else { return }
        guard synthesis == nil else { synthesisRequested = true; return }
        let source = digests, settings = self.settings, wellness = self.wellness, complete = !isPreparing, ageYears = self.ageYears
        synthesis = Task { [weak self] in
            let (value, heart) = await Task.detached(priority: .userInitiated) {
                (AthleteSnapshot(source, settings: settings, wellness: wellness, complete: complete),
                 complete ? HeartProfile(source, wellness: wellness, ageYears: ageYears) : nil)
            }.value
            guard let self else { return }
            // Si une valeur change, les réglages changent aussi et ce calcul est refait une fois.
            if let heart {
                if heart != self.heartProfile { self.heartProfile = heart }
                self.onHeartProfile?(heart)
            }
            self.athlete = value
            if ProcessInfo.processInfo.arguments.contains("--load-check") {
                let days = value.load.days, text = "\(Date()) séances \(source.count) complet \(complete) jours \(days.count) du \(days.first?.date.description ?? "-") au \(days.last?.date.description ?? "-") avec charge 120/182/365 : "
                    + [120, 182, 365].map { "\(days.suffix($0).filter { $0.load > 0 }.count)" }.joined(separator: " ")
                try? Data(text.utf8).write(to: HealthKitDiagnostics.report_url().deletingLastPathComponent().appendingPathComponent("diagnostics-load.txt"), options: .atomic)
            }
            if complete { DayWidgetFeed.publish(value, imperial: settings.unitSystem == .imperial) }
            self.settled = complete
            self.synthesis = nil
            if self.synthesisRequested {
                self.synthesisRequested = false
                self.synthesize()
            }
        }
    }

    /// Reprend une passe interrompue ou en erreur.
    func resume() {
        guard task == nil, !catalog.isEmpty, unreadable > 0 || isWorking else { return }
        start()
    }

    private func start() {
        guard task == nil, !HistoryBenchmark.holds else { return }
        task = Task(priority: .userInitiated) { [weak self] in
            repeat {
                self?.catalogChanged = false
                await self?.run()
            } while self?.catalogChanged == true
            self?.finish()
        }
    }

    private func finish() {
        task = nil
        total = 0
        done = 0
        publish()
    }

    private struct Job: Sendable {
        let session: RunningSession
        let stamp: String
    }

    private func run() async {
        let journal = try? await SessionJournalStore.shared.load()
        let source = catalog, complete = catalogIsComplete, store = self.store
        let plan = await Task.detached(priority: .userInitiated) { () -> (valid: [UUID: SessionDigest], jobs: [Job], postponed: Int) in
            let entries = await store.entries(), waiting = await store.waiting()
            var postponed = 0
            var valid: [UUID: SessionDigest] = [:]
            var jobs: [Job] = []
            for summary in source {
                let session = journal?.annotated(summary) ?? summary
                let stamp = DigestStore.stamp(session)
                if let entry = entries[session.id] {
                    valid[session.id] = entry.digest
                    if DigestStore.isCurrent(entry, stamp: stamp) { continue }
                }
                if waiting[session.id] == stamp { postponed += 1; continue }
                jobs.append(Job(session: session, stamp: stamp))
            }
            jobs.sort { $0.session.startDate > $1.session.startDate }
            return (valid, jobs, postponed)
        }.value
        known = plan.valid
        unreadable = plan.postponed
        // Une passe prolongée garde son avancement : le compteur ne repart pas de zéro.
        total = plan.jobs.isEmpty ? done : done + plan.jobs.count
        phase = .ready
        publish()
        if complete { await store.keep(Set(source.map(\.id))) }

        // Une vraie préparation mobilise l'iPhone ; une ou deux séances se complètent sans se faire remarquer.
        let priority: TaskPriority = plan.jobs.count >= Self.visiblePass ? .userInitiated : .utility
        var next = Self.lots(plan.jobs).makeIterator()
        var locked = false
        await withTaskGroup(of: [(Job, SessionDigest?, Bool)].self) { group in
            func add() {
                guard let lot = next.next() else { return }
                group.addTask(priority: priority) { [sessions, reader] in await Self.digest(lot, sessions: sessions, reader: reader) }
            }
            for _ in 0..<Self.width() { add() }
            for await results in group {
                done += results.count
                for (job, digest, provisional) in results {
                    if let digest {
                        known[digest.id] = digest
                        await store.set(digest, stamp: job.stamp, provisional: provisional)
                    } else {
                        unreadable += 1
                        // iPhone verrouillé : Santé est illisible, la passe reprendra au retour. Sinon c'est
                        // cette séance qui ne se lit pas : elle attendra, sans bloquer les suivantes.
                        if !UIApplication.shared.isProtectedDataAvailable { locked = true; continue }
                        await store.fail(job.session.id, stamp: job.stamp)
                    }
                }
                await store.flush()
                if locked { group.cancelAll(); break }
                if isPreparing { publish(paced: true) }
                // Catalogue modifié : les lectures en cours s'achèvent, le reste est replanifié.
                if !catalogChanged { add() }
            }
        }
        await store.flush()
        if locked { catalogChanged = false }
    }

    /// Séances lues ensemble dans Santé. Un lot plus grand occuperait trop de mémoire.
    nonisolated static let lotSize = 20

    /// Les séances de Santé sont lues par lots, les séances enregistrées sont décodées par petits groupes.
    private nonisolated static func lots(_ jobs: [Job]) -> [[Job]] {
        let health = jobs.filter { $0.session.dataSource == "healthkit-summary" }, stored = jobs.filter { $0.session.dataSource != "healthkit-summary" }
        let batches = ReadingBatches.make(health, size: lotSize) { job in
            DateInterval(start: job.session.startDate, end: max(job.session.startDate, job.session.endDate))
        } + stride(from: 0, to: stored.count, by: 6).map { Array(stored[$0..<min($0 + 6, stored.count)]) }
        // Les plus récentes d'abord.
        return batches.sorted { ($0.first?.session.startDate ?? .distantPast) > ($1.first?.session.startDate ?? .distantPast) }
    }

    /// Lots traités en même temps : cinq lisent deux fois plus vite qu'une lecture séance par séance (iPhone 16 Pro).
    /// Mode économie d'énergie ou iPhone très chaud : deux.
    nonisolated static func width() -> Int {
        let state = ProcessInfo.processInfo
        return state.isLowPowerModeEnabled || state.thermalState == .critical ? 2 : 5
    }

    /// Ne publie que ce qui a changé : une actualisation sans nouveauté ne relance aucun calcul.
    private func publish(paced: Bool = false) {
        guard !paced || Date().timeIntervalSince(published) > 3 else { return }
        published = Date()
        let fresh = known.values.sorted { $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start > $1.start }
        if fresh != digests {
            digests = fresh
            revision += 1
            synthesize()
        } else if athlete == nil || (!isPreparing && !settled) { synthesize() }
    }

    /// Empreintes d'un lot : une seule lecture de Santé, puis un calcul par cœur.
    private nonisolated static func digest(_ lot: [Job], sessions: SessionStore, reader: HealthKitActivityReader) async -> [(Job, SessionDigest?, Bool)] {
        let ids = lot.map(\.session).filter { $0.dataSource == "healthkit-summary" }.map(\.id)
        let read = ids.count > 1 ? (try? await reader.read_batch(ids)) ?? [:] : [:]
        return await withTaskGroup(of: (Job, SessionDigest?, Bool).self) { group in
            for job in lot {
                group.addTask {
                    let result = await digest(job.session, read: read[job.session.id], sessions: sessions, reader: reader)
                    return (job, result.digest, result.provisional)
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
    }

    /// Empreinte d'une séance enregistrée ou relue dans Santé. Nil si elle est illisible.
    nonisolated static func digest(_ summary: RunningSession, read: HealthWorkout? = nil, sessions: SessionStore,
                                           reader: HealthKitActivityReader) async -> (digest: SessionDigest?, provisional: Bool) {
        let digest: SessionDigest?
        var provisional = false
        if summary.dataSource == "healthkit-summary" {
            // Absente du lot ou lot en échec : la séance est lue seule.
            var found = read
            if found == nil { found = await reader.read_for_digest(uuid: summary.id.uuidString) }
            guard let workout = found else { return (nil, false) }
            provisional = Date().timeIntervalSince(summary.endDate) < DigestStore.settlingDelay
            var session = HealthWorkoutImporter.display_session(from: workout, zones: summary.heartRateZones)
            session.intent = summary.intent
            digest = SessionDigest.make(session, indoor: workout.isIndoor, weather: sessions.load_weather(for: summary.id))
        } else {
            guard var session = sessions.load(id: summary.id) else { return (nil, false) }
            session.intent = summary.intent
            digest = SessionDigest.make(session, weather: sessions.load_weather(for: summary.id))
        }
        // Un calcul interrompu serait incomplet : il n'est pas conservé.
        return (Task.isCancelled ? nil : digest, provisional)
    }
}
