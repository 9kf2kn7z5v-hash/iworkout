import PhotosUI
import SwiftUI
import iWorkoutShared

/// Commentaire et photos d'une séance, modifiables depuis sa fiche.
/// Le commentaire est celui du journal : les deux écrans montrent le même texte.
struct SessionMemories: View {
    let session: RunningSession
    @Environment(\.isPrinted) private var isPrinted
    @State private var comment = ""
    @State private var photos: [SessionPhoto] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var picks = false
    @State private var opened: SessionPhoto?
    @State private var adding = false
    @State private var writing = false
    @State private var failure: String?

    private var key: UUID { SessionJournal.key(session) }
    private var isEmpty: Bool { comment.isEmpty && photos.isEmpty }

    var body: some View {
        Group {
            if !isPrinted || !isEmpty {
                OverviewPanel {
                    HStack {
                        CardTitle(tr("Souvenirs de la séance"), "photo.on.rectangle.angled")
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        if !photos.isEmpty {
                            Text(photos.count == 1 ? tr("1 photo") : tr("\(photos.count) photos")).font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                        }
                    }
                    if !comment.isEmpty { note } else if !isPrinted { emptyNote }
                    gallery
                }
            }
        }
        .task(id: key) { await load() }
        .onChange(of: picked) { _, items in if !items.isEmpty { add(items) } }
        .sheet(isPresented: $writing) { CommentEditor(text: comment, save: save) }
        .fullScreenCover(item: $opened) { photo in
            PhotoViewer(photos: photos, selection: photo.id) { removed in
                try await SessionPhotoStore.shared.remove(removed)
                await load()
            }
        }
        .alert(tr("Action impossible"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    // MARK: - Commentaire

    private var note: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule().fill(IWTheme.accent).frame(width: 3)
            Text(comment).font(.body).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("session-comment")
            if !isPrinted {
                Button(tr("Modifier le commentaire"), systemImage: "pencil") { writing = true }
                    .labelStyle(.iconOnly).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                    .frame(width: IWTheme.touchTarget, height: IWTheme.touchTarget).contentShape(Rectangle())
                    .buttonStyle(.plain).padding(.vertical, -11).padding(.trailing, -10)
                    .accessibilityIdentifier("session-comment-edit")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2)
    }

    private var emptyNote: some View {
        Button { writing = true } label: {
            HStack {
                Text(tr("Comment s’est passée ta séance ?")).foregroundStyle(IWTheme.textSecondary)
                Spacer(minLength: 8)
                Image(systemName: "pencil").foregroundStyle(IWTheme.accent)
            }
            .font(.subheadline)
            .padding(.horizontal, 14).frame(minHeight: IWTheme.touchTarget)
            .background(IWTheme.tile, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Ajouter un commentaire"))
        .accessibilityIdentifier("session-comment-edit")
    }

    // MARK: - Photos

    /// Cases visibles avant « +N » ; la dernière case de la grille sert à ajouter.
    private static let shown = 5

    @ViewBuilder private var gallery: some View {
        if photos.isEmpty {
            if !isPrinted { picker { emptyPhotos } }
        } else {
            let visible = isPrinted ? photos : Array(photos.prefix(Self.shown)), rest = photos.count - visible.count
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(visible) { photo in
                    let hidden = photo == visible.last ? rest : 0
                    Button { opened = photo } label: {
                        PhotoThumbnail(photo: photo).overlay {
                            if hidden > 0 {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.5))
                                Text("+\(hidden)").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(hidden > 0 ? tr("Photo de la séance, et \(hidden) de plus") : tr("Photo de la séance")).accessibilityIdentifier("session-photo")
                }
                if !isPrinted { picker { addTile } }
            }
        }
    }

    /// Le sélecteur du système ne donne accès qu'aux photos choisies : aucune autorisation à demander.
    private func picker(@ViewBuilder _ label: () -> some View) -> some View {
        Button { picks = true } label: { label().contentShape(Rectangle()) }
            .photosPicker(isPresented: $picks, selection: $picked, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .images)
            .buttonStyle(IWCardPressStyle()).disabled(adding)
            .accessibilityLabel(tr("Ajouter des photos"))
            .accessibilityIdentifier("session-photo-add")
    }

    @ViewBuilder private var addSymbol: some View {
        if adding { ProgressView() } else { Image(systemName: "photo.badge.plus").font(.title3).foregroundStyle(IWTheme.accent) }
    }

    private var addTile: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay { addSymbol }.modifier(DashedTile())
    }

    private var emptyPhotos: some View {
        HStack(spacing: 10) {
            addSymbol
            Text(adding ? tr("Ajout en cours…") : tr("Ajouter des photos")).font(.subheadline.weight(.medium)).foregroundStyle(IWTheme.accent)
        }
        .frame(maxWidth: .infinity, minHeight: 76)
        .modifier(DashedTile())
    }

    private func load() async {
        let journal = try? await SessionJournalStore.shared.load()
        comment = journal?.entries[key]?.notes ?? session.comment ?? ""
        photos = await SessionPhotoStore.shared.photos(key)
    }

    private func add(_ items: [PhotosPickerItem]) {
        adding = true
        Task {
            var missed = 0
            for item in items {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw SessionPhotoStore.Failure.unreadable }
                    try await SessionPhotoStore.shared.add(data, to: key)
                } catch { missed += 1 }
            }
            picked = []
            adding = false
            await load()
            if missed > 0 { failure = missed == 1 ? tr("Une photo n’a pas pu être ajoutée.") : tr("\(missed) photos n’ont pas pu être ajoutées.") }
        }
    }

    private func save(_ text: String) async -> Bool {
        let key = self.key, blank = SessionJournal.Entry(session: session)
        do {
            try await SessionJournalStore.shared.update { $0.entries[key, default: blank].notes = text }
            comment = text
            NotificationCenter.default.post(name: Notification.Name("iWorkoutJournalUpdated"), object: nil)
            return true
        } catch { return false }
    }
}

/// Emplacement libre, en pointillés.
private struct DashedTile: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(IWTheme.accent.opacity(0.06), in: shape)
            .overlay { shape.strokeBorder(IWTheme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4])) }
            .contentShape(Rectangle())
    }
}

