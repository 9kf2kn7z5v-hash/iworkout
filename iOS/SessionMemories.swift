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
                    Label("Commentaire et photos", systemImage: "text.below.photo").font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
                        .accessibilityAddTraits(.isHeader)
                    if !comment.isEmpty {
                        Text(comment).font(.body).foregroundStyle(IWTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("session-comment")
                    }
                    if !photos.isEmpty { gallery }
                    if !isPrinted { actions }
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
        .alert("Action impossible", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    @ViewBuilder private var gallery: some View {
        let thumbnails = ForEach(photos) { photo in
            Button { opened = photo } label: { PhotoThumbnail(photo: photo) }.buttonStyle(.plain)
                .accessibilityLabel("Photo de la séance").accessibilityIdentifier("session-photo")
        }
        if isPrinted {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { thumbnails }
        } else {
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 8) { thumbnails } }.frame(height: PhotoThumbnail.side)
        }
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(IWTheme.accent)
    }

    @ViewBuilder private var buttons: some View {
        Button(comment.isEmpty ? "Commenter" : "Modifier", systemImage: "square.and.pencil") { writing = true }
            .accessibilityIdentifier("session-comment-edit")
        // Le sélecteur du système ne donne accès qu'aux photos choisies : aucune autorisation à demander.
        PhotosPicker(selection: $picked, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .images) {
            if adding { ProgressView().controlSize(.small) } else { Label("Ajouter des photos", systemImage: "photo.badge.plus") }
        }
        .disabled(adding)
        .accessibilityIdentifier("session-photo-add")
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
            if missed > 0 { failure = missed == 1 ? "Une photo n’a pas pu être ajoutée." : "\(missed) photos n’ont pas pu être ajoutées." }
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

private struct PhotoThumbnail: View {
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
            TextEditor(text: $text).focused($focused).scrollContentBackground(.hidden).padding(12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text("Sensations, parcours, météo…").foregroundStyle(.tertiary).padding(.horizontal, 17).padding(.vertical, 20).allowsHitTesting(false) }
                }
                .accessibilityIdentifier("session-comment-field")
                .screen_background()
                .navigationTitle("Commentaire").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: confirm).disabled(saving).accessibilityIdentifier("session-comment-save") }
                }
                .alert("Commentaire non enregistré", isPresented: $failed) { Button("OK", role: .cancel) {} } message: { Text("Ton texte est toujours là. Réessaie dans un instant.") }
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
private struct PhotoViewer: View {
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
                ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { dismiss() } }
                if let current { ToolbarItem(placement: .primaryAction) { ShareLink(item: current.url) } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Retirer la photo", systemImage: "trash", role: .destructive) { confirms = true }.accessibilityIdentifier("session-photo-delete")
                }
            }
            .confirmationDialog("Retirer cette photo de la séance ?", isPresented: $confirms, titleVisibility: .visible) {
                Button("Retirer", role: .destructive) {
                    guard let current else { return }
                    Task {
                        do {
                            try await remove(current)
                            dismiss()
                        } catch { failed = true }
                    }
                }
                Button("Annuler", role: .cancel) {}
            } message: { Text("L’original reste dans ta photothèque.") }
            .alert("La photo n’a pas pu être retirée", isPresented: $failed) { Button("OK", role: .cancel) {} }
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
        .accessibilityLabel("Photo de la séance")
    }
}
