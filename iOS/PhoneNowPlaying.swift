import AVFAudio
import MediaPlayer
import SwiftUI
import iWorkoutShared

/// Ce que l'iPhone joue pendant une séance. Seule l'app Musique donne ses titres ; pour les
/// autres apps, iOS dit qu'un son est joué, sans plus. `MediaHistory` complète après la séance.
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

    nonisolated static func kind(_ type: MPMediaType) -> String {
        if type.contains(.podcast) { return "podcast" }
        if type.contains(.audioBook) { return "audiobook" }
        if !type.isDisjoint(with: .anyVideo) { return "video" }
        return "music"
    }
}

extension MediaListen {
    var name: String { title ?? tr("App non identifiée") }
    var symbol: String {
        switch kind {
        case "podcast": "mic.fill"
        case "audiobook": "book.fill"
        case "video": "play.rectangle.fill"
        case "music": "music.note"
        default: "headphones"
        }
    }
    /// Appareil qui jouait un son sans titre.
    var unnamedDevice: String? {
        switch source {
        case NowPlaying.Source.otherOnWatch.rawValue: tr("Son joué par la montre")
        case NowPlaying.Source.otherOnPhone.rawValue: tr("Son joué par l’iPhone")
        default: nil
        }
    }
}

/// Écart d'allure : une flèche, un mot et une couleur.
private struct GapLabel: View {
    @Environment(PhoneAppModel.self) private var model
    let gap: Double

    var body: some View {
        let same = abs(gap) < 2
        Label(same ? tr("Même allure") : "\(model.units.paceGap(gap)) \(gap < 0 ? tr("plus vite") : tr("plus lent"))",
              systemImage: same ? "equal" : gap < 0 ? "arrow.up.right" : "arrow.down.right")
            .font(IWTheme.labelMedium()).labelStyle(.titleAndIcon).lineLimit(1)
            .foregroundStyle(same ? IWTheme.textSecondary : gap < 0 ? IWTheme.metricElevation : IWTheme.metricPace)
    }
}

/// Écoutes de la séance, rangées par app, chacune comparée au reste de la sortie.
struct SessionMediaPanel: View {
    @Environment(PhoneAppModel.self) private var model
    let session: RunningSession
    @State private var listens: [MediaListen] = []
    @State private var showsAll = false
    /// Au-delà, le reste s'ouvre à la demande : une heure de musique fait une vingtaine de titres.
    private static let shown = 6

