import Photos
import SwiftUI
import iWorkoutShared

extension EnvironmentValues {
    /// Fiche dessinée dans une image : tout est déplié, rien n'attend un geste.
    @Entry var isPrinted = false
}

/// Image de toute la fiche d'une séance, du titre à la dernière mesure.
///
/// La page est posée dans une fenêtre placée derrière l'app puis photographiée tranche par tranche :
/// une carte graphique refuse une vue aussi haute d'un seul tenant, et une image SwiftUI hors
/// écran ne chargerait ni la carte ni les photos.
@MainActor
enum SessionPicture {
    private static let width: CGFloat = 430
    private static let slice: CGFloat = 900
    private static let scale: CGFloat = 2

    static func render(detail: SessionDetailModel, model: PhoneAppModel, dark: Bool) async -> UIImage? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })
        else { return nil }
        let page = PrintedSession(detail: detail, unitSystem: model.settings.unitSystem)
            .environment(model).environment(\.isPrinted, true).environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, dark ? .dark : .light)
            .transaction { $0.disablesAnimations = true }
        let host = UIHostingController(rootView: page)
        host.safeAreaRegions = []
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal - 1
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = UIViewController()
        window.frame = CGRect(x: 0, y: 0, width: width, height: slice)
        window.isHidden = false
        defer { window.isHidden = true }
        guard let container = window.rootViewController else { return nil }
        container.addChild(host)
        container.view.addSubview(host.view)
        host.didMove(toParent: container)

        // La hauteur se stabilise quand la carte, le journal et les photos sont lus.
        var height: CGFloat = 0
        for _ in 0..<6 {
            let wanted = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)
            host.view.frame = CGRect(x: 0, y: 0, width: width, height: wanted)
            let isStable = wanted == height
            height = wanted
            try? await Task.sleep(for: .milliseconds(isStable ? 900 : 350))
            if isStable || Task.isCancelled { break }
        }
        guard height > 0, height < 30_000, !Task.isCancelled else { return nil }

        var slices: [(UIImage, CGFloat)] = []
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        for top in stride(from: 0, to: height, by: slice) {
            host.view.frame.origin.y = -top
            // Une image d'écran entre deux tranches : le verre et les graphiques suivent le déplacement.
            try? await Task.sleep(for: .milliseconds(60))
            slices.append((UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }, top))
        }
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            for (image, top) in slices { image.draw(at: CGPoint(x: 0, y: top)) }
        }
    }
}

private struct PrintedSession: View {
    let detail: SessionDetailModel
    let unitSystem: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SessionOverview(detail: detail, unitSystem: unitSystem, trackColorMode: .constant(.none), retry: {}, open: { _ in })
            Text("iWorkout").font(.footnote.weight(.semibold)).foregroundStyle(IWTheme.textSecondary).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, IWTheme.marginH)
        .padding(.vertical, 22)
        .frame(width: 430)
        .screen_background()
    }
}

/// Aperçu de l'image, puis partage ou enregistrement dans la photothèque.
struct SessionPictureView: View {
    let detail: SessionDetailModel
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var shares = false
    @State private var saved = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .padding().accessibilityLabel(tr("Image de toute la séance")).accessibilityIdentifier("session-picture")
                    }
                    .safeAreaInset(edge: .bottom) { actions }
                } else if failed {
                    LoadFailureNote(message: tr("L’image n’a pas pu être créée.")) { Task { await prepare() } }.padding()
                } else {
                    ProgressView(tr("Création de l’image…")).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .screen_background()
            .navigationTitle(tr("Photo de la séance")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { dismiss() } } }
        }
        .task { if image == nil { await prepare() } }
        .sheet(isPresented: $shares) { if let file { ShareSheet(url: file) } }
        .alert(tr("Photothèque"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button { shares = true } label: { Label(tr("Partager"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 34) }
                .iw_prominent().accessibilityIdentifier("picture-share")
            Button { save() } label: {
                Label(saved ? tr("Enregistrée") : tr("Enregistrer"), systemImage: saved ? "checkmark" : "photo.badge.arrow.down").frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered).disabled(saved).accessibilityIdentifier("picture-save")
        }
        .tint(IWTheme.accent).lineLimit(1).minimumScaleFactor(0.8)
        .padding().background(.bar)
    }

    private func prepare() async {
        failed = false
        let picture = await SessionPicture.render(detail: detail, model: model, dark: scheme == .dark)
        guard !Task.isCancelled else { return }
        let name = "iWorkout \(detail.session.startDate.formatted(.iso8601.year().month().day())).png"
        file = await Task.detached(priority: .userInitiated) { () -> URL? in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            guard let data = picture?.pngData(), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
            return url
        }.value
        image = file == nil ? nil : picture
        failed = image == nil
    }

    /// Ajout seul : l'app ne lit pas la photothèque.
    private func save() {
        guard let file else { return }
        Task {
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                message = tr("iWorkout n’a pas le droit d’ajouter des images. Tu peux l’autoriser dans Réglages › Apps › iWorkout › Photos.")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetCreationRequest.creationRequestForAssetFromImage(atFileURL: file) }
                saved = true
            } catch { message = tr("L’image n’a pas pu être enregistrée. Vérifie l’espace disponible.") }
        }
    }
}
