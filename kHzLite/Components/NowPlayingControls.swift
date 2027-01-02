import AVFoundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit

// MARK: - Full-bleed artwork backdrop

/// Full-screen artwork backdrop used by Now Playing: artwork fills the top portion of
/// the screen, fading into the dark slate lower area from the reference layout.
struct FullBleedArtworkBackground: View {
    let item: MPMediaItem?
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil
    var animatedArtworkURL: URL? = nil
    var animationRevision: Int = 0
    var showsLyrics: Bool = false

    @State private var image: UIImage?
    @EnvironmentObject private var dragState: NowPlayingDragState
    private let lowerColor = Color.black

    private static let fallbackSizes: [CGFloat] = [1600, 1200, 640, 600, 420, 110]

    init(
        item: MPMediaItem?,
        localArtworkData: Data? = nil,
        localID: UInt64 = 0,
        localArtworkURL: URL? = nil,
        animatedArtworkURL: URL? = nil,
        animationRevision: Int = 0,
        showsLyrics: Bool = false
    ) {
        self.item = item
        self.localArtworkData = localArtworkData
        self.localID = localID
        self.localArtworkURL = localArtworkURL
        self.animatedArtworkURL = animatedArtworkURL
        self.animationRevision = animationRevision
        self.showsLyrics = showsLyrics
        if localArtworkURL != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localFileURL: localArtworkURL,
                id: localID,
                pixelSize: 2200
            ))
        } else if localArtworkData != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localData: localArtworkData,
                id: localID,
                pixelSize: 2200
            ))
        } else {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                for: item,
                pixelSize: 2200,
                fallbackSizes: Self.fallbackSizes
            ))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let artworkHeight = showsLyrics ? height : height * 0.74

            ZStack(alignment: .top) {
                lowerColor

                Group {
                    if let animatedArtworkURL {
                        ParallaxArtworkVideo(
                            url: animatedArtworkURL,
                            revision: animationRevision,
                            width: width,
                            artworkHeight: artworkHeight,
                            pullProgress: dragState.pullProgress
                        )
                    } else if let image {
                        ParallaxArtworkImage(
                            image: image,
                            width: width,
                            artworkHeight: artworkHeight,
                            pullProgress: dragState.pullProgress
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "3A474B"), Color(hex: "222829")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(width: width, height: artworkHeight)
                    }
                }
                .frame(width: width, height: artworkHeight, alignment: .top)
                .saturation(showsLyrics ? 0 : 1)
                .blur(radius: showsLyrics ? 18 : 0, opaque: true)
                .animation(.easeInOut(duration: 0.32), value: showsLyrics)

                if showsLyrics {
                    // Full-screen, colorless Liquid Glass over the blurred artwork.
                    Rectangle()
                        .fill(Color.clear)
                        .frame(width: width, height: height)
                        .glassEffect(.clear, in: Rectangle())
                        .allowsHitTesting(false)
                        .transition(.opacity)

                    // Gentle fade only beneath the lyrics so the title/controls stay legible.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.58),
                            .init(color: lowerColor.opacity(0.30), location: 0.72),
                            .init(color: lowerColor.opacity(0.56), location: 0.88),
                            .init(color: lowerColor.opacity(0.72), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                    .allowsHitTesting(false)
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.26),
                            .init(color: lowerColor.opacity(0.46), location: 0.44),
                            .init(color: lowerColor.opacity(0.90), location: 0.59),
                            .init(color: lowerColor.opacity(0.99), location: 0.68),
                            .init(color: lowerColor, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                }
            }
            .frame(width: width, height: height)
            .animation(.easeInOut(duration: 0.32), value: showsLyrics)
        }
        .ignoresSafeArea()
        .task(id: fullBleedTaskID) {
            if localArtworkURL != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: 2200
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: 2200
                )
                guard !Task.isCancelled else { return }
                if let loaded {
                    image = loaded
                }
                return
            }
            if localArtworkData != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: 2200
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: 2200
                )
                guard !Task.isCancelled else { return }
                if let loaded {
                    image = loaded
                }
                return
            }

            if let exact = ArtworkLoader.shared.cachedImage(for: item, pixelSize: 2200) {
                image = exact
                return
            }
            if image == nil {
                image = ArtworkLoader.shared.cachedImage(
                    for: item,
                    pixelSize: 2200,
                    fallbackSizes: Self.fallbackSizes
                )
            }
            guard !Task.isCancelled else { return }
            let loaded = await ArtworkLoader.shared.image(for: item, pixelSize: 2200)
            guard !Task.isCancelled else { return }
            if let loaded {
                image = loaded
            }
        }
        .animation(.easeInOut(duration: 0.2), value: image != nil)
    }

    private var fullBleedTaskID: String {
        if let localArtworkURL {
            return "fullbleed-local-file-\(localID)-\(localArtworkURL.lastPathComponent)"
        }
        if localArtworkData != nil {
            return "fullbleed-local-\(localID)"
        }
        return "fullbleed-\(item?.persistentID ?? 0)"
    }
}

