import AuthenticationServices
import CryptoKit
import Security
import SwiftUI
import iWorkoutShared

/// Titres écoutés dans Spotify, lus sur le compte de l'utilisateur, où qu'ils aient été joués. Connexion sans secret
/// (PKCE) : seul l'identifiant public de l'app Spotify est compilé (`SPOTIFY_CLIENT_ID`, project.yml).
/// Spotify ne renvoie que les 50 derniers titres, sans ses podcasts.
actor SpotifyAccount {
    static let shared = SpotifyAccount()

    private struct Tokens: Codable { var access: String, refresh: String, expires: Date }
    private struct TokenReply: Decodable { let access_token: String, refresh_token: String?, expires_in: Double }
    private struct Failure: LocalizedError { let errorDescription: String? }

    nonisolated private static let service = "fr.belmokhtar.iworkout.spotify"
    nonisolated private static let scheme = "iworkout-spotify"
    nonisolated private static let redirect = "iworkout-spotify://callback"

    nonisolated static var clientID: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String, !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }
    nonisolated static var isConnected: Bool { load() != nil }

    func heard(in span: DateInterval) async throws -> [HeardTrack] {
        guard let clientID = Self.clientID, Self.isConnected else { return [] }
        var url = URLComponents(string: "https://api.spotify.com/v1/me/player/recently-played")!
        url.queryItems = [.init(name: "limit", value: "50"), .init(name: "after", value: String(Int(span.start.timeIntervalSince1970 * 1_000)))]
        var request = URLRequest(url: url.url!)
        request.setValue("Bearer \(try await token(clientID))", forHTTPHeaderField: "Authorization")
        return try SpotifyHistory.tracks(try await Self.send(request)).filter { $0.end > span.start && $0.start < span.end }
    }

    @MainActor func connect() async throws {
        guard let clientID = Self.clientID else { throw Failure(errorDescription: tr("Spotify n’est pas configuré dans cette version.")) }
        let verifier = Self.base64URL(Data((0..<48).map { _ in UInt8.random(in: .min ... .max) }))
        let state = UUID().uuidString
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"), .init(name: "redirect_uri", value: Self.redirect),
            .init(name: "scope", value: "user-read-recently-played"), .init(name: "state", value: state),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))))
        ]
        let items = URLComponents(url: try await SpotifyLogin().open(url.url!, scheme: Self.scheme), resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state, let code = items.first(where: { $0.name == "code" })?.value else {
            throw Failure(errorDescription: tr("Autorisation Spotify refusée."))
        }
        try await Self.exchange(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "client_id": clientID, "code_verifier": verifier])
    }

    nonisolated static func disconnect() { SecItemDelete(query as CFDictionary) }

    private func token(_ clientID: String) async throws -> String {
        guard let tokens = Self.load() else { throw Failure(errorDescription: tr("Compte Spotify déconnecté.")) }
        if tokens.expires > Date().addingTimeInterval(60) { return tokens.access }
        return try await Self.exchange(["grant_type": "refresh_token", "refresh_token": tokens.refresh, "client_id": clientID], keeping: tokens.refresh)
    }

    @discardableResult
    nonisolated private static func exchange(_ fields: [String: String], keeping refresh: String? = nil) async throws -> String {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = Data(fields.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
        let reply = try JSONDecoder().decode(TokenReply.self, from: try await send(request))
        guard let refresh = reply.refresh_token ?? refresh else { throw Failure(errorDescription: tr("Réponse Spotify incomplète.")) }
        try save(Tokens(access: reply.access_token, refresh: refresh, expires: Date().addingTimeInterval(reply.expires_in)))
        return reply.access_token
    }

    nonisolated private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw Failure(errorDescription: tr("Spotify n’a pas répondu correctement. Réessaie plus tard."))
        }
        return data
    }

    nonisolated private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    // MARK: - Trousseau

    nonisolated private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] }

    nonisolated private static func load() -> Tokens? {
        var value: CFTypeRef?
        let read = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(read as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(Tokens.self, from: data)
    }

    nonisolated private static func save(_ tokens: Tokens) throws {
        let data = try JSONEncoder().encode(tokens)
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure(errorDescription: tr("Impossible d’enregistrer la connexion dans le trousseau.")) }
    }
}

/// Page de connexion de Spotify, dans la fenêtre sécurisée d'iOS.
@MainActor
private final class SpotifyLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, scheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { @Sendable callback, error in
                if let callback { continuation.resume(returning: callback) } else { continuation.resume(throwing: error ?? CancellationError()) }
            }
            session.presentationContextProvider = self
            self.session = session
            // Si iOS refuse d'ouvrir la page, il appelle quand même la réponse ci-dessus avec une erreur.
            session.start()
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
