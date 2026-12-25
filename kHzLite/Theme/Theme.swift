import Foundation
import SwiftUI
import UIKit

// MARK: - Color helpers

extension Color {
    /// Creates an sRGB color from a 6- or 8-digit hex string (with or without `#`).
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)

        let red, green, blue, alpha: Double
        switch cleaned.count {
        case 6:
            red = Double((value >> 16) & 0xFF) / 255.0
            green = Double((value >> 8) & 0xFF) / 255.0
            blue = Double(value & 0xFF) / 255.0
            alpha = 1.0
        case 8:
            red = Double((value >> 24) & 0xFF) / 255.0
            green = Double((value >> 16) & 0xFF) / 255.0
            blue = Double((value >> 8) & 0xFF) / 255.0
            alpha = Double(value & 0xFF) / 255.0
        default:
            red = 1.0
            green = 1.0
            blue = 1.0
            alpha = 1.0
        }

        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

// MARK: - Design tokens

enum Theme {
    /// Static system background that follows the native iOS dark/light appearance.
    static let background = Color(uiColor: .systemBackground)
    static let surface = Color(uiColor: .secondarySystemBackground)
    /// Monochrome grey accent (near-white in dark mode, dark grey in light mode).
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.88, alpha: 1.0)
            : UIColor(white: 0.18, alpha: 1.0)
    })
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let tertiaryText = Color(uiColor: .tertiaryLabel)
    static let separator = Color(uiColor: .separator)
    static let cardFill = Color(uiColor: .secondarySystemBackground)
    static let cardStroke = Color.primary.opacity(0.08)
    static let horizontalPadding: CGFloat = 20

    /// Global text scale. Every text element in the app uses this helper so the
    /// whole UI stays consistently compact.
    static let fontScale: CGFloat = 0.88

    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size * fontScale, weight: weight)
    }
}

// MARK: - iOS 26 Liquid Glass helpers

extension Glass {
    /// `.regular` with optional tint/interactivity, used by all custom glass controls.
    static func adaptive(interactive: Bool = false, tint: Color? = nil) -> Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
}

extension View {
    /// Liquid Glass capsule using the system material (lensing, highlights, adaptive shadows).
    func glassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        glassEffect(Glass.adaptive(interactive: interactive, tint: tint), in: Capsule())
    }

    /// Liquid Glass rounded rectangle for custom top-bar groups or controls.
    func glassRoundedRect(cornerRadius: CGFloat = 24, interactive: Bool = false, tint: Color? = nil) -> some View {
        glassEffect(
            Glass.adaptive(interactive: interactive, tint: tint),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    /// Liquid Glass circle for icon buttons.
    func glassCircle(interactive: Bool = false, tint: Color? = nil) -> some View {
        glassEffect(Glass.adaptive(interactive: interactive, tint: tint), in: Circle())
    }

    /// Hides the stock navigation bar so every screen can use its own floating glass
    /// controls. Also disables the system swipe-back gesture so it cannot fire alongside
    /// our custom edge-swipe navigation and desynchronise the path.
    func hideSystemNavigationBar() -> some View {
        toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .background(InteractivePopGestureDisabler().frame(width: 0, height: 0))
    }

    /// Extra bottom breathing room for scroll content underneath the native tab bar + accessory.
    func floatingBarInset() -> some View {
        contentMargins(.bottom, 104, for: .scrollContent)
    }

    /// Fades the scrolling large page title out once the compact centered title takes
    /// over, so the large title never lingers visibly behind the translucent header.
    func collapsingLargeTitle(_ collapsed: Bool) -> some View {
        opacity(collapsed ? 0 : 1)
            .animation(.easeInOut(duration: 0.18), value: collapsed)
    }

    /// Swipe right from anywhere on the page to pop back to the previous screen.
    /// Requires a clearly horizontal drag (2? wider than vertical) so diagonal
    /// vertical scrolling does not accidentally navigate back. Navigation triggers as
    /// soon as the threshold is crossed instead of waiting for finger lift.
    func edgeSwipeToGoBack(action: @escaping () -> Void) -> some View {
        modifier(EdgeSwipeBackModifier(action: action))
    }
}

private struct EdgeSwipeBackModifier: ViewModifier {
    let action: () -> Void
    @State private var didTrigger = false

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .onChanged { value in
                    guard !didTrigger else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard dx > 50, abs(dx) > abs(dy) * 2.0 else { return }
                    didTrigger = true
                    DispatchQueue.main.async {
                        action()
                    }
                }
                .onEnded { _ in
                    didTrigger = false
                }
        )
    }
}