/// The backdrop artwork alone observes device motion so only this layer re-renders
/// while tilting the phone. The extra overscan keeps edges covered during movement
/// without changing the full-bleed artwork's layout frame.
private struct ParallaxArtworkVideo: View {
    let url: URL
    let revision: Int
    let width: CGFloat
    let artworkHeight: CGFloat
    let pullProgress: CGFloat

    @EnvironmentObject private var motion: MotionParallaxController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parallax = reduceMotion ? CGPoint.zero : motion.offset
        let minimumZoom: CGFloat = 0.90
        let overscan: CGFloat = 1.0 / minimumZoom
        let pullZoom = max(minimumZoom, 1 - min(max(pullProgress, 0), 1) * 0.10)

        AnimatedArtworkView(url: url, revision: revision)
            .frame(width: width * overscan, height: artworkHeight * overscan)
            .scaleEffect(pullZoom, anchor: .center)
            .offset(x: parallax.x * 10, y: parallax.y * 8)
            .frame(width: width, height: artworkHeight)
            .clipped()
    }
}

private struct ParallaxArtworkImage: View {
    let image: UIImage
    let width: CGFloat
    let artworkHeight: CGFloat
    let pullProgress: CGFloat

    @EnvironmentObject private var motion: MotionParallaxController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parallax = reduceMotion ? CGPoint.zero : motion.offset
        let minimumZoom: CGFloat = 0.90
        let overscan: CGFloat = 1.0 / minimumZoom
        let pullZoom = max(minimumZoom, 1 - min(max(pullProgress, 0), 1) * 0.10)

        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: width * overscan, height: artworkHeight * overscan)
            .scaleEffect(pullZoom, anchor: .center)
            .offset(x: parallax.x * 10, y: parallax.y * 8)
            .frame(width: width, height: artworkHeight)
            .clipped()
    }
}

// MARK: - Lossless indicator

struct LosslessBadge: View {
    var body: some View {
        Image("LosslessLogo")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: 15)
            .foregroundStyle(Color.white.opacity(0.92))
            .shadow(color: .black.opacity(0.35), radius: 1.5, x: 0, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lossless")
    }
}

// MARK: - Audio progress track

/// Minimal scrubber matching the volume bar: thick rounded translucent track with a
/// light filled portion and no knob, while still supporting drag scrubbing.
struct AudioProgressSlider: View {
    let progress: Double
    let onScrub: (Double) -> Void
    let onEditingChanged: (Bool) -> Void

    @State private var isDragging = false
    @State private var dragStartProgress: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let clamped = min(max(progress, 0), 1)
            let barHeight: CGFloat = 7

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: barHeight)

                if clamped > 0.001 {
                    Capsule()
                        .fill(Color.white.opacity(0.68))
                        .frame(width: max(barHeight, width * clamped), height: barHeight)
                        .animation(
                            .interactiveSpring(response: 0.22, dampingFraction: 0.88, blendDuration: 0.1),
                            value: clamped
                        )
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                // Like Apple Music, dragging is relative to the thumb's current
                // position: touching elsewhere on the bar never jumps the scrubber.
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartProgress = clamped
                            onEditingChanged(true)
                        }
                        let delta = Double(value.translation.width / width)
                        let target = min(max(dragStartProgress + delta, 0), 1)
                        onScrub(target)
                    }
                    .onEnded { value in
                        let delta = Double(value.translation.width / width)
                        let target = min(max(dragStartProgress + delta, 0), 1)
                        onScrub(target)
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 22)
        .padding(.vertical, 3)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int((min(max(progress, 0), 1) * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onScrub(min(progress + 0.05, 1))
            case .decrement:
                onScrub(max(progress - 0.05, 0))
            @unknown default:
                break
            }
        }
    }
}

// MARK: - System volume bar

/// Mirrors and controls the real system output volume. A non-interactive MPVolumeView
/// lives behind the custom bar so the app can drive the actual system volume through
/// its internal slider, without ever showing the native slider/thumb shape. The custom
/// bar follows the slider value via KVO plus a lightweight poll while Now Playing is
/// open.
@Observable
final class SystemVolumeController {
    static let shared = SystemVolumeController()

    var value: Double

    @ObservationIgnored private weak var volumeView: MPVolumeView?
    @ObservationIgnored private weak var slider: UISlider?
    @ObservationIgnored private var volumeObservation: NSKeyValueObservation?
    @ObservationIgnored private var sliderObservation: NSKeyValueObservation?
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var pendingValue: Double?
    @ObservationIgnored private var installRetries = 0

