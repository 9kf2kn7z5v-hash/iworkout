#if DEBUG
import UIKit

/// Mesure du défilement au simulateur : `--probe <onglet ou nom> [--probe-delay s]`.
/// Fait défiler la page à vitesse constante et compte le travail du fil d'affichage par image.
@MainActor
final class ScrollProbe: NSObject {
    private static var running: ScrollProbe?
    private var link: CADisplayLink?
    private weak var scroll: UIScrollView?
    private var last = 0.0, began = 0.0, forward = true, turns = 0
    private var late = 0.0, frames = 0, missed = 0, worst = 0.0, worstPlace = "", cpu = 0.0
    private let label: String

    private init(_ label: String) { self.label = label }

    static func start_if_requested() {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
        guard let target = value("--probe"), running == nil else { return }
        let probe = ScrollProbe(target)
        running = probe
        Task {
            try? await Task.sleep(for: .seconds(Double(value("--probe-delay") ?? "") ?? 6))
            probe.run()
        }
    }

    private static func thread_time() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    private func run() {
        func all(_ view: UIView) -> [UIScrollView] { ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return report("aucune fenêtre") }
        let visible = all(window).filter { $0.bounds.height > 300 && $0.contentSize.height > $0.bounds.height + 100
            && $0.convert($0.bounds, to: window).intersects(window.bounds) }
        guard let view = visible.max(by: { $0.contentSize.height < $1.contentSize.height }) else { return report("aucune liste") }
        scroll = view
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let scroll else { return finish("liste disparue") }
        let now = CACurrentMediaTime()
        if last == 0 { last = now; began = now; cpu = Self.thread_time(); return }
        let gap = now - last, frame = 1.0 / 60
        last = now
        frames += 1
        if gap > frame * 1.5 { missed += Int((gap / frame).rounded()) - 1; late += gap - frame }
        if gap > worst { worst = gap; worstPlace = String(format: "%.0f pt à %.1f s", scroll.contentOffset.y, now - began) }
        let top = -scroll.adjustedContentInset.top, bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        var y = scroll.contentOffset.y + (forward ? 1 : -1) * 1_600 * min(gap, 0.05)
        if y >= bottom { y = bottom; forward = false; turns += 1 }
        if y <= top { y = top; if !forward { forward = true; turns += 1 } }
        scroll.contentOffset.y = y
        if now - began >= 10 { finish(nil) }
    }

    private func finish(_ problem: String?) {
        link?.invalidate()
        if let problem { return report(problem) }
        let seconds = last - began
        report(String(format: "%.0f images/s · %d perdues · retard %.0f ms/s · pire %.0f ms (%@) · fil principal %.1f ms/image · %d allers",
                      Double(frames) / seconds, missed, late * 1000 / seconds, worst * 1000, worstPlace, (Self.thread_time() - cpu) * 1000 / Double(max(1, frames)), turns))
    }

    private func report(_ text: String) { print("SONDE \(label) : \(text)"); fflush(stdout); exit(0) }
}
#endif