struct PhotoThumbnail: View {
    static let side: CGFloat = 104
    let photo: SessionPhoto
    @State private var image: UIImage?

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { IWTheme.separator.opacity(0.5) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .task(id: photo.id) { image = await SessionPhotoStore.image(photo, side: 420) }
    }
}

private struct CommentEditor: View {
    @State var text: String
    let save: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var failed = false
    @State private var saving = false

    var body: some View {
        NavigationStack {
            TextEditor(text: $text).focused($focused).scrollDismissesKeyboard(.interactively).scrollContentBackground(.hidden).padding(12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text(tr("Sensations, parcours, météo…")).foregroundStyle(.tertiary).padding(.horizontal, 17).padding(.vertical, 20).allowsHitTesting(false) }
                }
                .accessibilityIdentifier("session-comment-field")
                .screen_background()
                .navigationTitle(tr("Commentaire")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(tr("Enregistrer"), action: confirm).disabled(saving).accessibilityIdentifier("session-comment-save") }
                }
                .alert(tr("Commentaire non enregistré"), isPresented: $failed) { Button("OK", role: .cancel) {} } message: { Text(tr("Ton texte est toujours là. Réessaie dans un instant.")) }
        }
        .onAppear { focused = true }
        .interactiveDismissDisabled(saving)
    }

    private func confirm() {
        saving = true
        Task {
            if await save(text.trimmingCharacters(in: .whitespacesAndNewlines)) { dismiss() } else { failed = true }
            saving = false
        }
    }
}

/// Photos en plein écran, avec partage et retrait.
struct PhotoViewer: View {
    let photos: [SessionPhoto]
    @State var selection: String
    let remove: (SessionPhoto) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirms = false
    @State private var failed = false

    private var current: SessionPhoto? { photos.first { $0.id == selection } }

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(photos) { FullPhoto(photo: $0).tag($0.id) }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
            .background(.black).ignoresSafeArea()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } }
                if let current { ToolbarItem(placement: .primaryAction) { ShareLink(item: current.url) } }
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("Retirer la photo"), systemImage: "trash", role: .destructive) { confirms = true }.accessibilityIdentifier("session-photo-delete")
                }
            }
            .confirmationDialog(tr("Retirer cette photo ?"), isPresented: $confirms, titleVisibility: .visible) {
                Button(tr("Retirer"), role: .destructive) {
                    guard let current else { return }
                    Task {
                        do {
                            try await remove(current)
                            dismiss()
                        } catch { failed = true }
                    }
                }
                Button(tr("Annuler"), role: .cancel) {}
            } message: { Text(tr("L’original reste dans ta photothèque.")) }
            .alert(tr("La photo n’a pas pu être retirée"), isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
        .preferredColorScheme(.dark)
    }
}

private struct FullPhoto: View {
    let photo: SessionPhoto
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView().tint(.white) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { image = await SessionPhotoStore.image(photo, side: SessionPhotoStore.largestSide) }
        .accessibilityLabel(tr("Photo"))
    }
}
