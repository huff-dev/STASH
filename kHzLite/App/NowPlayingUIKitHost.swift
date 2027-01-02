import SwiftUI
import UIKit

/// Holds a weak reference to the floating mini player's UIKit view so the custom
/// zoom transition can expand from the bar.
final class MiniPlayerZoomRegistry {
    static let shared = MiniPlayerZoomRegistry()

    weak var sourceView: UIView?

    private init() {}
}

/// Shared pull-down progress while the Now Playing sheet is being dragged down,
/// used to zoom the full-bleed album artwork without re-laying out the page.
@MainActor
final class NowPlayingDragState: ObservableObject {
    static let shared = NowPlayingDragState()

    @Published var pullProgress: CGFloat = 0

    private init() {}
}

/// Lets blank areas of the lyrics overlay pass touches to the overlay window so the
/// swipe-down-to-close gesture still works, while real lyric text remains scrollable.
final class NowPlayingOverlayWindow: UIWindow {
    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let hit else { return nil }

        var ancestor: UIView? = hit
        var insideScrollView = false
        while let view = ancestor {
            if view is UIScrollView {
                insideScrollView = true
                break
            }
            ancestor = view.superview
        }

        guard insideScrollView, !LyricTextHitRegistry.shared.allowsScroll(at: point) else {
            return hit
        }
        return rootViewController?.view ?? hit
    }
}

/// Invisible anchor marking the floating Now Playing bar as the zoom-transition source.
struct MiniPlayerZoomSource: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        MiniPlayerZoomRegistry.shared.sourceView = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        MiniPlayerZoomRegistry.shared.sourceView = uiView
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        if MiniPlayerZoomRegistry.shared.sourceView === uiView {
            MiniPlayerZoomRegistry.shared.sourceView = nil
        }
    }
}

/// Hosting controller for Now Playing inside a dedicated overlay window. Because it
/// is the root controller of that window, it still controls the status bar style
/// without changing the color scheme of the app underneath.
final class NowPlayingHostingController: UIHostingController<AnyView> {
    override init(rootView: AnyView) {
        super.init(rootView: rootView)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }


    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isOpaque = false
    }
}

