import Foundation
import WatchConnectivity

/// Clés plist utilisées par la synchronisation (contexte d'application et messages).
public enum SyncKeys {
    /// Manifeste des séances persistées (écrit par la montre, lu par le téléphone).
    public static let manifest = "iworkout.sync.manifest"
    /// Paramètres complets (écrits par le téléphone, lus par la montre).
    public static let settings = "iworkout.sync.settings"
    /// Message ponctuel (requêtes, fragments, accusés) via transferUserInfo.
    public static let message = "iworkout.sync.message"
    /// Média en cours sur l'iPhone, renvoyé en réponse à un instantané.
    public static let media = "iworkout.sync.media"
}

/// Coordination de la synchronisation montre ↔ iPhone via WatchConnectivity.
/// Protocole documenté :
/// 1. La montre envoie d'elle-même chaque séance sans accusé, dans un fichier. watchOS le garde et
///    l'achemine dès que l'iPhone est à portée, même si iWorkout est fermée.
/// 2. Elle publie aussi son manifeste (UUID + révision) dans le contexte d'application.
/// 3. À chaque ouverture, le téléphone compare ce manifeste à son store et demande ce qui manque.
/// 4. Le téléphone résout les conflits, persiste puis accuse réception.
/// 5. Le téléphone pousse les paramètres (zones cardiaques) dans le contexte d'application.
/// Idempotence par UUID : une séance déjà persistée est comparée puis réécrite si plus récente.
@MainActor
public final class SyncCoordinator: NSObject, WCSessionDelegate {

    /// Séance entièrement reçue et persistée côté téléphone.
    public var on_session_received: ((RunningSession) -> Void)?
    /// Paramètres reçus du téléphone (côté montre).
    public var on_settings_received: ((AppSettings) -> Void)?
    /// Instantané live reçu de la montre (côté téléphone, ~5 s pendant une séance).
    public var on_live_update_received: ((LiveSessionSnapshot) -> Void)?
    /// Commande reçue du téléphone (côté montre), avec la séance qu'elle vise.
    public var on_command_received: ((SyncCommandAction, UUID) -> Void)?
    /// Séance accusée réceptionnée par le téléphone (côté montre) : elle n'est
    /// plus « en attente de transfert » et redevient éligible au trim local.
    public var on_session_acked: ((UUID) -> Void)?
    /// Séances supprimées depuis l'iPhone, déjà effacées du dossier de la montre.
    public var on_sessions_deleted: (([UUID]) -> Void)?
    /// Lien Watch–iPhone activé (côtés montre et téléphone) : les échanges sont
    /// possibles (synchronisation différée, actualisation de l'historique).
    public var on_link_activated: (() -> Void)?
    /// Demandes d'analyse reçues de la montre (côté téléphone, IW-01-C03) :
    /// le calculateur de référence (sidecar iPhone) répond à chaque identifiant.
    public var on_analysis_requested: (([UUID]) -> Void)?
    /// Analyse reçue du téléphone (côté montre, IW-01-C03) : mise en cache
    /// pour la consultation hors ligne du détail.
    public var on_analysis_received: ((UUID, SessionAnalysis) -> Void)?

    /// Ce que joue l'iPhone (côté téléphone), joint à la réponse de chaque instantané.
    public var media_provider: (() -> NowPlaying?)?
    /// Média joué par l'iPhone (côté montre) ; nil s'il ne joue rien.
    public var on_media_received: ((NowPlaying?) -> Void)?

    private let store: SessionStore
    /// Fournisseur des paramètres courants (téléphone) : poussés à chaque activation.
    private var settingsProvider: (@MainActor () -> AppSettings)?
    private var reassembler = SyncReassembler()
    /// Séances déjà chez l'iPhone (côté montre) : elles ne sont plus envoyées.
    public var is_acked: ((UUID) -> Bool)?
    /// Derniers envois : rouvrir l'app avant l'accusé ne renvoie pas la même séance.
    private var lastSent: [UUID: Date] = [:]
    /// Rôle déterminé à la compilation : l'extension watchOS = montre, l'app iOS = téléphone.
    #if os(watchOS)
    private let isPhone = false
    #else
    private let isPhone = true
    #endif
    private var isActivated = false

