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
}

/// Coordination de la synchronisation montre ↔ iPhone via WatchConnectivity.
/// Protocole documenté :
/// 1. La montre publie son manifeste (UUID + révision) dans le contexte d'application.
/// 2. Le téléphone compare à son store et demande les identifiants manquants.
/// 3. La montre envoie chaque séance demandée en fragments base64 (< 500 Ko pièce).
/// 4. Le téléphone réassemble, résout les conflits, persiste puis accuse réception.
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
    /// Commande reçue du téléphone (côté montre).
    public var on_command_received: ((SyncCommandAction) -> Void)?
    /// Séance accusée réceptionnée par le téléphone (côté montre) : elle n'est
    /// plus « en attente de transfert » et redevient éligible au trim local.
    public var on_session_acked: ((UUID) -> Void)?
    /// Lien Watch–iPhone activé (côtés montre et téléphone) : les échanges sont
    /// possibles (synchronisation différée, actualisation de l'historique).
    public var on_link_activated: (() -> Void)?
    /// Demandes d'analyse reçues de la montre (côté téléphone, IW-01-C03) :
    /// le calculateur de référence (sidecar iPhone) répond à chaque identifiant.
    public var on_analysis_requested: (([UUID]) -> Void)?
    /// Analyse reçue du téléphone (côté montre, IW-01-C03) : mise en cache
    /// pour la consultation hors ligne du détail.
    public var on_analysis_received: ((UUID, SessionAnalysis) -> Void)?

    private let store: SessionStore
    /// Fournisseur des paramètres courants (téléphone) : poussés à chaque activation.
    private var settingsProvider: (@MainActor () -> AppSettings)?
    private var reassembler = SyncReassembler()
    /// Fragments en attente d'envoi (montre), dans l'ordre.
    private var outgoingQueue: [SyncPayload] = []
    private var isSending = false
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
            WCSession.default.activate()
        }
    }

    /// Publie le manifeste des séances persistées (à appeler au démarrage
    /// et après chaque persistance locale).
    public func publish_manifest() {
        if isActivated && !isPhone {
            let sessions = store.load_all()
            let entries = sessions.map { SyncManifestEntry(id: $0.id, revision: $0.revision) }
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
        send_message(SyncEnvelope(kind: .manifestRequest, payload: .manifest(entries: [])))
        return true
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

    /// Publie l'instantané live de la séance en cours (côté montre, ~5 s).
    public func publish_live_update(_ snapshot: LiveSessionSnapshot) {
        if isActivated && !isPhone {
            let envelope = SyncEnvelope(kind: .liveUpdate, payload: .liveUpdate(snapshot: snapshot))
            send_message(envelope)
        }
    }

    /// Envoie une commande de contrôle de séance à la montre (côté téléphone).
    public func send_command(_ action: SyncCommandAction, sessionID: UUID) {
        if isActivated && isPhone {
            let envelope = SyncEnvelope(kind: .command, payload: .command(id: sessionID, action: action, sentAt: Date()))
            send_message(envelope)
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

    private func enqueue_chunks(for session: RunningSession) {
        if let data = try? JSONEncoder().encode(session) {
            let chunks = SyncChunker.chunk(sessionID: session.id, data: data)
            outgoingQueue.append(contentsOf: chunks)
        }
        pump_outgoing()
    }

    /// Envoie le fragment suivant ; la suite part dans didTransferUserInfo.
    private func pump_outgoing() {
        if !isSending && !outgoingQueue.isEmpty {
            isSending = true
            let payload = outgoingQueue.removeFirst()
            send_message(SyncEnvelope(kind: .sessionChunk, payload: payload))
        }
    }

    // MARK: - Réception

    private func handle_envelope(_ envelope: SyncEnvelope) {
        switch envelope.kind {
        case .manifest:
            handle_manifest(envelope)
        case .manifestRequest:
            if !isPhone {
                let entries = store.load_all().map { SyncManifestEntry(id: $0.id, revision: $0.revision) }
                send_message(SyncEnvelope(kind: .manifest, payload: .manifest(entries: entries)))
                publish_manifest()
            }
        case .missingRequest:
            handle_missing_request(envelope)
        case .sessionChunk:
            handle_session_chunk(envelope)
        case .sessionAck:
            handle_session_ack(envelope)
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
            for session in store.load_all() {
                localRevisions[session.id] = session.revision
            }
            var missing: [UUID] = []
            for entry in entries {
                if let localRevision = localRevisions[entry.id] {
                    if localRevision < entry.revision {
                        missing.append(entry.id)
                    }
                } else {
                    missing.append(entry.id)
                }
            }
            if !missing.isEmpty {
                send_message(SyncEnvelope(kind: .missingRequest, payload: .missingRequest(ids: missing)))
            }
        }
    }

    private func handle_missing_request(_ envelope: SyncEnvelope) {
        // Côté montre : envoi séquentiel des séances demandées.
        if !isPhone {
            if case .missingRequest(let ids) = envelope.payload {
                for id in ids {
                    if let session = store.load(id: id) {
                        enqueue_chunks(for: session)
                    }
                }
            }
        }
    }

    private func handle_session_chunk(_ envelope: SyncEnvelope) {
        // Côté téléphone : réassembly puis persistance idempotente + accusé.
        if isPhone {
            if let session = reassembler.add(envelope.payload) {
                persist_incoming(session)
            }
        }
    }

    private func persist_incoming(_ incoming: RunningSession) {
        var resolved = incoming
        if let local = store.load(id: incoming.id) {
            resolved = SessionConflictResolver.resolve(local: local, incoming: incoming)
        }
        do {
            try store.save(resolved)
            send_message(SyncEnvelope(kind: .sessionAck, payload: .sessionAck(id: incoming.id, accepted: true)))
            on_session_received?(resolved)
        } catch {
            // Le Watch ne doit pas rendre supprimable une séance que l'iPhone
            // n'a pas réussi à persister.
            send_message(SyncEnvelope(kind: .sessionAck, payload: .sessionAck(id: incoming.id, accepted: false)))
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
            if case .command(_, let action, _) = envelope.payload {
                on_command_received?(action)
            }
        }
    }

    // MARK: - WCSessionDelegate (threads arbitraires → saut sur l'acteur principal)

    public nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let completed = (state == .activated)
        Task { @MainActor in
            self.isActivated = completed
            if completed {
                self.publish_manifest()
                // Côté téléphone : les paramètres courants partent vers la montre.
                if let provider = self.settingsProvider {
                    self.push_settings(provider())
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

    public nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.isActivated = false
        }
    }
    #endif

    public nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any]) {
        // On extrait la chaîne (Sendable) avant de traverser l'acteur.
        let base64 = userInfo[SyncKeys.message] as? String
        Task { @MainActor in
            if let base64, let envelope = SyncEnvelope.decode(base64: base64) {
                self.handle_envelope(envelope)
            }
        }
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

    public nonisolated func session(_ session: WCSession, didTransferUserInfo userInfo: [String : Any]) {
        Task { @MainActor in
            self.isSending = false
            self.pump_outgoing()
        }
    }

    public nonisolated func session(_ session: WCSession, didFailToTransferUserInfo userInfo: [String : Any], error: Error) {
        Task { @MainActor in
            // Échec de transfert : on abandonne la file ; la republication du manifeste relancera.
            self.isSending = false
            self.outgoingQueue = []
        }
    }

}
