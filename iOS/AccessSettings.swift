import AuthenticationServices
import HealthKit
import MediaPlayer
import SwiftUI
import iWorkoutShared

/// Ce que l'app a le droit de faire. iOS n'affiche un panneau d'autorisation qu'une fois : ensuite, seul
/// l'utilisateur peut changer l'accès, dans l'app Santé ou les réglages de l'iPhone.
private enum Access {
    case unknown, toAsk, granted, refused

    var title: String {
        switch self {
        case .unknown: "…"
        case .toAsk: tr("Autoriser")
        case .granted: tr("Autorisée")
        case .refused: tr("Refusée")
        }
    }
    var tint: Color {
        switch self {
        case .granted: IWTheme.metricElevation
        case .refused: .red
        case .toAsk: IWTheme.accent
        case .unknown: IWTheme.textSecondary
        }
    }
}

/// Une ligne de réglage : l'app concernée, puis l'état de l'accès.
private struct AccessRow: View {
    let title: String
    let access: Access
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Pas de LabeledContent : avec un Label pour valeur, il étire la ligne sur plus de 200 points.
            HStack(spacing: 5) {
                Text(title).foregroundStyle(IWTheme.textPrimary)
                Spacer(minLength: 8)
                Text(access.title).foregroundStyle(access.tint)
                DisclosureChevron()
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title).accessibilityValue(access.title)
    }
}

/// Accès à Santé. Toucher la ligne ouvre la page d'iWorkout dans les réglages d'iOS, où « Santé » montre les accès ;
/// s'il reste un accès jamais demandé, le panneau d'iOS passe d'abord.
struct HealthAccessRow: View {
    @State private var access = Access.unknown
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        AccessRow(title: tr("Santé"), access: access) { Task { await ask() } }
            .accessibilityIdentifier("health-access")
            // Au retour des réglages, l'accès a pu changer.
            .task(id: scenePhase) { if scenePhase == .active { access = await Self.current() } }
    }

    private func ask() async {
        guard await Self.current() == .toAsk else {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            return
        }
        try? await HealthKitAuthorization.request_access()
        access = await Self.current()
        await model.refresh_profile()
    }

    /// iOS dit si l'app peut écrire, jamais si elle peut lire : « Autorisée » porte sur l'enregistrement des séances.
    private static func current() async -> Access {
        let store = HKHealthStore()
        let request = try? await store.statusForAuthorizationRequest(toShare: HealthKitAuthorization.write_types(), read: HealthKitAuthorization.read_types())
        if request == .shouldRequest { return .toAsk }
        return store.authorizationStatus(for: HKQuantityType.workoutType()) == .sharingAuthorized ? .granted : .refused
    }
}

/// Accès à l'app Musique, pour noter les titres écoutés pendant une séance.
struct MusicAccessRow: View {
    @State private var access = Self.current()
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        AccessRow(title: tr("App Musique"), access: access) {
            if access == .toAsk {
                MPMediaLibrary.requestAuthorization { _ in Task { @MainActor in access = Self.current(); await model.name_listens(again: true) } }
            } else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .accessibilityIdentifier("media-authorize")
        .onChange(of: scenePhase) { if scenePhase == .active { access = Self.current() } }
    }

    private static func current() -> Access {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized: .granted
        case .notDetermined: .toAsk
        default: .refused
        }
    }
}

/// Compte Spotify, pour retrouver les titres joués par son app. Absent tant que la version n'a pas d'identifiant Spotify.
struct SpotifyRow: View {
    @State private var connected = SpotifyAccount.isConnected
    @State private var busy = false
    @State private var confirmsLogout = false
    @State private var message: String?
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        if SpotifyAccount.clientID != nil {
            Button { if connected { confirmsLogout = true } else { connect() } } label: {
                HStack(spacing: 5) {
                    Text("Spotify").foregroundStyle(IWTheme.textPrimary)
                    Spacer(minLength: 8)
                    if busy { ProgressView() } else {
                        Text(connected ? tr("Connecté") : tr("Se connecter")).foregroundStyle(connected ? IWTheme.metricElevation : IWTheme.accent)
                    }
                    DisclosureChevron()
                }
                .contentShape(Rectangle())
            }
            .disabled(busy).accessibilityIdentifier("spotify-account")
            .confirmationDialog(tr("Déconnecter Spotify ?"), isPresented: $confirmsLogout, titleVisibility: .visible) {
                Button(tr("Déconnecter"), role: .destructive) { SpotifyAccount.disconnect(); connected = false }
                Button(tr("Annuler"), role: .cancel) {}
            } message: { Text(tr("Les titres déjà retrouvés restent dans tes séances.")) }
            if let message { Text(message).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
        }
    }

    private func connect() {
        busy = true; message = nil
        Task {
            do { try await SpotifyAccount.shared.connect(); await model.name_listens(again: true) }
            catch is ASWebAuthenticationSessionError {}
            catch { message = error.localizedDescription }
            connected = SpotifyAccount.isConnected; busy = false
        }
    }
}