/// Disables the stock UIKit interactive-pop gesture of the enclosing NavigationStack so
/// it can never run at the same time as our custom edge-swipe navigation (which
/// previously desynchronised the path and produced a blank root page).
struct InteractivePopGestureDisabler: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            disableInteractivePop()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            disableInteractivePop()
            // SwiftUI may re-enable the gesture after its push transition settles.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.disableInteractivePop()
            }
        }

        override func viewWillLayoutSubviews() {
            super.viewWillLayoutSubviews()
            disableInteractivePop()
        }

        func disableInteractivePop() {
            var responder: UIResponder? = self
            while let current = responder {
                if let nav = current as? UINavigationController {
                    nav.interactivePopGestureRecognizer?.isEnabled = false
                    return
                }
                if let controller = current as? UIViewController,
                   let nav = controller.navigationController {
                    nav.interactivePopGestureRecognizer?.isEnabled = false
                    return
                }
                responder = current.next
            }
            navigationController?.interactivePopGestureRecognizer?.isEnabled = false
            parent?.navigationController?.interactivePopGestureRecognizer?.isEnabled = false
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.disableInteractivePop()
    }
}

// MARK: - Content card surface

struct ContentCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.cardFill)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 0.75)
            }
    }
}

extension View {
    func contentCard(cornerRadius: CGFloat = 22) -> some View {
        modifier(ContentCardModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Tap-only button styles

/// Primitive button style that only fires on a genuine tap. Swipes, scrolls and
/// drags never trigger the action (unlike a plain SwiftUI Button whose action can
/// still fire when a drag begins and ends inside the label).
struct TapOnlyButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TapOnlyButtonBody(configuration: configuration)
    }
}

/// Pressable content-tile style, also tap-only. The `scale` parameter is kept so
/// existing call sites stay source-compatible.
struct PressableButtonStyle: PrimitiveButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        TapOnlyButtonBody(configuration: configuration)
    }
}

private struct TapOnlyButtonBody: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .onTapGesture {
                guard isEnabled else { return }
                configuration.trigger()
            }
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Limited pull-down overscroll

private var stashOverscrollObservationKey: UInt8 = 0
private let stashMaxPullDownDistance: CGFloat = 40

/// Observes every app scroll view and caps its top overscroll so dragging down
/// still gives a small bounce, but not the full rubber-band/refresh distance.
private final class ScrollOverscrollLimiter: NSObject {
    static let shared = ScrollOverscrollLimiter()
    private var isClamping = false

    func attach(to scrollView: UIScrollView) {
        guard objc_getAssociatedObject(scrollView, &stashOverscrollObservationKey) == nil else { return }
        objc_setAssociatedObject(
            scrollView,
            &stashOverscrollObservationKey,
            NSNumber(value: true),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        scrollView.addObserver(self, forKeyPath: "contentOffset", options: [.new], context: nil)
    }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard
            keyPath == "contentOffset",
            !isClamping,
            let scrollView = object as? UIScrollView
        else { return }

        let restingTop = -scrollView.adjustedContentInset.top
        let minimumY = restingTop - stashMaxPullDownDistance
        guard scrollView.contentOffset.y < minimumY else { return }

        var clamped = scrollView.contentOffset
        clamped.y = minimumY
        isClamping = true
        scrollView.setContentOffset(clamped, animated: false)
        isClamping = false
    }
}

private typealias ScrollViewDidMoveToWindowIMP = @convention(c) (AnyObject, Selector) -> Void

private let stashScrollViewDidMoveToWindow: ScrollViewDidMoveToWindowIMP = { object, selector in
    guard let scrollView = object as? UIScrollView else { return }
    if let superclass = class_getSuperclass(UIScrollView.self),
       let superImplementation = class_getMethodImplementation(superclass, selector) {
        unsafeBitCast(superImplementation, to: ScrollViewDidMoveToWindowIMP.self)(object, selector)
    }
    ScrollOverscrollLimiter.shared.attach(to: scrollView)
}

extension UIScrollView {
    private static let installOverscrollLimiter: Void = {
        let selector = #selector(UIView.didMoveToWindow)
        guard let superMethod = class_getInstanceMethod(UIView.self, selector) else { return }
        class_replaceMethod(
            UIScrollView.self,
            selector,
            unsafeBitCast(stashScrollViewDidMoveToWindow, to: IMP.self),
            method_getTypeEncoding(superMethod)
        )
    }()

    /// Reduces top pull-down bounce to `stashMaxPullDownDistance` on all app
    /// scroll views instead of disabling bounce completely.
    static func limitPullDownOverscrollGlobally() {
        _ = installOverscrollLimiter
    }
}
