import SwiftUI
import Charts
import iWorkoutShared

/// Surface de lecture commune à tous les graphiques de l'application.
///
/// UIKit arbitre la direction avant toute reconnaissance : un glissement vertical
/// n'est jamais retenu, la page défile dès le premier point. Les décisions sont
/// dans `ChartGestureRules`.
struct ChartTouchSurface: UIViewRepresentable {
    /// Présent lorsque le graphique vit dans un carrousel : un balayage vif change
    /// alors de page ; un glissement posé ou un maintien explore la courbe.
    var scrubbing: Binding<Bool>? = nil
    /// Efface la lecture : dès que le doigt quitte l'écran, ou peu après un simple toucher.
    let release: () -> Void
    let select: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isAccessibilityElement = false
        let coordinator = context.coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap))
        let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.hold))
        hold.minimumPressDuration = ChartGestureRules.holdDuration
        hold.allowableMovement = ChartGestureRules.holdTolerance
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        for gesture in [tap, hold, pan] {
            gesture.delegate = coordinator
            gesture.cancelsTouchesInView = false
            view.addGestureRecognizer(gesture)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.surface = self
        context.coordinator.openCard = context.environment.openCard
    }

    /// La vue peut disparaître pendant une exploration : la page doit rester défilable.
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) { coordinator.leave() }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var surface: ChartTouchSurface
        /// Dans une carte qui mène à une page, un toucher bref ouvre la page ; glisser ou maintenir lit la courbe.
        var openCard: (() -> Void)?
        private var origin: CGPoint?
        private var outcome = ChartGestureRules.HoldOutcome.undecided
        /// Défilement suspendu pendant une exploration, toujours rendu à la fin du geste.
        private var suspended: [UIScrollView] = []
        /// Un toucher bref laisse le temps de lire la valeur avant de l'effacer.
        private var fading: Task<Void, Never>?

        init(_ surface: ChartTouchSurface) { self.surface = surface }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return surface.scrubbing == nil
                ? ChartGestureRules.starts_exploration(velocityX: speed.x, velocityY: speed.y)
                : ChartGestureRules.starts_exploration_in_carousel(velocityX: speed.x, velocityY: speed.y)
        }

        /// Après un maintien, le défilement vertical reste possible tant que la
        /// direction n'est pas tranchée. Tous les autres couples sont exclusifs.
        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard gesture is UILongPressGestureRecognizer,
                  let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return Self.scrolls_vertically(scroll)
        }

        /// Le retour à l'écran précédent depuis le contenu et la pagination d'un
        /// carrousel attendent la décision du graphique, prise au premier mouvement.
        /// Le geste depuis le bord de l'écran reste prioritaire et le défilement
        /// vertical n'attend jamais.
        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard gesture is UIPanGestureRecognizer, other is UIPanGestureRecognizer,
                  !(other is UIScreenEdgePanGestureRecognizer) else { return false }
            if let scroll = other.view as? UIScrollView {
                return surface.scrubbing != nil && Self.pages_horizontally(scroll)
            }
            return surface.scrubbing == nil
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended else { return }
            if let openCard { return openCard() }
            surface.select(gesture.location(in: gesture.view).x)
            fading?.cancel()
            fading = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.clear() }
            }
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                fading?.cancel()
                surface.scrubbing?.wrappedValue = true
                surface.select(gesture.location(in: gesture.view).x)
            case .changed: surface.select(gesture.location(in: gesture.view).x)
            default: finish()
            }
        }

        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            // Les coordonnées de fenêtre ne bougent pas quand la page défile.
            let position = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                fading?.cancel()
                origin = position
                outcome = .undecided
                ChartSelectionFeedback.shared.isMuted = true
                surface.scrubbing?.wrappedValue = true
                surface.select(gesture.location(in: gesture.view).x)
            case .changed:
                if outcome == .undecided, let origin {
                    outcome = ChartGestureRules.resolve_hold(dx: position.x - origin.x, dy: position.y - origin.y)
                    if outcome == .explore {
                        ChartSelectionFeedback.shared.isMuted = false
                        suspend_scroll(around: gesture.view)
                    }
                    if outcome == .scroll {
                        // Annule le maintien : le défilement déjà en attente prend la suite.
                        gesture.isEnabled = false
                        gesture.isEnabled = true
                        return
                    }
                }
                if outcome != .scroll { surface.select(gesture.location(in: gesture.view).x) }
            default:
                finish()
            }
        }

        func finish() {
            if surface.scrubbing?.wrappedValue == true { surface.scrubbing?.wrappedValue = false }
            resume_scroll()
            ChartSelectionFeedback.shared.isMuted = false
            origin = nil
            outcome = .undecided
            clear()
        }

        private func clear() { withAnimation(.easeOut(duration: 0.2)) { surface.release() } }

        func leave() {
            fading?.cancel()
            resume_scroll()
            ChartSelectionFeedback.shared.isMuted = false
        }

        func resume_scroll() {
            for scroll in suspended { scroll.panGestureRecognizer.isEnabled = true }
            suspended.removeAll()
        }

        private func suspend_scroll(around view: UIView?) {
            var ancestor = view?.superview
            while let current = ancestor {
                if let scroll = current as? UIScrollView, scroll.panGestureRecognizer.isEnabled {
                    scroll.panGestureRecognizer.isEnabled = false
                    suspended.append(scroll)
                }
                ancestor = current.superview
            }
        }

        static func pages_horizontally(_ scroll: UIScrollView) -> Bool {
            scroll.contentSize.width > scroll.bounds.width && !scrolls_vertically(scroll)
        }

        static func scrolls_vertically(_ scroll: UIScrollView) -> Bool {
            scroll.contentSize.height > scroll.bounds.height
        }
    }
}

extension View {
    func inspectChart<Value: Plottable & Equatable>(_ selection: Binding<Value?>,
            scrubbing: Binding<Bool>? = nil, snap: @escaping (Value) -> Value? = { $0 }) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    ChartTouchSurface(scrubbing: scrubbing, release: { selection.wrappedValue = nil }) { location in
                        guard plot.width > 0,
                              let raw = proxy.value(atX: min(max(0, location), plot.width), as: Value.self),
                              let value = snap(raw), value != selection.wrappedValue else { return }
                        selection.wrappedValue = value
                        ChartSelectionFeedback.shared.changed()
                    }
                    .frame(width: plot.width, height: plot.height)
                    .position(x: plot.midX, y: plot.midY)
                }
            }
        }
    }
}