    var body: some View {
        let visible = showsAll ? listens : Array(listens.prefix(Self.shown))
        OverviewPanel {
            Text(tr("Écouté pendant la séance")).font(.subheadline.weight(.semibold))
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                if let app = item.app, index == 0 || visible[index - 1].app != app {
                    Label(app, systemImage: item.symbol).font(.caption.weight(.semibold)).foregroundStyle(IWTheme.accent)
                }
                row(item)
            }
            if listens.count > visible.count {
                Button(tr(grouped: "Afficher les \(listens.count - visible.count) autres écoutes")) { withAnimation { showsAll = true } }
                    .font(.subheadline.weight(.medium)).foregroundStyle(IWTheme.accent).accessibilityIdentifier("media-more")
            }
            if listens.contains(where: { $0.title == nil }) {
                Text(tr("iOS ne communique ni l’app ni le titre des sons non identifiés."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
            if listens.contains(where: { $0.gap != nil }) {
                Text(tr("L’écart compare chaque écoute au reste de la séance. L’échauffement, le relief et la fatigue jouent aussi."))
                    .font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .task(id: session.mediaEvents) {
            let session = session
            listens = await Task.detached(priority: .userInitiated) { MediaPace.listens(session) }.value
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("session-media")
    }

    private func row(_ item: MediaListen) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(item.title == nil ? IWTheme.textSecondary : IWTheme.textPrimary).lineLimit(2)
                if let artist = item.artist ?? item.unnamedDevice { Text(artist).font(.subheadline).foregroundStyle(IWTheme.textSecondary).lineLimit(1) }
                Text(details(item)).font(IWTheme.label()).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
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

    private func details(_ item: MediaListen) -> String {
        [item.start.text(date: .omitted, time: .shortened), Formatters.duration_string(seconds: item.seconds),
         item.meanHeart.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// L'allure pendant les titres écoutés, du plus rapide au plus lent, dans les statistiques de course.
struct MediaPaceCard: View {
    @Environment(PhoneAppModel.self) private var model
    /// nil tant que l'historique n'a pas été lu.
    @State private var titles: [MediaPace.Summary]?

    var body: some View {
        AthleteCard(title: tr("Musique et allure"), systemImage: "music.note", tint: IWTheme.accent, identifier: "media-card") {
            MediaPacePage()
        } content: {
            if let titles, !titles.isEmpty {
                PlainHint(tr("Ton allure pendant chaque titre, comparée au reste de la même séance. Les plus rapides d’abord."))
                ForEach(titles) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(IWTheme.textPrimary).lineLimit(1)
                            if let artist = item.artist { Text(artist).font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary).lineLimit(1) }
                        }
                        Spacer(minLength: 8)
                        if let gap = item.gap { GapLabel(gap: gap) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if titles == nil || model.digests.isWorking {
                RowsSkeleton(rows: 3, label: tr("Lecture de l’historique"))
            } else {
                UnavailableNote(message: tr("Aucun titre comparé pour l’instant."), systemImage: "music.note", unlock: tr("courir en écoutant Apple Music, sur l’iPhone ou la montre."))
            }
        }
        .task(id: model.digests.revision) {
            guard !model.digests.phase.isLoading else { return }
            let runs = model.digests.runs
            let found = await Task.detached(priority: .userInitiated) {
                Array(MediaPace.titles(runs.flatMap { $0.media ?? [] }).filter { $0.gap != nil }.prefix(3))
            }.value
            if !Task.isCancelled { titles = found }
        }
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
                    Picker(tr("Sport"), selection: $walking) { Text(tr("Course")).tag(false); Text(tr("Marche")).tag(true) }.pickerStyle(.segmented)
                }
                if listens.isEmpty {
                    UnavailableNote(message: tr("Aucune écoute enregistrée pour l’instant."), systemImage: "music.note",
                                    unlock: tr("autoriser l’app Musique dans Réglages."))
                } else {
                    SectionCard(title: tr("Allure selon l’écoute"), systemImage: "music.note.list", tint: IWTheme.accent) {
                        Picker(tr("Regrouper"), selection: $byArtist) { Text(tr("Titres")).tag(false); Text(tr("Artistes")).tag(true) }.pickerStyle(.segmented)
                        if titles.isEmpty {
                            UnavailableNote(message: tr("Aucun titre identifié."), systemImage: "music.note", unlock: tr("écouter avec Apple Music, sur l’iPhone ou la montre."))
                        }
                        ForEach(titles) { item in
                            let played = (walking ? walks : runs).filter { ($0.media ?? []).contains { item.contains($0, byArtist: byArtist) } }
                            NavigationLink { MediaSessions(title: item.title, sessions: played) } label: { row(item, played) }
                                .buttonStyle(.plain).accessibilityIdentifier("media-title")
                        }
                    }
                    Text(tr("Touche un titre pour ouvrir sa séance. Écart moyen avec le reste des mêmes séances, sans tenir compte du relief ni de la fatigue. Un titre entendu une seule fois ne prouve rien."))
                        .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            .padding(IWTheme.marginH)
        }
        .screen_background()
        .navigationTitle(tr("Musique et allure")).navigationBarTitleDisplayMode(.inline)
        .onAppear { if runs.isEmpty, !walks.isEmpty { walking = true } }
    }

    private func row(_ item: MediaPace.Summary, _ played: [SessionDigest]) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2)
                Text([item.artist, item.count == 1 ? tr("1 écoute") : tr("\(item.count) écoutes"), Formatters.duration_string(seconds: item.seconds)].compactMap { $0 }.joined(separator: " · "))
                    .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                if let last = played.map(\.start).max() {
                    Text(played.count > 1 ? tr("Dans \(played.count) séances") : tr("Séance du \(MediaSessions.day(last))"))
                        .font(IWTheme.label()).foregroundStyle(IWTheme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(model.units.paceString(item.pace)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let gap = item.gap { GapLabel(gap: gap) }
            }
        }
        .padding(.vertical, 4).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Séances où un titre a été entendu. S'il n'y en a qu'une, sa fiche s'ouvre directement.
private struct MediaSessions: View {
    @Environment(PhoneAppModel.self) private var model
    let title: String
    let sessions: [SessionDigest]

    static func day(_ date: Date) -> String { date.formatted(.dateTime.locale(.app).day().month(.wide).hour().minute()) }

    var body: some View {
        if sessions.count == 1, let only = sessions.first {
            DigestDestination(id: only.id)
        } else {
            ThemedList {
                ForEach(sessions.sorted { $0.start > $1.start }) { session in
                    NavigationLink { DigestDestination(id: session.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.day(session.start)).font(.headline)
                            Text(session.activity).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("media-session-row")
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
    }
}