    public init(store: SessionStore) {
        self.store = store
        super.init()
    }

    /// Enregistre le fournisseur des paramètres courants (téléphone) ;
    /// à appeler après l'initialisation complète de l'appelant.
    public func set_settings_provider(_ provider: @escaping @MainActor () -> AppSettings) {
        settingsProvider = provider
    }

    /// Active la session WatchConnectivity si le matériel le permet.
    public func start() {
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            if WCSession.default.activationState != .activated { WCSession.default.activate() }
        }
    }

    /// À chaque ouverture de l'app, et quand l'autre appareil revient à portée.
    public func refresh() {
        guard isActivated else { return start() }
        if isPhone {
            _ = force_sync()
            publish_settings()
            // Suppressions que Santé n'a pas encore appliquées : la montre essaie aussi.
            request_deletion([])
        } else {
            publish_manifest()
            push_sessions()
        }
    }

    /// Envoie les séances que l'iPhone n'a pas encore confirmées (côté montre).
    public func push_sessions() {
        guard isActivated, !isPhone, let is_acked else { return }
        transfer(store.manifest().map(\.id).filter { !is_acked($0) }, force: false)
    }

    private nonisolated static let sessionExtension = "iwsession"

    private func transfer(_ ids: [UUID], force: Bool) {
        let pending = Set(WCSession.default.outstandingFileTransfers.compactMap { $0.file.metadata?["session"] as? String })
        let now = Date()
        let wanted = ids.filter { id in
            !pending.contains(id.uuidString) && (force || now.timeIntervalSince(lastSent[id] ?? .distantPast) > 600)
        }
        guard !wanted.isEmpty else { return }
        for id in wanted { lastSent[id] = now }
        let store = store
        Task.detached(priority: .utility) {
            // Dossier durable : le fichier doit exister jusqu'à la fin d'un envoi qui peut attendre des heures.
            let outbox = StorageLocation.support.appendingPathComponent("iWorkout/outbox", isDirectory: true)
            try? FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
            for id in wanted {
                let file = outbox.appendingPathComponent(id.uuidString).appendingPathExtension(Self.sessionExtension)
                guard let session = store.load(id: id), let data = try? JSONEncoder().encode(session),
                      (try? data.write(to: file, options: .atomic)) != nil else { continue }
                WCSession.default.transferFile(file, metadata: ["session": id.uuidString])
            }
        }
    }

    /// Publie le manifeste des séances persistées (à appeler au démarrage
    /// et après chaque persistance locale).
    public func publish_manifest() {
        if isActivated && !isPhone {
            let entries = store.manifest().map { SyncManifestEntry(id: $0.id, revision: $0.revision) }
            send_context(SyncKeys.manifest, envelope: .init(kind: .manifest, payload: .manifest(entries: entries)))
        }
    }

    /// Relit le manifeste disponible et demande une nouvelle publication à la montre.
    public func force_sync() -> Bool {
        guard isPhone, WCSession.isSupported() else { return false }
        if !isActivated {
            start()
            return false
        }
        if let encoded = WCSession.default.receivedApplicationContext[SyncKeys.manifest] as? String,
           let envelope = SyncEnvelope.decode(base64: encoded) {
            handle_manifest(envelope)
        }
        send_latest(SyncEnvelope(kind: .manifestRequest, payload: .manifest(entries: [])))
        return true
    }

    /// Renvoie les réglages courants : une montre réinstallée repart sans aucun réglage.
    private func publish_settings() {
        if isPhone, let settingsProvider { push_settings(settingsProvider()) }
    }

    /// Pousse les paramètres vers la montre (source de vérité : iPhone).
    public func push_settings(_ settings: AppSettings) {
        if isActivated {
            if let json = try? JSONEncoder().encode(settings) {
                let envelope = SyncEnvelope(kind: .settings, payload: .settings(json: json.base64EncodedString()))
                send_context(SyncKeys.settings, envelope: envelope)
            }
        }
    }

    /// Publie l'instantané live de la séance en cours (côté montre, ~5 s). Sans iPhone à portée,
    /// il est abandonné : une file de vieux instantanés ne servirait à rien. Seule la fin de
    /// séance est mise en attente.
    public func publish_live_update(_ snapshot: LiveSessionSnapshot) {
        guard isActivated, !isPhone else { return }
        let envelope = SyncEnvelope(kind: .liveUpdate, payload: .liveUpdate(snapshot: snapshot))
        guard WCSession.default.isReachable, let base64 = try? envelope.encoded_base64() else {
            if snapshot.state == "ended" { send_message(envelope) }
            return
        }
        // `@Sendable` est indispensable : WatchConnectivity répond sur son propre fil. Sans lui, la fermeture
        // hérite de l'acteur principal et Swift arrête l'app à la première réponse.
        WCSession.default.sendMessage([SyncKeys.message: base64], replyHandler: { @Sendable [weak self] reply in
            let media = (reply[SyncKeys.media] as? Data).flatMap { try? JSONDecoder().decode(NowPlaying.self, from: $0) }
            Task { @MainActor in self?.on_media_received?(media) }
        }, errorHandler: { @Sendable [weak self] _ in
            // La fin de séance ne doit pas se perdre : watchOS la garde et la remet dès que possible.
            if snapshot.state == "ended" { Task { @MainActor in self?.send_message(envelope) } }
        })
    }

    /// Demande à l'iPhone ce qu'il joue (côté montre) ; sans iPhone à portée, rien n'est envoyé.
    public func request_media() {
        guard isActivated, !isPhone, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage([SyncKeys.media: true], replyHandler: { @Sendable [weak self] reply in
            let media = (reply[SyncKeys.media] as? Data).flatMap { try? JSONDecoder().decode(NowPlaying.self, from: $0) }
            Task { @MainActor in self?.on_media_received?(media) }
        }, errorHandler: nil)
    }

    /// Envoie une commande de contrôle de séance à la montre (côté téléphone).
    public func send_command(_ action: SyncCommandAction, sessionID: UUID) {
        if isActivated && isPhone {
            let envelope = SyncEnvelope(kind: .command, payload: .command(id: sessionID, action: action, sentAt: Date()))
            if WCSession.default.isReachable, let base64 = try? envelope.encoded_base64() {
                WCSession.default.sendMessage([SyncKeys.message: base64], replyHandler: nil, errorHandler: nil)
            } else { send_message(envelope) }
        }
    }

    /// Demande les analyses des séances indiquées à l'iPhone (côté montre,
    /// IW-01-C03) ; sans lien actif, la demande est ignorée (repli local).
    public func request_analysis(ids: [UUID]) {
        if isActivated && !isPhone {
            let envelope = SyncEnvelope(kind: .analysisRequest, payload: .analysisRequest(ids: ids))
            send_message(envelope)
        }
    }

    /// Renvoie une analyse à la montre (côté téléphone, IW-01-C03) ;
    /// `base64` nil signale la séance inconnue côté téléphone.
    public func respond_to_analysis_request(id: UUID, base64: String?) {
        if isActivated && isPhone {
            let accepted = base64 != nil
            let envelope = SyncEnvelope(kind: .analysisResponse, payload: .analysisResponse(id: id, accepted: accepted, base64: base64))
            send_message(envelope)
        }
    }

    // MARK: - Envois

    private func send_context(_ key: String, envelope: SyncEnvelope) {
        if let base64 = try? envelope.encoded_base64() {
            // Échec possible sans repli : la prochaine republication corrigera.
            try? WCSession.default.updateApplicationContext([key: base64])
        }
    }

    private func send_message(_ envelope: SyncEnvelope) {
        if let base64 = try? envelope.encoded_base64() {
            WCSession.default.transferUserInfo([SyncKeys.message: base64])
        }
    }

    /// Demande où seule la dernière version compte : immédiate si la montre répond, sinon mise en
    /// attente à la place de la précédente.
    private func send_latest(_ envelope: SyncEnvelope) {
        guard let base64 = try? envelope.encoded_base64() else { return }
        let session = WCSession.default
        for waiting in session.outstandingUserInfoTransfers {
            if let old = waiting.userInfo[SyncKeys.message] as? String, SyncEnvelope.decode(base64: old)?.kind == envelope.kind { waiting.cancel() }
        }
        if session.isReachable {
            session.sendMessage([SyncKeys.message: base64], replyHandler: nil) { @Sendable _ in
                WCSession.default.transferUserInfo([SyncKeys.message: base64])
            }
        } else {
            session.transferUserInfo([SyncKeys.message: base64])
        }
    }

    // MARK: - Réception

    private func handle_envelope(_ envelope: SyncEnvelope) {
        switch envelope.kind {
        case .manifest:
            handle_manifest(envelope)
        case .manifestRequest:
            if !isPhone {
                let entries = store.manifest().map { SyncManifestEntry(id: $0.id, revision: $0.revision) }
                send_message(SyncEnvelope(kind: .manifest, payload: .manifest(entries: entries)))
                publish_manifest()
            }
        case .missingRequest:
            handle_missing_request(envelope)
        case .sessionChunk:
            handle_session_chunk(envelope)
        case .sessionAck:
            handle_session_ack(envelope)
        case .sessionDelete:
            handle_session_delete(envelope)
        case .settings:
            handle_settings(envelope)
        case .liveUpdate:
            handle_live_update(envelope)
        case .command:
            handle_command(envelope)
        case .analysisRequest:
            handle_analysis_request(envelope)
        case .analysisResponse:
            handle_analysis_response(envelope)
        }
    }

    private func handle_analysis_request(_ envelope: SyncEnvelope) {
        // Côté téléphone : propagation des identifiants au calculateur de référence.
        if isPhone {
            var ids: [UUID] = []
            if case .analysisRequest(let requestedIDs) = envelope.payload {
                ids = requestedIDs
            }
            on_analysis_requested?(ids)
        }
    }

    private func handle_analysis_response(_ envelope: SyncEnvelope) {
        // Côté montre : décodage du sidecar puis mise en cache (IW-01-C03).
        if !isPhone {
            if case .analysisResponse(let id, let accepted, let base64) = envelope.payload {
                if accepted, let base64,
                   let data = Data(base64Encoded: base64),
                   let analysis = try? JSONDecoder().decode(SessionAnalysis.self, from: data),
                   analysis.sessionId == id {
                    on_analysis_received?(id, analysis)
                }
            }
        }
    }

    private func handle_manifest(_ envelope: SyncEnvelope) {
        // Côté téléphone : le manifeste arrive par le contexte d'application.
        if isPhone {
            var entries: [SyncManifestEntry] = []
            if case .manifest(let manifestEntries) = envelope.payload {
                entries = manifestEntries
            }
            // On demande les séances absentes OU dont la révision locale est plus ancienne.
            var localRevisions: [UUID: Int] = [:]
            for session in store.manifest() {
                localRevisions[session.id] = session.revision
            }
            var missing: [UUID] = []
            let deleted = store.deleted_ids()
            // Une séance supprimée ici est encore sur la montre : on répète la demande au lieu de la recopier.
            request_deletion(entries.map(\.id).filter(deleted.contains))
            for entry in entries where !deleted.contains(entry.id) {
                if let localRevision = localRevisions[entry.id] {
                    if localRevision < entry.revision {
                        missing.append(entry.id)
                    }
                } else {
                    missing.append(entry.id)
                }
            }
            if !missing.isEmpty {
                send_latest(SyncEnvelope(kind: .missingRequest, payload: .missingRequest(ids: missing)))
            }
        }
    }

    private func handle_missing_request(_ envelope: SyncEnvelope) {
        // Côté montre : l'iPhone n'a pas ces séances, même si un accusé dit le contraire.
        if !isPhone, case .missingRequest(let ids) = envelope.payload { transfer(ids, force: true) }
    }

    private func handle_session_chunk(_ envelope: SyncEnvelope) {
        // Côté téléphone : fragments encore en file, envoyés par une version précédente de la montre.
        if isPhone {
            if let session = reassembler.add(envelope.payload) {
                persist_incoming(session)
            }
        }
    }

    /// Efface de la montre des séances supprimées sur l'iPhone. Chaque demande remplace la précédente :
    /// elle reprend donc toutes les copies encore à effacer de Santé.
    public func request_deletion(_ ids: [UUID]) {
        let health = PendingHealthDeletions().ids
        let ids = ids + health.filter { !ids.contains($0) }
        guard isActivated, isPhone, !ids.isEmpty else { return }
        send_latest(SyncEnvelope(kind: .sessionDelete, payload: .sessionDelete(ids: ids)))
    }

    private func handle_session_delete(_ envelope: SyncEnvelope) {
        guard !isPhone, case .sessionDelete(let ids) = envelope.payload else { return }
        for transfer in WCSession.default.outstandingFileTransfers where ids.contains(where: { $0.uuidString == transfer.file.metadata?["session"] as? String }) {
            transfer.cancel()
        }
        for id in ids { store.delete(id: id) }
        publish_manifest()
        on_sessions_deleted?(ids)
    }

    private func persist_incoming(_ incoming: RunningSession) {
        guard !store.deleted_ids().contains(incoming.id) else { return request_deletion([incoming.id]) }
        let store = store
        Task {
            // Une longue sortie pèse plusieurs mégaoctets : elle s'écrit sans figer l'écran.
            let resolved = await Task.detached(priority: .userInitiated) { try? store.merge(incoming) }.value
            // La montre ne doit pas pouvoir effacer une séance que l'iPhone n'a pas réussi à enregistrer.
            send_message(SyncEnvelope(kind: .sessionAck, payload: .sessionAck(id: incoming.id, accepted: resolved != nil)))
            if let resolved { on_session_received?(resolved) }
        }
    }

    private func handle_session_ack(_ envelope: SyncEnvelope) {
        // Côté montre : la séance est désormais chez l'iPhone (plus en attente de transfert).
        if !isPhone {
            if case .sessionAck(let id, let accepted) = envelope.payload {
                if accepted {
                    on_session_acked?(id)
                }
            }
        }
    }

    private func handle_settings(_ envelope: SyncEnvelope) {
        // Côté montre : application des paramètres venus de l'iPhone.
        if !isPhone {
            if case .settings(let base64) = envelope.payload {
                if let data = Data(base64Encoded: base64),
                   let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
                    on_settings_received?(settings)
                }
            }
        }
    }

    private func handle_live_update(_ envelope: SyncEnvelope) {
        // Côté téléphone : propagation de l'instantané live vers l'interface.
        if isPhone {
            if case .liveUpdate(let snapshot) = envelope.payload {
                on_live_update_received?(snapshot)
            }
        }
    }

    private func handle_command(_ envelope: SyncEnvelope) {
        // Côté montre : exécution de la commande venue de l'iPhone.
        if !isPhone {
            // Une commande restée en file ne doit pas arrêter la séance suivante.
            if case .command(let id, let action, let sentAt) = envelope.payload, Date().timeIntervalSince(sentAt) < 60 {
                on_command_received?(action, id)
            }
        }
    }

    #if os(iOS)
    public func queueCourse(_ state: ActiveCourse) throws -> Bool {
        guard isActivated, WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return false }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iwcourse")
        try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WCSession.default.transferFile(file, metadata: ["course": true])
        return true
    }

    /// Remplace la liste des séances guidées de la montre. Un envoi encore en attente est annulé :
    /// seul le dernier état compte.
    @discardableResult
    public func queuePrograms(_ programs: WatchPrograms) throws -> Bool {
        guard isActivated, WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return false }
        for transfer in WCSession.default.outstandingFileTransfers where transfer.file.metadata?["programs"] as? Bool == true {
            transfer.cancel()
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iwprograms")
        try JSONEncoder().encode(programs).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WCSession.default.transferFile(file, metadata: ["programs": true])
        return true
    }

    public nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Le fichier reçu disparaît au retour de cette fonction : il est lu tout de suite.
        guard file.metadata?["session"] != nil, let data = try? Data(contentsOf: file.fileURL),
              let incoming = try? JSONDecoder().decode(RunningSession.self, from: data) else { return }
        Task { @MainActor in self.persist_incoming(incoming) }
    }
    #else
    public nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if file.metadata?["programs"] as? Bool == true {
            // Le fichier reçu disparaît au retour de cette fonction : il est lu tout de suite.
            guard let data = try? Data(contentsOf: file.fileURL),
                  let programs = try? JSONDecoder().decode(WatchPrograms.self, from: data) else { return }
            Task { @MainActor in
                guard programs.updated > (WatchProgramStorage.load()?.updated ?? .distantPast) else { return }
                try? WatchProgramStorage.save(programs)
                NotificationCenter.default.post(name: WatchProgramStorage.changed, object: nil)
            }
            return
        }
        guard file.metadata?["course"] as? Bool == true,
              let state = ActiveCourse.read(try? Data(contentsOf: file.fileURL)) else { return }
        Task { @MainActor in
            guard state.updated > (CourseStorage.active()?.updated ?? .distantPast) else { return }
            try? CourseStorage.setActive(state)
            NotificationCenter.default.post(name: Notification.Name(ActiveCourse.key), object: nil)
        }
    }
    #endif

    public nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: Error?) {
        let url = transfer.file.fileURL
        if ["iwcourse", "iwprograms", Self.sessionExtension].contains(url.pathExtension) { try? FileManager.default.removeItem(at: url) }
        guard error != nil, let id = (transfer.file.metadata?["session"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        // Envoi refusé : il repartira à la prochaine ouverture.
        Task { @MainActor in self.lastSent[id] = nil }
    }

    // MARK: - WCSessionDelegate (threads arbitraires → saut sur l'acteur principal)

    public nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let completed = (state == .activated)
        Task { @MainActor in
            self.isActivated = completed
            if completed {
                // Côté téléphone, les paramètres courants partent aussi vers la montre.
                self.refresh()
                // Côté montre : relit les derniers réglages reçus, au cas où leur livraison aurait été manquée.
                if !self.isPhone, let base64 = WCSession.default.receivedApplicationContext[SyncKeys.settings] as? String,
                   let envelope = SyncEnvelope.decode(base64: base64) {
                    self.handle_envelope(envelope)
                }
                // Lien disponible : synchronisation différée possible + actualisation historique.
                self.on_link_activated?()
            }
        }
    }

    #if os(iOS)
    // Méthodes requises du protocole côté iPhone (indisponibles sur watchOS).
    public nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            self.isActivated = false
        }
    }

    /// App installée ou réinstallée sur la montre pendant que l'iPhone tourne.
    public nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        guard session.isWatchAppInstalled else { return }
        Task { @MainActor in if self.isActivated { self.publish_settings() } }
    }

    public nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.isActivated = false
            // Autre montre associée : la liaison doit être rouverte.
            self.start()
        }
    }
    #endif

    public nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.refresh() }
    }

    public nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message[SyncKeys.message] as? String)
    }

    public nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        receive(message[SyncKeys.message] as? String)
        let answer = Answer(send: replyHandler)
        Task { @MainActor in
            let media = self.media_provider?().flatMap { try? JSONEncoder().encode($0) }
            answer.send(media.map { [SyncKeys.media: $0] } ?? [:])
        }
    }

    /// Réponse à appeler une seule fois, depuis n'importe quel fil.
    private struct Answer: @unchecked Sendable { let send: ([String: Any]) -> Void }

    private nonisolated func receive(_ base64: String?) {
        Task { @MainActor in
            if let base64, let envelope = SyncEnvelope.decode(base64: base64) { self.handle_envelope(envelope) }
        }
    }

    public nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any]) {
        // On extrait la chaîne (Sendable) avant de traverser l'acteur.
        receive(userInfo[SyncKeys.message] as? String)
    }

    public nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String : Any]) {
        // Manifeste (de la montre) ou paramètres (du téléphone), selon la clé.
        let manifestBase64 = applicationContext[SyncKeys.manifest] as? String
        let settingsBase64 = applicationContext[SyncKeys.settings] as? String
        Task { @MainActor in
            if let manifestBase64, let envelope = SyncEnvelope.decode(base64: manifestBase64) {
                self.handle_envelope(envelope)
            }
            if let settingsBase64, let envelope = SyncEnvelope.decode(base64: settingsBase64) {
                self.handle_envelope(envelope)
            }
        }
    }
}
