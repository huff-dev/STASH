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
    /// Light border used for checked selection boxes across the app.
    static let checkboxBorder = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.62, alpha: 1.0)
            : UIColor(white: 0.38, alpha: 1.0)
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

    /// Adds a dark blurred backdrop behind a page header only once its title
    /// collapses during downward scrolling.
    func collapsedHeaderBackground(_ isCollapsed: Bool) -> some View {
        background {
            if isCollapsed {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color.black.opacity(0.26)
                }
                .ignoresSafeArea(edges: .top)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isCollapsed)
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

// MARK: - Badge shine

/// Periodic left-to-right diagonal specular sweep for compact source badges.
private struct BadgeShineModifier: ViewModifier {
    let cornerRadius: CGFloat
    let highlight: Color
    var cycleDuration: Double = 5.5
    var sweepDuration: Double = 0.8

    @State private var startDate = Date()

    func body(content: Content) -> some View {
        content.overlay {
            TimelineView(.animation) { timeline in
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    let height = max(proxy.size.height, 1)
                    let bandWidth = width * 0.48
                    let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                    let cycle = max(cycleDuration, 0.1)
                    let sweep = min(max(sweepDuration, 0.1), cycle)
                    let cycleTime = elapsed.truncatingRemainder(dividingBy: cycle)
                    let progress: CGFloat? = cycleTime < sweep
                        ? CGFloat(cycleTime / sweep)
                        : nil

                    ZStack {
                        if let progress {
                            let x = -width / 2 - bandWidth / 2
                                + progress * (width + bandWidth)

                            LinearGradient(
                                stops: [
                                    .init(color: highlight.opacity(0), location: 0.0),
                                    .init(color: highlight.opacity(0.55), location: 0.34),
                                    .init(color: highlight, location: 0.50),
                                    .init(color: highlight.opacity(0.55), location: 0.66),
                                    .init(color: highlight.opacity(0), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: bandWidth, height: height * 2)
                            .rotationEffect(.degrees(18))
                            .offset(x: x)
                        }
                    }
                    .frame(width: width, height: height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func badgeShine(
        cornerRadius: CGFloat,
        highlight: Color,
        cycleDuration: Double = 5.5,
        sweepDuration: Double = 0.8
    ) -> some View {
        modifier(
            BadgeShineModifier(
                cornerRadius: cornerRadius,
                highlight: highlight,
                cycleDuration: cycleDuration,
                sweepDuration: sweepDuration
            )
        )
    }
}
