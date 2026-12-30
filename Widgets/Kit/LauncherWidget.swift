#if os(watchOS)
import ImageIO
import SwiftUI
import WidgetKit

private struct LauncherEntry: TimelineEntry {
    let date = Date()
    let icon: UIImage?

    /// L'icône copiée à la compilation par la cible (voir `project.yml`), ramenée à la taille de l'emplacement :
    /// watchOS n'affiche rien du tout quand l'image dépasse de peu celle du cadran.
    init(fitting size: CGSize) {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: min(size.width, size.height) * 2] as CFDictionary
        icon = Bundle.main.url(forResource: "LauncherIcon", withExtension: "png")
            .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
            .map { UIImage(cgImage: $0) }
    }
}

private struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(fitting: context.displaySize) }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
        completion(LauncherEntry(fitting: context.displaySize))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        completion(Timeline(entries: [LauncherEntry(fitting: context.displaySize)], policy: .never))
    }
}

/// L'icône de l'app, celle choisie sur l'iPhone. Sur un cadran teinté, une silhouette reste lisible.
private struct LauncherFace: View {
    @Environment(\.widgetRenderingMode) private var mode
    let icon: UIImage?

    var body: some View {
        if mode == .fullColor, let icon {
            Image(uiImage: icon).resizable().scaledToFill().clipShape(Circle())
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "figure.run").font(.title2.weight(.semibold)).widgetAccentable()
            }
            .clipShape(Circle())
        }
    }
}

/// Complication ronde : un toucher ouvre l'app.
struct LauncherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "iWorkoutLauncher", provider: LauncherProvider()) { entry in
            LauncherFace(icon: entry.icon)
                .unredacted()
                .containerBackground(.clear, for: .widget)
                .accessibilityLabel(tr("Ouvrir iWorkout"))
        }
        .configurationDisplayName(tr("Ouvrir iWorkout"))
        .description(tr("Lance l’app d’un toucher depuis le cadran."))
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}
#endif
