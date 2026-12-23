import SwiftUI
import AuthenticationServices
import Security
import iWorkoutShared

private struct StravaCredentials: Codable {
    var clientID: String
    var secret: String
    var accessToken: String?
    var refreshToken: String?
    var expiresAt: TimeInterval?
}

private enum StravaFailure: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

@MainActor
final class StravaExportService: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = StravaExportService()
    private let keychainService = "fr.belmokhtar.iworkout.strava"
    private var authSession: ASWebAuthenticationSession?

    private func load() -> StravaCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(StravaCredentials.self, from: data)
    }

    private func save(_ credentials: StravaCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrService as String: keychainService]
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
                throw StravaFailure.message("Impossible d’enregistrer la connexion dans le trousseau.")
            }
        } else if update != errSecSuccess {
            throw StravaFailure.message("Impossible de mettre à jour le trousseau.")
        }
    }

    func configuration() -> (String, String, Bool) {
        let credentials = load()
        return (credentials?.clientID ?? "", credentials?.secret ?? "", credentials?.refreshToken != nil)
    }

    func configure(id: String, secret: String) throws {
        guard Int(id) != nil, !secret.isEmpty else { throw StravaFailure.message("Renseigne l’identifiant et le secret de ton application Strava.") }
        if let old = load(), old.clientID == id, old.secret == secret { return }
        try save(StravaCredentials(clientID: id, secret: secret))
    }

    func authorize() async throws {
        guard let credentials = load() else { throw StravaFailure.message("Configure d’abord ton application Strava.") }
        let state = UUID().uuidString
        var url = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        url.queryItems = [
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "redirect_uri", value: "iworkout-strava://localhost"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "approval_prompt", value: "auto"),
            URLQueryItem(name: "scope", value: "activity:write"),
            URLQueryItem(name: "state", value: state)
        ]
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url.url!, callbackURLScheme: "iworkout-strava") { [weak self] callback, error in
                Task { @MainActor in
                    self?.authSession = nil
                    if let callback { continuation.resume(returning: callback) }
                    else { continuation.resume(throwing: error ?? StravaFailure.message("Autorisation annulée.")) }
                }
            }
            session.presentationContextProvider = self
            authSession = session
            if !session.start() {
                authSession = nil
                continuation.resume(throwing: StravaFailure.message("Impossible d’ouvrir l’autorisation Strava."))
            }
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state, let code = value("code") else {
            throw StravaFailure.message("Autorisation Strava refusée ou invalide.")
        }
        if let scope = value("scope"), !scope.split(separator: ",").contains("activity:write") {
            throw StravaFailure.message("L’autorisation de publier des activités est nécessaire.")
        }
        try await exchange(credentials, parameters: ["code": code, "grant_type": "authorization_code"])
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    private func form(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return Data(fields.map { key, value in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
    }

    private func request(_ url: URL, method: String = "GET", body: Data? = nil,
                         contentType: String? = nil, token: String? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw StravaFailure.message(object["message"] as? String ?? "La requête Strava a échoué.")
        }
        return object
    }

    private func exchange(_ credentials: StravaCredentials, parameters: [String: String]) async throws {
        var fields = parameters
        fields["client_id"] = credentials.clientID
        fields["client_secret"] = credentials.secret
        let result = try await request(URL(string: "https://www.strava.com/oauth/token")!, method: "POST",
                                       body: form(fields), contentType: "application/x-www-form-urlencoded")
        guard let access = result["access_token"] as? String, let refresh = result["refresh_token"] as? String,
              let expires = result["expires_at"] as? Double else { throw StravaFailure.message("Réponse OAuth incomplète.") }
        var updated = credentials
        updated.accessToken = access
        updated.refreshToken = refresh
        updated.expiresAt = expires
        try save(updated)
    }

    private func token() async throws -> String {
        guard var credentials = load(), let refresh = credentials.refreshToken else {
            throw StravaFailure.message("Connecte ton compte Strava.")
        }
        if (credentials.expiresAt ?? 0) <= Date().timeIntervalSince1970 + 60 {
            try await exchange(credentials, parameters: ["refresh_token": refresh, "grant_type": "refresh_token"])
            if let updated = load() { credentials = updated }
        }
        guard let token = credentials.accessToken else { throw StravaFailure.message("Connexion Strava expirée.") }
        return token
    }

    func upload(_ session: RunningSession) async throws -> String {
        let access = try await token()
        let key = "strava-upload-\(session.id.uuidString)"
        if let previous = UserDefaults.standard.string(forKey: key) {
            if previous.hasPrefix("upload-"), let id = Int(previous.dropFirst(7)) {
                return try await awaitUpload(id: id, key: key, token: access)
            }
            return "Cette séance a déjà été envoyée à Strava."
        }
        let name = session.name ?? "Séance iWorkout"
        let sport = session.activityTypeName.lowercased().contains("marche") ? "Walk" : "Run"
        if session.gpsPoints.count < 2 {
            let localDate = DateFormatter()
            localDate.locale = Locale(identifier: "en_US_POSIX")
            localDate.timeZone = .current
            localDate.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            let fields = ["name": name, "sport_type": sport,
                          "start_date_local": localDate.string(from: session.startDate),
                          "elapsed_time": String(max(1, Int(session.endDate.timeIntervalSince(session.startDate)))),
                          "distance": String(max(0, session.distanceMeters))]
            let result = try await request(URL(string: "https://www.strava.com/api/v3/activities")!, method: "POST",
                                           body: form(fields), contentType: "application/x-www-form-urlencoded", token: access)
            UserDefaults.standard.set(String(describing: result["id"] ?? "sent"), forKey: key)
            return "Séance créée dans Strava."
        }
        let boundary = "iWorkout-\(UUID().uuidString)"
        var body = Data()
        func append(_ text: String) { body.append(Data(text.utf8)) }
        for (field, value) in ["data_type": "gpx", "sport_type": sport, "name": name, "external_id": key] {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"\r\n\r\n\(value)\r\n")
        }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"workout.gpx\"\r\nContent-Type: application/gpx+xml\r\n\r\n")
        append(SessionExporters.gpx_string(session: session, name: name))
        append("\r\n--\(boundary)--\r\n")
        let result = try await request(URL(string: "https://www.strava.com/api/v3/uploads")!, method: "POST",
                                       body: body, contentType: "multipart/form-data; boundary=\(boundary)", token: access)
        guard let uploadID = result["id"] as? NSNumber else { throw StravaFailure.message("Identifiant d’envoi manquant.") }
        UserDefaults.standard.set("upload-\(uploadID)", forKey: key)
        return try await awaitUpload(id: uploadID.intValue, key: key, token: access)
    }

    private func awaitUpload(id uploadID: Int, key: String, token access: String) async throws -> String {
        for _ in 0..<12 {
            try await Task.sleep(for: .seconds(2))
            let status = try await request(URL(string: "https://www.strava.com/api/v3/uploads/\(uploadID)")!, token: access)
            if let error = status["error"] as? String, !error.isEmpty {
                UserDefaults.standard.removeObject(forKey: key)
                throw StravaFailure.message(error)
            }
            if let activity = status["activity_id"] as? NSNumber {
                UserDefaults.standard.set(activity.stringValue, forKey: key)
                return "Séance publiée dans Strava."
            }
        }
        return "Fichier envoyé. Strava traite la séance."
    }
}