    private init() {
        value = Double(AVAudioSession.sharedInstance().outputVolume)
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let newValue = change.newValue else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if let slider = self.slider {
                    self.value = Double(slider.value)
                } else {
                    self.value = Double(newValue)
                }
            }
        }
    }

    /// Adds a hidden MPVolumeView directly to the app window once at launch. Having it
    /// in the window suppresses the system volume HUD while our custom volume bar
    /// changes the system volume, and keeps the control ready before Now Playing opens.
    @MainActor
    func installHiddenVolumeView() {
        guard volumeView == nil else { return }
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first
        guard let window else {
            guard installRetries < 10 else { return }
            installRetries += 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 200_000_000)
                self?.installHiddenVolumeView()
            }
            return
        }

        installRetries = 0
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 100, height: 100))
        view.showsRouteButton = false
        view.showsVolumeSlider = true
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        view.alpha = 0.0001
        window.addSubview(view)
        attach(view)
    }

    /// Removes the hidden volume view so the system volume HUD returns while
    /// Now Playing is closed.
    @MainActor
    func uninstallHiddenVolumeView() {
        pollTimer?.invalidate()
        pollTimer = nil
        sliderObservation = nil
        pendingValue = nil
        volumeView?.removeFromSuperview()
        volumeView = nil
        slider = nil
        installRetries = 0
    }

    func attach(_ view: MPVolumeView) {
        if volumeView === view {
            connectSlider()
            return
        }
        volumeView = view
        slider = nil
        pendingValue = nil
        connectSlider()
        // Polling is started only while the Now Playing volume bar is visible.
        for delay in [0.05, 0.2, 0.5, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.connectSlider()
            }
        }
    }

    func detach(_ view: MPVolumeView) {
        guard volumeView === view else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        volumeView = nil
        slider = nil
        sliderObservation = nil
        pendingValue = nil
    }

    func startPolling() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.connectSlider()
            if let slider = self.slider, self.pendingValue == nil {
                let current = Double(slider.value)
                if abs(current - self.value) > 0.001 {
                    self.value = current
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func connectSlider() {
        guard let volumeView else { return }
        if slider == nil {
            guard let found = volumeView.firstSlider() else { return }
            slider = found
            value = Double(found.value)
            sliderObservation = found.observe(\.value, options: [.new]) { [weak self] _, change in
                guard let newValue = change.newValue else { return }
                DispatchQueue.main.async {
                    guard let self, self.pendingValue == nil else { return }
                    self.value = Double(newValue)
                }
            }
        }
        if let pending = pendingValue, let slider {
            pendingValue = nil
            apply(pending, to: slider)
        }
    }

    /// Applies a volume change immediately (called continuously while dragging).
    func setValue(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 1)
        value = clamped
        if slider == nil {
            connectSlider()
        }
        guard let slider else {
            pendingValue = clamped
            return
        }
        apply(clamped, to: slider)
    }

    func endInteraction() {
        pendingValue = nil
        if let slider {
            value = Double(slider.value)
        }
    }

    private func apply(_ clamped: Double, to slider: UISlider) {
        slider.setValue(Float(clamped), animated: false)
        slider.sendActions(for: .valueChanged)
        slider.sendActions(for: .touchUpInside)
    }
}

private extension UIView {
    func firstSlider() -> UISlider? {
        if let slider = self as? UISlider { return slider }
        for subview in subviews {
            if let slider = subview.firstSlider() { return slider }
        }
        return nil
    }
}

/// Reference-style volume bar: thick rounded track, light filled portion, no thumb.
/// Styled identically to the audio progress track.
struct ReferenceVolumeBar: View {
    @State private var controller = SystemVolumeController.shared
    @State private var isDragging = false
    @State private var dragStartValue: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let clamped = min(max(controller.value, 0), 1)
            let barHeight: CGFloat = 7

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: barHeight)

                if clamped > 0.001 {
                    Capsule()
                        .fill(Color.white.opacity(0.68))
                        .frame(width: max(barHeight, width * clamped), height: barHeight)
                        .animation(
                            .interactiveSpring(response: 0.22, dampingFraction: 0.88, blendDuration: 0.1),
                            value: clamped
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                // Relative dragging like Apple Music: touching elsewhere on the
                // volume track never jumps the level until you move.
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartValue = clamped
                        }
                        let delta = Double(value.translation.width / width)
                        let target = min(max(dragStartValue + delta, 0), 1)
                        controller.setValue(target)
                    }
                    .onEnded { value in
                        let delta = Double(value.translation.width / width)
                        let target = min(max(dragStartValue + delta, 0), 1)
                        controller.setValue(target)
                        isDragging = false
                        controller.endInteraction()
                    }
            )
        }
        .frame(height: 28)
        .onAppear {
            controller.startPolling()
        }
        .onDisappear {
            controller.stopPolling()
        }
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((min(max(controller.value, 0), 1) * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                controller.setValue(controller.value + 0.05)
            case .decrement:
                controller.setValue(controller.value - 0.05)
            @unknown default:
                break
            }
        }
    }
}
