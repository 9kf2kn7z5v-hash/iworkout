import Foundation
import Testing
import iWorkoutShared

@Suite("Enveloppe de synchronisation")
struct SyncEnvelopeTests {

    @Test("Aller-retour base64 : contenu identique")
    func roundtrip() throws {
        let entry = SyncManifestEntry(id: UUID(), revision: 3)
        let envelope = SyncEnvelope(kind: .manifest, payload: .manifest(entries: [entry]))
        let base64 = try envelope.encoded_base64()
        let decoded = SyncEnvelope.decode(base64: base64)
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.kind == .manifest)
            if case .manifest(let entries) = decoded.payload {
                #expect(entries.count == 1)
                #expect(entries.first == entry)
            }
        }
    }

    @Test("Base64 invalide : nil sans crash")
    func invalid_base64() {
        #expect(SyncEnvelope.decode(base64: "pas-du-base64!!") == nil)
    }

    @Test("Suivi en direct : une séance finie ou abandonnée ne se rouvre pas")
    func live_update_order() {
        let first = UUID(), second = UUID()
        func live(_ id: UUID, _ state: String, _ at: Double) -> LiveSessionSnapshot {
            LiveSessionSnapshot(sessionID: id, state: state, timestamp: Date(timeIntervalSince1970: at), elapsedActiveSeconds: 0, distanceMeters: 0,
                                currentPaceSecPerKm: nil, avgPaceSecPerKm: nil, heartRateBpm: nil, zoneIndex: nil, powerWatts: nil,
                                isPaused: state == "paused", latitude: nil, longitude: nil)
        }
        #expect(live(first, "running", 1).supersedes(nil))
        #expect(live(first, "ended", 20).supersedes(live(first, "paused", 10)))
        #expect(!live(first, "running", 15).supersedes(live(first, "ended", 20)))
        #expect(!live(first, "running", 25).supersedes(live(first, "ended", 20)))
        #expect(live(second, "running", 30).supersedes(live(first, "ended", 20)))
        #expect(live(second, "running", 30).supersedes(live(first, "running", 20)))
        #expect(!live(first, "ended", 20).supersedes(live(second, "running", 30)))
        #expect(!live(first, "ended", 40).supersedes(live(second, "running", 30)))
    }

    @Test("Instantané live : aller-retour base64 complet")
    func live_update_roundtrip() throws {
        let snapshot = LiveSessionSnapshot(
            sessionID: UUID(),
            state: "running",
            timestamp: Date(timeIntervalSince1970: 1_700_000_123),
            elapsedActiveSeconds: 123.5,
            distanceMeters: 1500.25,
            currentPaceSecPerKm: 285.0,
            avgPaceSecPerKm: 290.0,
            heartRateBpm: 158,
            zoneIndex: 3,
            powerWatts: 240,
            isPaused: false,
            latitude: 48.85,
            longitude: 2.35
        )
        let envelope = SyncEnvelope(kind: .liveUpdate, payload: .liveUpdate(snapshot: snapshot))
        let base64 = try envelope.encoded_base64()
        let decoded = SyncEnvelope.decode(base64: base64)
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.kind == .liveUpdate)
            if case .liveUpdate(let restored) = decoded.payload {
                #expect(restored == snapshot)
            }
        }
    }

    @Test("Commande : aller-retour base64 et action conservée")
    func command_roundtrip() throws {
        let id = UUID()
        let sentAt = Date(timeIntervalSince1970: 1_700_000_999)
        let envelope = SyncEnvelope(kind: .command, payload: .command(id: id, action: .pause, sentAt: sentAt))
        let base64 = try envelope.encoded_base64()
        let decoded = SyncEnvelope.decode(base64: base64)
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.kind == .command)
            if case .command(let restoredID, let action, let restoredAt) = decoded.payload {
                #expect(restoredID == id)
                #expect(action == .pause)
                #expect(restoredAt.timeIntervalSince1970 == sentAt.timeIntervalSince1970)
            }
        }
    }

    @Test("Toutes les actions de commande sont sérialisables")
    func all_command_actions_encode() throws {
        for action in [SyncCommandAction.pause, .resume, .stop] {
            let envelope = SyncEnvelope(kind: .command, payload: .command(id: UUID(), action: action, sentAt: Date()))
            let base64 = try envelope.encoded_base64()
            let decoded = SyncEnvelope.decode(base64: base64)
            #expect(decoded != nil)
            if let decoded, case .command(_, let restoredAction, _) = decoded.payload {
                #expect(restoredAction == action)
            }
        }
    }
}

@Suite("Morçelage et réassembly")
struct SyncChunkerTests {