struct StravaExportSheet: View {
    let session: RunningSession
    @Environment(\.dismiss) private var dismiss
    @State private var clientID = ""
    @State private var secret = ""
    @State private var connected = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Identifiant client", text: $clientID).keyboardType(.numberPad)
                    SecureField("Secret client", text: $secret)
                    Button(connected ? "Reconnecter Strava" : "Autoriser Strava") {
                        busy = true
                        Task {
                            do {
                                try StravaExportService.shared.configure(id: clientID.trimmingCharacters(in: .whitespacesAndNewlines), secret: secret)
                                try await StravaExportService.shared.authorize()
                                connected = true
                                message = "Compte connecté."
                            } catch { message = error.localizedDescription }
                            busy = false
                        }
                    }
                    .disabled(busy || clientID.isEmpty || secret.isEmpty)
                    Link("Créer une application Strava", destination: URL(string: "https://www.strava.com/settings/api")!)
                } header: {
                    Text("Compte Strava")
                } footer: {
                    Text("Utilise les identifiants de ton application enregistrée sur Strava. Ils restent dans le trousseau de cet iPhone. Domaine de rappel à configurer sur Strava: localhost.")
                }
                Section {
                    Button {
                        busy = true
                        Task {
                            do { message = try await StravaExportService.shared.upload(session) }
                            catch { message = error.localizedDescription }
                            busy = false
                        }
                    } label: {
                        if busy { ProgressView() } else { Label("Envoyer cette séance", systemImage: "square.and.arrow.up") }
                    }
                    .disabled(!connected || busy)
                    if let message { Text(message).font(.footnote) }
                }
            }
            .navigationTitle("Exporter vers Strava")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .onAppear {
                let configuration = StravaExportService.shared.configuration()
                clientID = configuration.0
                secret = configuration.1
                connected = configuration.2
            }
        }
    }
}
