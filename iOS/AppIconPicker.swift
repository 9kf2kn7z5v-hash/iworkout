import SwiftUI
import UIKit
import iWorkoutShared

/// Icônes au choix. Les noms correspondent aux catalogues `AppIcon-…` et `IconPreview-…`
/// écrits par `scripts/prepare-app-icons.py`.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case sentier = "Sentier", cardio = "Cardio", elan = "Elan", horizon = "Horizon", ruban = "Ruban"
    case stade = "Stade", empreinte = "Empreinte", pulsation = "Pulsation", foulee = "Foulee"
    case vague = "Vague", piste = "Piste", basket = "Basket", rythme = "Rythme"
    case initiales = "Initiales", coureur = "Coureur", marine = "Marine", semelle = "Semelle"
    case signal = "Signal", sommet = "Sommet", anneau = "Anneau", orbite = "Orbite"
    case jade = "Jade", tempo = "Tempo", aurore = "Aurore", braise = "Braise", encre = "Encre"
    case initiales3D = "Initiales3D", coureur3D = "Coureur3D", marine3D = "Marine3D", semelle3D = "Semelle3D"
    case signal3D = "Signal3D", sommet3D = "Sommet3D", anneau3D = "Anneau3D", orbite3D = "Orbite3D"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .elan: tr("Élan")
        case .foulee: tr("Foulée")
        default:
            rawValue.hasSuffix("3D") ? tr(stored: String(rawValue.dropLast(2))) + " 3D" : tr(stored: rawValue)
        }
    }
    /// `nil` désigne l'icône principale pour le système.
    var systemName: String? { self == .sentier ? nil : "AppIcon-" + rawValue }
    var preview: Image { Image("IconPreview-" + rawValue) }

    @MainActor static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.systemName == name } ?? .sentier
    }

    /// Note l'icône choisie pour `scripts/watch-icon.sh`, qui donne la même à la montre.
    @MainActor static func note_for_watch() {
        let url = StorageLocation.support.appendingPathComponent("iWorkout/app-icon.txt"), data = Data(current.rawValue.utf8)
        guard (try? Data(contentsOf: url)) != data else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct AppIconThumbnail: View {
    let icon: AppIconChoice
    let size: CGFloat

    var body: some View {
        icon.preview.resizable().scaledToFit().frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(.gray.opacity(0.3), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Ligne des réglages, avec l'icône actuelle.
struct AppIconRow: View {
    @State private var current = AppIconChoice.sentier

    var body: some View {
        NavigationLink { AppIconPicker() } label: {
            HStack(spacing: 12) {
                AppIconThumbnail(icon: current, size: 34)
                Text(tr("Icône de l’app"))
                Spacer()
                Text(current.title).foregroundStyle(IWTheme.textSecondary)
            }
        }
        .accessibilityIdentifier("app-icon")
        .onAppear { current = .current }
    }
}

struct AppIconPicker: View {
    @State private var current = AppIconChoice.sentier
    @State private var changing = false
    @State private var failure: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 20) {
                ForEach(AppIconChoice.allCases) { icon in
                    let selected = icon == current
                    Button { choose(icon) } label: {
                        VStack(spacing: 8) {
                            AppIconThumbnail(icon: icon, size: 84)
                                .padding(5)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .strokeBorder(IWTheme.accent, lineWidth: selected ? 3 : 0)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill").font(.title2)
                                            .symbolRenderingMode(.palette).foregroundStyle(.white, IWTheme.accent)
                                    }
                                }
                            Text(icon.title).font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(icon.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("icon-" + icon.rawValue)
                }
            }
            .padding()
            Text(tr("La montre prendra cette icône à sa prochaine installation depuis le Mac. watchOS ne permet pas de la changer à distance."))
                .font(.footnote).foregroundStyle(IWTheme.textSecondary).multilineTextAlignment(.center)
                .padding(.horizontal, 24).padding(.bottom)
        }
        .screen_background()
        .navigationTitle(tr("Icône de l’app")).navigationBarTitleDisplayMode(.inline)
        .onAppear { current = .current }
        .alert(tr("Icône inchangée"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private func choose(_ icon: AppIconChoice) {
        guard icon != current, !changing else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            failure = tr("Cet appareil ne permet pas de changer l’icône.")
            return
        }
        // Sélection immédiate ; l’état réel du système la confirme ensuite.
        changing = true
        current = icon
        Task {
            do { try await UIApplication.shared.setAlternateIconName(icon.systemName) }
            catch { failure = error.localizedDescription }
            current = .current
            AppIconChoice.note_for_watch()
            changing = false
        }
    }
}
