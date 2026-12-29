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

    var isConnected: Bool { load()?.refreshToken != nil }

    private func configured_value(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }

    private var brokerURL: URL? {
        guard let value = configured_value("StravaTokenBrokerURL"), let url = URL(string: value),
              url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// Vrai si cette version d'iWorkout peut ouvrir la connexion Strava.
    var canConnect: Bool { (try? authorization_credentials()) != nil }

    private func authorization_credentials() throws -> StravaCredentials {
        if let stored = load(), !stored.clientID.isEmpty { return stored }
        guard let id = configured_value("StravaOAuthClientID"), Int(id) != nil, brokerURL != nil else {
            throw StravaFailure.message("La connexion Strava n’est pas encore configurée pour cette version d’iWorkout.")
        }
        return StravaCredentials(clientID: id, secret: "")
    }

    func authorize() async throws {
        let credentials = try authorization_credentials()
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
            let session = ASWebAuthenticationSession(url: url.url!, callbackURLScheme: "iworkout-strava") { @Sendable [weak self] callback, error in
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
        let result: [String: Any]
        if credentials.secret.isEmpty {
            guard let brokerURL else { throw StravaFailure.message("Service de connexion Strava indisponible.") }
            let body = try JSONSerialization.data(withJSONObject: parameters)
            result = try await request(brokerURL, method: "POST", body: body, contentType: "application/json")
        } else {
            var fields = parameters
            fields["client_id"] = credentials.clientID
            fields["client_secret"] = credentials.secret
            result = try await request(URL(string: "https://www.strava.com/oauth/token")!, method: "POST",
                                       body: form(fields), contentType: "application/x-www-form-urlencoded")
        }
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
        let sport = StravaSport.name(for: session.activityTypeName)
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

/// Marque Strava en deux chevrons.
struct StravaMark: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { p in
                func polygon(_ points: [(Double, Double)]) {
                    p.addLines(points.map { CGPoint(x: w * $0.0 / 24, y: h * $0.1 / 24) })
                    p.closeSubpath()
                }
                polygon([(10.46, 0), (3.46, 13.83), (7.63, 13.83), (10.46, 8.23), (13.3, 13.83), (17.47, 13.83)])
                polygon([(13.3, 13.83), (10.23, 13.83), (15.39, 24), (20.54, 13.83), (17.47, 13.83), (15.39, 17.94)])
            }.fill(Color(red: 0.99, green: 0.30, blue: 0.02))
        }
        .accessibilityHidden(true)
    }
}

struct StravaConnectionView: View {
    @State private var connected = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        ThemedForm {
            if !StravaExportService.shared.canConnect {
                StravaFileSteps()
            } else {
                connection
            }
        }
        .navigationTitle("Strava")
        .onAppear { connected = StravaExportService.shared.isConnected }
    }

    private var connection: some View {
        Section {
            Label(connected ? "Compte connecté" : "Compte déconnecté", systemImage: connected ? "checkmark.circle.fill" : "person.crop.circle")
                .foregroundStyle(connected ? .green : .secondary)
            Button {
                busy = true
                Task {
                    do {
                        try await StravaExportService.shared.authorize()
                        connected = StravaExportService.shared.isConnected
                        message = "Compte connecté."
                    } catch { message = error.localizedDescription }
                    busy = false
                }
            } label: {
                if busy { ProgressView() }
                else { Label(connected ? "Reconnecter à Strava" : "Se connecter avec Strava", systemImage: "person.crop.circle.badge.checkmark") }
            }
            .disabled(busy)
            if let message { Text(message).font(.footnote) }
        } footer: {
            Text("La connexion et l’autorisation se font sur la page sécurisée de Strava.")
        }
    }
}

/// Marche à suivre quand cette version ne peut pas envoyer la séance elle-même.
private struct StravaFileSteps: View {
    var body: some View {
        Section {
            Label("Crée le fichier GPX de ta séance et choisis « Enregistrer dans Fichiers ».", systemImage: "1.circle.fill")
            Label("Ouvre la page d’import de Strava et connecte-toi.", systemImage: "2.circle.fill")
            Label("Choisis le fichier enregistré.", systemImage: "3.circle.fill")
            if let url = URL(string: "https://www.strava.com/upload/select") {
                Link(destination: url) { Label("Ouvrir l’import Strava", systemImage: "safari").foregroundStyle(IWTheme.accent) }
            }
        } header: {
            Text("Envoyer une séance")
        } footer: {
            Text("L’envoi direct n’est pas disponible dans cette version. Le fichier contient le parcours, la fréquence cardiaque, la cadence et la puissance.")
        }
    }
}

struct StravaExportSheet: View {
    let session: RunningSession
    @Environment(\.dismiss) private var dismiss
    @State private var connected = false
    @State private var busy = false
    @State private var message: String?
    @State private var file: StravaFile?

    private struct StravaFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                if connected {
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
                        }.disabled(busy)
                    }
                } else if !StravaExportService.shared.canConnect {
                    if session.gpsPoints.count < 2 {
                        Text("Cette séance n’a pas de parcours : Strava ne peut pas l’importer depuis un fichier. Ajoute-la à la main dans Strava.")
                    } else {
                        Section {
                            Button { make_file() } label: {
                                if busy { ProgressView() } else { Label("Créer le fichier GPX", systemImage: "doc.badge.arrow.up").fontWeight(.semibold).foregroundStyle(IWTheme.accent) }
                            }
                            .disabled(busy)
                            .accessibilityIdentifier("strava-gpx")
                        }
                        StravaFileSteps()
                    }
                }
                if connected || StravaExportService.shared.canConnect {
                    NavigationLink("Connexion Strava") { StravaConnectionView() }
                }
                if let message { Text(message).font(.footnote) }
            }
            .navigationTitle("Exporter vers Strava")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .onAppear { connected = StravaExportService.shared.isConnected }
            .sheet(item: $file) { ShareSheet(url: $0.url) }
        }
    }

    private func make_file() {
        busy = true
        let session = session
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                let data = Data(SessionExporters.gpx_string(session: session, name: session.name ?? "Séance iWorkout").utf8)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("iworkout-\(session.id.uuidString.prefix(8)).gpx")
                return (try? data.write(to: file, options: .atomic)) == nil ? nil : file
            }.value
            busy = false
            if let url { file = StravaFile(url: url) } else { message = "Le fichier n’a pas pu être créé. Vérifie l’espace disponible." }
        }
    }
}