/// Presents Now Playing in a non-modal overlay `UIWindow` above the main window.
///
/// The main window and its navigation stack are never presented over, resized, or
/// blocked by a UIKit modal transition. Now Playing slides up from the bottom of
/// the screen and slides back down to close; it can also be dragged down, and once
/// dismissal begins the overlay stops receiving touches and is removed immediately,
/// so the page underneath accepts gestures right away.
struct NowPlayingHost: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let makeRootView: (@escaping () -> Void) -> AnyView

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(presenter: uiViewController)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: NowPlayingHost
        private var hostingController: NowPlayingHostingController?
        private var overlayWindow: UIWindow?
        private var panRecognizer: UIPanGestureRecognizer?
        private weak var mainWindow: UIWindow?
        private weak var presenterController: UIViewController?
        private var isDismissing = false
        private var isPrewarming = false
        private var dragStartOffset: CGFloat = 0

        private let presentDuration: TimeInterval = 0.4
        private let dismissDuration: TimeInterval = 0.3

        init(_ parent: NowPlayingHost) {
            self.parent = parent
        }

        func sync(presenter: UIViewController) {
            if parent.isPresented {
                presentIfNeeded(from: presenter)
            } else {
                dismissIfNeeded()
                prewarmIfNeeded(from: presenter)
            }
        }

        private func keyWindow(from presenter: UIViewController) -> UIWindow? {
            presenter.view.window
                ?? UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows)
                    .first(where: \.isKeyWindow)
                ?? UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows)
                    .first
        }

        /// Called directly from Now Playing's own dismiss controls and drag gesture.
        func dismissNowPlaying() {
            if parent.isPresented {
                parent.isPresented = false
            }
            dismissIfNeeded()
        }

        private func makeController() -> NowPlayingHostingController {
            let rootView = parent.makeRootView({ [weak self] in
                self?.dismissNowPlaying()
            })
            return NowPlayingHostingController(rootView: rootView)
        }

        /// Builds and lays out the Now Playing hosting controller before the user taps
        /// the bar, so presentation doesn't pay first-layout/SwiftUI setup cost.
        private func prewarmIfNeeded(from presenter: UIViewController) {
            guard hostingController == nil, !isPrewarming else { return }
            guard let window = keyWindow(from: presenter) else { return }
            isPrewarming = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.isPrewarming = false }
                guard self.hostingController == nil, !self.parent.isPresented else { return }
                let controller = self.makeController()
                controller.loadViewIfNeeded()
                controller.view.frame = window.bounds
                controller.view.layoutIfNeeded()
                self.hostingController = controller
            }
        }

        private func presentIfNeeded(from presenter: UIViewController) {
            guard parent.isPresented, !isDismissing, overlayWindow == nil else { return }

            guard let window = keyWindow(from: presenter), let scene = window.windowScene else {
                Task { @MainActor [weak self, weak presenter] in
                    guard let self, let presenter else { return }
                    self.presentIfNeeded(from: presenter)
                }
                return
            }

            presenterController = presenter
            mainWindow = window

            let controller: NowPlayingHostingController
            if let existing = hostingController {
                controller = existing
            } else {
                let created = makeController()
                created.loadViewIfNeeded()
                hostingController = created
                controller = created
            }

            let overlay = NowPlayingOverlayWindow(windowScene: scene)
            overlay.frame = window.frame
            overlay.windowLevel = window.windowLevel + 1
            overlay.backgroundColor = .clear
            overlay.isOpaque = false
            overlay.rootViewController = controller
            overlayWindow = overlay

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            overlay.addGestureRecognizer(pan)
            panRecognizer = pan

            controller.view.transform = .identity
            controller.view.alpha = 1
            NowPlayingDragState.shared.pullProgress = 0
            overlay.isHidden = false
            overlay.makeKeyAndVisible()
            MotionParallaxController.shared.setActive(true)

            controller.view.frame = overlay.bounds
            controller.view.layoutIfNeeded()
            controller.setNeedsStatusBarAppearanceUpdate()

            controller.view.transform = offscreenTransform(bounds: overlay.bounds)
            controller.view.alpha = 1

            // Critically damped: never overshoots upward past the top edge, which
            // would briefly expose the window behind at the bottom of the screen.
            UIView.animate(
                withDuration: presentDuration,
                delay: 0,
                usingSpringWithDamping: 1.0,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                controller.view.transform = .identity
            }
        }

        private func dismissIfNeeded() {
            guard let window = overlayWindow, !isDismissing else { return }
            isDismissing = true

            // Let touches through to the page below as soon as dismissal starts, so
            // the exit animation can never delay a swipe on the underlying page.
            window.isUserInteractionEnabled = false

            guard let controller = hostingController else {
                finishDismiss()
                return
            }

            UIView.animate(
                withDuration: dismissDuration,
                delay: 0,
                options: [.curveEaseIn, .beginFromCurrentState, .allowUserInteraction]
            ) {
                controller.view.transform = self.offscreenTransform(bounds: window.bounds)
            } completion: { [weak self] _ in
                self?.finishDismiss()
            }
        }

        private func finishDismiss() {
            let shouldReopen = parent.isPresented
            let presenter = presenterController
            cleanupOverlay()
            isDismissing = false
            if shouldReopen, let presenter {
                presentIfNeeded(from: presenter)
            }
        }

        private func cleanupOverlay() {
            NowPlayingDragState.shared.pullProgress = 0
            guard let window = overlayWindow else { return }
            if let pan = panRecognizer {
                pan.view?.removeGestureRecognizer(pan)
                panRecognizer = nil
            }
            MotionParallaxController.shared.setActive(false)
            window.isHidden = true
            window.rootViewController = nil
            overlayWindow = nil

            if let controller = hostingController {
                controller.view.transform = .identity
                controller.view.alpha = 1
            }

            mainWindow?.makeKey()
            mainWindow?.rootViewController?.setNeedsStatusBarAppearanceUpdate()
            mainWindow = nil
        }

        /// Fully offscreen below the bottom edge, used for the slide-up/slide-down
        /// open and close transitions.
        private func offscreenTransform(bounds: CGRect) -> CGAffineTransform {
            let height = bounds.height > 0 ? bounds.height : UIScreen.main.bounds.height
            return CGAffineTransform(translationX: 0, y: height)
        }

        // MARK: Interactive dismissal

        /// Translate the whole hosting view as one fixed-size layer while dragging.
        /// This keeps the full-bleed artwork from being re-laid out or resized and
        /// avoids any coordinate feedback from moving the SwiftUI view itself.
        @objc private func handleDismissPan(_ pan: UIPanGestureRecognizer) {
            guard let window = overlayWindow, let controller = hostingController else { return }

            switch pan.state {
            case .began:
                // Continue from the current on-screen position if interrupted mid-animation.
                let current = controller.view.layer.presentation()?.affineTransform().ty
                    ?? controller.view.transform.ty
                controller.view.layer.removeAllAnimations()
                dragStartOffset = max(0, current)
                controller.view.transform = CGAffineTransform(translationX: 0, y: dragStartOffset)
                NowPlayingDragState.shared.pullProgress = dragProgress(for: dragStartOffset, in: window)

            case .changed:
                guard !isDismissing else { return }
                let translation = dragStartOffset + pan.translation(in: window).y
                let offset = max(0, min(translation, window.bounds.height))
                UIView.performWithoutAnimation {
                    controller.view.transform = CGAffineTransform(translationX: 0, y: offset)
                }
                NowPlayingDragState.shared.pullProgress = dragProgress(for: offset, in: window)

            case .ended:
                guard !isDismissing else { return }
                resetDragProgress(animated: true)
                let translation = dragStartOffset + pan.translation(in: window).y
                let velocity = pan.velocity(in: window).y
                let projected = translation + velocity * 0.22
                if translation > 120 || projected > 280 || velocity > 900 {
                    if parent.isPresented {
                        parent.isPresented = false
                    }
                    dismissIfNeeded()
                } else {
                    springBack(controller: controller)
                }

            case .cancelled, .failed:
                guard !isDismissing else { return }
                resetDragProgress(animated: true)
                springBack(controller: controller)

            default:
                break
            }
        }

        private func dragProgress(for offset: CGFloat, in window: UIWindow) -> CGFloat {
            let travel = max(window.bounds.height * 0.45, 1)
            return min(max(offset / travel, 0), 1)
        }

        private func resetDragProgress(animated: Bool) {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    NowPlayingDragState.shared.pullProgress = 0
                }
            } else {
                NowPlayingDragState.shared.pullProgress = 0
            }
        }

        private func springBack(controller: NowPlayingHostingController) {
            UIView.animate(
                withDuration: 0.32,
                delay: 0,
                usingSpringWithDamping: 1.0,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                controller.view.transform = .identity
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let window = overlayWindow,
                  let controller = hostingController,
                  !isDismissing,
                  controller.presentedViewController == nil else {
                return false
            }

            // Leave the transport, scrubber and volume controls to SwiftUI: allow
            // drags only above the controls region (above the audio track).
            let safeBottom = controller.view.safeAreaInsets.bottom
            let controlsTop = window.bounds.height - safeBottom - 282
            let location = pan.location(in: window)
            let velocity = pan.velocity(in: window)
            guard location.y >= 0, location.y <= controlsTop else {
                return false
            }
            var hitView = window.hitTest(location, with: nil)
            while let view = hitView {
                if view is UIScrollView {
                    return false
                }
                hitView = view.superview
            }
            return abs(velocity.y) >= abs(velocity.x)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
