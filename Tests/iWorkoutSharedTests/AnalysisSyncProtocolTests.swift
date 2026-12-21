import Foundation
import Testing
import iWorkoutShared

@Suite("Protocole de synchronisation — analyse de séance (IW-01-C03)")
struct AnalysisSyncProtocolTests {

    private func make_analysis(sessionID: UUID) -> SessionAnalysis {
        var analysis = SessionAnalysis(sessionId: sessionID)
        analysis.computedAt = Date(timeIntervalSince1970: 1_800_000_000)
        return analysis
    }

    @Test("Demander une analyse : enveloppe encodée/décodée avec les identifiants")
    func analysis_request_roundtrip() throws {
        let ids = [UUID(), UUID()]
        let envelope = SyncEnvelope(kind: .analysisRequest, payload: .analysisRequest(ids: ids))
        let base64 = try envelope.encoded_base64()

        let decoded = SyncEnvelope.decode(base64: base64)
        #expect(decoded != nil)
        #expect(decoded?.kind == .analysisRequest)
        if case .analysisRequest(let requestedIDs)? = decoded?.payload {
            #expect(requestedIDs == ids)
        } else {
            Issue.record("Payload inattendu")
        }
    }

    @Test("Réponse d'analyse : sidecar complet transmis en base64")
    func analysis_response_roundtrip() throws {
        let sessionID = UUID()
        let analysis = make_analysis(sessionID: sessionID)
        let data = try JSONEncoder().encode(analysis)
        let base64 = data.base64EncodedString()
        let envelope = SyncEnvelope(kind: .analysisResponse, payload: .analysisResponse(id: sessionID, accepted: true, base64: base64))
        let encoded = try envelope.encoded_base64()

        let decoded = SyncEnvelope.decode(base64: encoded)
        #expect(decoded?.kind == .analysisResponse)
        if case .analysisResponse(let id, let accepted, let payloadBase64)? = decoded?.payload {
            #expect(id == sessionID)
            #expect(accepted)
            #expect(payloadBase64 == base64)
            if let payloadBase64, let payloadData = Data(base64Encoded: payloadBase64) {
                let restored = try JSONDecoder().decode(SessionAnalysis.self, from: payloadData)
                #expect(restored.sessionId == sessionID)
                #expect(restored.version == analysis.version)
            } else {
                Issue.record("Base64 de l'analyse absente")
            }
        } else {
            Issue.record("Payload inattendu")
        }
    }

    @Test("Réponse refusée (séance inconnue côté iPhone) : accepted false, aucune charge")
    func analysis_response_rejected() throws {
        let sessionID = UUID()
        let envelope = SyncEnvelope(kind: .analysisResponse, payload: .analysisResponse(id: sessionID, accepted: false, base64: nil))
        let encoded = try envelope.encoded_base64()

        let decoded = SyncEnvelope.decode(base64: encoded)
        #expect(decoded?.kind == .analysisResponse)
        if case .analysisResponse(let id, let accepted, let base64)? = decoded?.payload {
            #expect(id == sessionID)
            #expect(accepted == false)
            #expect(base64 == nil)
        } else {
            Issue.record("Payload inattendu")
        }
    }
}