    private func make_session(id: UUID, padBytes: Int) -> RunningSession {
        var session = RunningSession(
            id: id,
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_003_000),
            sourceDevice: "watch"
        )
        // Remplissage via des points GPS pour grossir le JSON de façon contrôlée.
        for index in 0..<padBytes {
            let point = GPSSample(
                timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(index)),
                latitude: 48.0 + Double(index) * 0.0001,
                longitude: 2.0,
                altitude: 0,
                horizontalAccuracy: 10,
                speedMs: 4
            )
            session.gpsPoints.append(point)
        }
        return session
    }

    @Test("Donnée vide : aucun fragment")
    func empty_data() {
        let chunks = SyncChunker.chunk(sessionID: UUID(), data: Data())
        #expect(chunks.isEmpty)
    }

    @Test("Un seul fragment si la donnée tient dans la taille")
    func single_chunk() throws {
        let session = make_session(id: UUID(), padBytes: 5)
        let data = try JSONEncoder().encode(session)
        let chunks = SyncChunker.chunk(sessionID: session.id, data: data, chunkSize: 500_000)
        #expect(chunks.count == 1)
        if case .sessionChunk(let id, let index, let total, let base64) = chunks[0] {
            #expect(id == session.id)
            #expect(index == 0)
            #expect(total == 1)
            #expect(Data(base64Encoded: base64) == data)
        }
    }

    @Test("Plusieurs fragments : numérotation et remontage exacts")
    func multi_chunk_roundtrip() throws {
        let session = make_session(id: UUID(), padBytes: 400)
        let data = try JSONEncoder().encode(session)
        let chunks = SyncChunker.chunk(sessionID: session.id, data: data, chunkSize: 1000)
        #expect(chunks.count > 1)

        // Réassembly dans l'ordre.
        var reassembler = SyncReassembler()
        var decoded: RunningSession?
        for chunk in chunks {
            decoded = reassembler.add(chunk)
        }
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.id == session.id)
            #expect(decoded.gpsPoints.count == session.gpsPoints.count)
        }
        #expect(reassembler.pendingCount == 0)
    }

    @Test("Fragments hors ordre : réassembly correct")
    func out_of_order() throws {
        let session = make_session(id: UUID(), padBytes: 400)
        let data = try JSONEncoder().encode(session)
        let chunks = SyncChunker.chunk(sessionID: session.id, data: data, chunkSize: 1000)
        #expect(chunks.count > 1)

        // On inverse l'ordre d'arrivée.
        let reversed = chunks.reversed()
        var reassembler = SyncReassembler()
        var decoded: RunningSession?
        for chunk in reversed {
            decoded = reassembler.add(chunk)
        }
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.id == session.id)
        }
    }

    @Test("Fragment en double : sans effet (idempotence)")
    func duplicate_chunk() throws {
        let session = make_session(id: UUID(), padBytes: 400)
        let data = try JSONEncoder().encode(session)
        let chunks = SyncChunker.chunk(sessionID: session.id, data: data, chunkSize: 1000)
        #expect(chunks.count > 1)

        var reassembler = SyncReassembler()
        var decoded: RunningSession?
        for chunk in chunks {
            decoded = reassembler.add(chunk)
        }
        // Le dernier fragment est renvoyé deux fois : aucune séance supplémentaire.
        if let last = chunks.last {
            let again = reassembler.add(last)
            #expect(again == nil)
        }
        #expect(decoded != nil)
    }
}

@Suite("Résolution de conflits de séance")
struct SessionConflictResolverTests {

    private func make_session(revision: Int, endDate: TimeInterval) -> RunningSession {
        RunningSession(
            id: UUID(),
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: endDate),
            sourceDevice: "watch"
        ).with_revision(revision)
    }

    @Test("Révision entrante plus haute : elle gagne")
    func higher_revision_wins() {
        let local = make_session(revision: 1, endDate: 1_700_003_000)
        let incoming = make_session(revision: 2, endDate: 1_700_002_000)
        let winner = SessionConflictResolver.resolve(local: local, incoming: incoming)
        #expect(winner.revision == 2)
    }

    @Test("Révision locale plus haute : elle est conservée")
    func lower_revision_kept() {
        let local = make_session(revision: 3, endDate: 1_700_003_000)
        let incoming = make_session(revision: 2, endDate: 1_700_004_000)
        let winner = SessionConflictResolver.resolve(local: local, incoming: incoming)
        #expect(winner.revision == 3)
    }

    @Test("Révisions égales : la date de fin la plus récente gagne")
    func equal_revision_later_end_wins() {
        let local = make_session(revision: 2, endDate: 1_700_003_000)
        let incoming = make_session(revision: 2, endDate: 1_700_004_000)
        let winner = SessionConflictResolver.resolve(local: local, incoming: incoming)
        #expect(winner.endDate.timeIntervalSince1970 == 1_700_004_000)
    }

    @Test("Révisions égales et même date : la locale est conservée")
    func full_tie_keeps_local() {
        let local = make_session(revision: 2, endDate: 1_700_003_000)
        let incoming = make_session(revision: 2, endDate: 1_700_003_000)
        let winner = SessionConflictResolver.resolve(local: local, incoming: incoming)
        #expect(winner.endDate.timeIntervalSince1970 == 1_700_003_000)
    }
}

private extension RunningSession {
    func with_revision(_ revision: Int) -> RunningSession {
        var copy = self
        copy.revision = revision
        return copy
    }
}

@Suite("IW fiabilité — réassemblage")
struct SyncIntegrityTests {
    @Test func malformed_fragment_never_poison_bucket() {
        let id = UUID()
        var reassembler = SyncReassembler()
        let bad = SyncPayload.sessionChunk(id: id, index: 4, total: 1, base64: "aGVsbG8=")
        #expect(reassembler.add(bad) == nil)
        #expect(reassembler.pendingCount == 0)
    }

    @Test func external_id_mismatch_rejected() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(10), sourceDevice: "test")
        let data = try JSONEncoder().encode(session)
        var reassembler = SyncReassembler()
        let payload = SyncPayload.sessionChunk(id: UUID(), index: 0, total: 1, base64: data.base64EncodedString())
        #expect(reassembler.add(payload) == nil)
        #expect(reassembler.pendingCount == 0)
    }
}
