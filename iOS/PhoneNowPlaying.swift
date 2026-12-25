import AVFAudio
import MediaPlayer
import SwiftUI
import iWorkoutShared

/// Ce que l'iPhone joue pendant une séance. Seule l'app Musique donne ses titres ; pour les
/// autres apps, iOS dit qu'un son est joué, sans plus.
@MainActor
enum PhoneNowPlaying {
    static var isAuthorized: Bool { MPMediaLibrary.authorizationStatus() == .authorized }

    static func read() -> NowPlaying? {
        if isAuthorized {
            let player = MPMusicPlayerController.systemMusicPlayer
            if player.playbackState == .playing, let item = player.nowPlayingItem, let title = item.title, !title.isEmpty {
                return NowPlaying(source: .music, title: title, artist: item.artist, album: item.albumTitle, kind: kind(item.mediaType))
            }
        }
        return AVAudioSession.sharedInstance().isOtherAudioPlaying ? NowPlaying(source: .otherOnPhone) : nil
    }

    private static func kind(_ type: MPMediaType) -> String {
        if type.contains(.podcast) { return "podcast" }
        if type.contains(.audioBook) { return "audiobook" }
        if !type.isDisjoint(with: .anyVideo) { return "video" }
        return "music"
    }
}

/// Autorisation de lire le titre en cours, dans les réglages.
struct MediaSettings: View {
    @State private var status = MPMediaLibrary.authorizationStatus()
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            switch status {
            case .authorized:
                LabeledContent("App Musique") { Label("Autorisée", systemImage: "checkmark.circle.fill").foregroundStyle(IWTheme.metricElevation) }
            case .notDetermined:
                Button { MPMediaLibrary.requestAuthorization { value in Task { @MainActor in status = value } } } label: {
                    Label("Noter les titres écoutés", systemImage: "music.note")
                }
                .accessibilityIdentifier("media-authorize")
            default:
                Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                    Label("Autoriser dans Réglages iOS", systemImage: "gear")
                }
            }
        } header: {
            Text("Musique pendant les séances")
        } footer: {
            Text("Les titres viennent de l’app Musique de l’iPhone, qui doit rester à portée de la montre. Spotify, Podcasts et les vidéos ne communiquent pas leurs titres : iWorkout note seulement qu’un son est joué.")
        }
    }
}

extension MediaListen {
    var name: String { title ?? "Son d’une autre app" }
    var symbol: String {
        switch kind {
        case "podcast": "mic.fill"
        case "audiobook": "book.fill"
        case "video": "play.rectangle.fill"
        case "music": "music.note"
        default: "headphones"
        }
    }
}

/// Écart d'allure : une flèche, un mot et une couleur.
private struct GapLabel: View {
    @Environment(PhoneAppModel.self) private var model
    let gap: Double

    var body: some View {
        let same = abs(gap) < 2
        Label(same ? "Même allure" : "\(model.units.paceGap(gap)) \(gap < 0 ? "plus vite" : "plus lent")",
              systemImage: same ? "equal" : gap < 0 ? "arrow.up.right" : "arrow.down.right")
            .font(IWTheme.labelMedium()).labelStyle(.titleAndIcon).lineLimit(1)
            .foregroundStyle(same ? IWTheme.textSecondary : gap < 0 ? IWTheme.metricElevation : IWTheme.metricPace)
    }
}

/// Écoutes de la séance, chacune comparée au reste de la sortie.
struct SessionMediaPanel: View {
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    @State private var listens: [MediaListen] = []

    var body: some View {
        OverviewPanel {
            Text("Écouté pendant la séance").font(.subheadline.weight(.semibold))
            ForEach(listens) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol).foregroundStyle(IWTheme.accent).frame(width: 22).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(IWTheme.textPrimary).lineLimit(2)
                        Text(details(item)).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if item.seconds >= MediaPace.minimumSeconds, let pace = item.pace {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(model.units.paceString(pace)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            if let gap = item.gap { GapLabel(gap: gap) }
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if listens.contains(where: { $0.gap != nil }) {
                Text("L’écart compare chaque écoute au reste de la séance. L’échauffement, le relief et la fatigue jouent aussi.")
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .task(id: session.mediaEvents) {
            let session = session
            listens = await Task.detached(priority: .userInitiated) { MediaPace.listens(session) }.value
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("session-media")
    }

    private func details(_ item: MediaListen) -> String {
        [item.artist, item.start.formatted(date: .omitted, time: .shortened), Formatters.duration_string(seconds: item.seconds),
         item.meanHeart.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Toutes les écoutes de l'historique, des plus rapides aux plus lentes.
struct MediaPacePage: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var walking = false
    @State private var byArtist = false

    var body: some View {
        let sources = model.digests.digests.filter { $0.media != nil }
        let walks = sources.filter { $0.activity.lowercased().contains("marche") }, runs = sources.filter(\.isRun)
        let listens = (walking ? walks : runs).flatMap { $0.media ?? [] }
        let titles = MediaPace.titles(listens, byArtist: byArtist)
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                if !walks.isEmpty {
                    Picker("Sport", selection: $walking) { Text("Course").tag(false); Text("Marche").tag(true) }.pickerStyle(.segmented)
                }
                if listens.isEmpty {
                    UnavailableNote(message: "Aucune écoute enregistrée pour l’instant.", systemImage: "music.note",
                                    unlock: "autoriser l’app Musique dans Réglages, puis garder l’iPhone avec toi pendant la séance.")
                } else {
                    SectionCard(title: "Allure selon l’écoute", systemImage: "music.note.list", tint: IWTheme.accent) {
                        Picker("Regrouper", selection: $byArtist) { Text("Titres").tag(false); Text("Artistes").tag(true) }.pickerStyle(.segmented)
                        if titles.isEmpty {
                            UnavailableNote(message: "Aucun titre identifié.", systemImage: "music.note", unlock: "écouter avec l’app Musique de l’iPhone.")
                        }
                        ForEach(titles) { row($0) }
                    }
                    Text("Écart moyen avec le reste des mêmes séances, sans tenir compte du relief ni de la fatigue. Un titre entendu une seule fois ne prouve rien.")
                        .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .padding(IWTheme.marginH)
        }
        .screen_background()
        .navigationTitle("Musique et allure").navigationBarTitleDisplayMode(.inline)
        .onAppear { if runs.isEmpty, !walks.isEmpty { walking = true } }
    }

    private func row(_ item: MediaPace.Summary) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2)
                Text([item.artist, item.count == 1 ? "1 écoute" : "\(item.count) écoutes", Formatters.duration_string(seconds: item.seconds)].compactMap { $0 }.joined(separator: " · "))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(model.units.paceString(item.pace)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let gap = item.gap { GapLabel(gap: gap) }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
