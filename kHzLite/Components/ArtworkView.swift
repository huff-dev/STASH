import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

// MARK: - Artwork from the Apple Music library

/// Square artwork loaded asynchronously from an `MPMediaItem`'s embedded artwork.
struct ArtworkView: View {
    let item: MPMediaItem?
    var cornerRadius: CGFloat = 12
    var pixelSize: CGFloat = 500
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil

    @State private var image: UIImage?

    init(
        item: MPMediaItem?,
        cornerRadius: CGFloat = 12,
        pixelSize: CGFloat = 500,
        localArtworkData: Data? = nil,
        localID: UInt64 = 0,
        localArtworkURL: URL? = nil
    ) {
        self.item = item
        self.cornerRadius = cornerRadius
        self.pixelSize = pixelSize
        self.localArtworkData = localArtworkData
        self.localID = localID
        self.localArtworkURL = localArtworkURL
        if localArtworkURL != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localFileURL: localArtworkURL,
                id: localID,
                pixelSize: pixelSize
            ))
        } else if localArtworkData != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localData: localArtworkData,
                id: localID,
                pixelSize: pixelSize
            ))
        } else {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize))
        }
    }

    private var taskID: String {
        if let localArtworkURL {
            return "local-file-\(localID)-\(Int(pixelSize.rounded()))-\(localArtworkURL.lastPathComponent)"
        }
        if localArtworkData != nil {
            return "local-\(localID)-\(Int(pixelSize.rounded()))"
        }
        return "\(item?.persistentID ?? 0)-\(Int(pixelSize.rounded()))"
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            }
            .animation(.easeInOut(duration: 0.25), value: image != nil)
            .task(id: taskID) {
                // Immediately switch to the new item's cached artwork (or clear to the
                // placeholder), and ignore stale results from a cancelled old request.
                if localArtworkURL != nil {
                    image = ArtworkLoader.shared.cachedImage(
                        localFileURL: localArtworkURL,
                        id: localID,
                        pixelSize: pixelSize
                    )
                    guard !Task.isCancelled, image == nil else { return }
                    let loaded = await ArtworkLoader.shared.image(
                        localFileURL: localArtworkURL,
                        id: localID,
                        pixelSize: pixelSize
                    )
                    guard !Task.isCancelled else { return }
                    image = loaded
                } else if localArtworkData != nil {
                    image = ArtworkLoader.shared.cachedImage(
                        localData: localArtworkData,
                        id: localID,
                        pixelSize: pixelSize
                    )
                    guard !Task.isCancelled, image == nil else { return }
                    let loaded = await ArtworkLoader.shared.image(
                        localData: localArtworkData,
                        id: localID,
                        pixelSize: pixelSize
                    )
                    guard !Task.isCancelled else { return }
                    image = loaded
                } else {
                    image = ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize)
                    guard !Task.isCancelled, image == nil else { return }
                    let loaded = await ArtworkLoader.shared.image(for: item, pixelSize: pixelSize)
                    guard !Task.isCancelled else { return }
                    image = loaded
                }
            }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "2C2C31"), Color(hex: "17171A")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.32))
        }
    }
}

/// Circular artwork used for artists.
struct AvatarArtwork: View {
    let item: MPMediaItem?
    var size: CGFloat = 56
    var pixelSize: CGFloat = 320
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil

    @State private var image: UIImage?

    init(
        item: MPMediaItem?,
        size: CGFloat = 56,
        pixelSize: CGFloat = 320,
        localArtworkData: Data? = nil,
        localID: UInt64 = 0,
        localArtworkURL: URL? = nil
    ) {
        self.item = item
        self.size = size
        self.pixelSize = pixelSize
        self.localArtworkData = localArtworkData
        self.localID = localID
        self.localArtworkURL = localArtworkURL
        if localArtworkURL != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localFileURL: localArtworkURL,
                id: localID,
                pixelSize: pixelSize
            ))
        } else if localArtworkData != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localData: localArtworkData,
                id: localID,
                pixelSize: pixelSize
            ))
        } else {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize))
        }
    }

    private var taskID: String {
        if let localArtworkURL {
            return "avatar-local-file-\(localID)-\(Int(pixelSize.rounded()))-\(localArtworkURL.lastPathComponent)"
        }
        if localArtworkData != nil {
            return "avatar-local-\(localID)-\(Int(pixelSize.rounded()))"
        }
        return "avatar-\(item?.persistentID ?? 0)-\(Int(pixelSize.rounded()))"
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "2E2E33"), Color(hex: "18181B")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.mic")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        }
        .animation(.easeInOut(duration: 0.25), value: image != nil)
        .task(id: taskID) {
            if localArtworkURL != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: pixelSize
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: pixelSize
                )
                guard !Task.isCancelled else { return }
                image = loaded
            } else if localArtworkData != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: pixelSize
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: pixelSize
                )
                guard !Task.isCancelled else { return }
                image = loaded
            } else {
                image = ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize)
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(for: item, pixelSize: pixelSize)
                guard !Task.isCancelled else { return }
                image = loaded
            }
        }
        .accessibilityHidden(true)
    }
}

/// Neutral music-note tile used when nothing is loaded.
struct ArtworkPlaceholder: View {
    var size: CGFloat = 44
    var cornerRadius: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.10))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
    }
}

/// Artwork scaled to fill an arbitrary frame (used by the Home slideshow).
struct FillArtworkView: View {
    let item: MPMediaItem?
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil

    @State private var image: UIImage?

    init(
        item: MPMediaItem?,
        localArtworkData: Data? = nil,
        localID: UInt64 = 0,
        localArtworkURL: URL? = nil
    ) {
        self.item = item
        self.localArtworkData = localArtworkData
        self.localID = localID
        self.localArtworkURL = localArtworkURL
        if localArtworkURL != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localFileURL: localArtworkURL,
                id: localID,
                pixelSize: 1200
            ))
        } else if localArtworkData != nil {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(
                localData: localArtworkData,
                id: localID,
                pixelSize: 1200
            ))
        } else {
            _image = State(initialValue: ArtworkLoader.shared.cachedImage(for: item, pixelSize: 1200))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "3A474B"), Color(hex: "222829")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .task(id: fillTaskID) {
            if localArtworkURL != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: 1200
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localFileURL: localArtworkURL,
                    id: localID,
                    pixelSize: 1200
                )
                guard !Task.isCancelled else { return }
                image = loaded
            } else if localArtworkData != nil {
                image = ArtworkLoader.shared.cachedImage(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: 1200
                )
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(
                    localData: localArtworkData,
                    id: localID,
                    pixelSize: 1200
                )
                guard !Task.isCancelled else { return }
                image = loaded
            } else {
                image = ArtworkLoader.shared.cachedImage(for: item, pixelSize: 1200)
                guard !Task.isCancelled, image == nil else { return }
                let loaded = await ArtworkLoader.shared.image(for: item, pixelSize: 1200)
                guard !Task.isCancelled else { return }
                image = loaded
            }
        }
        .animation(.easeInOut(duration: 0.35), value: image != nil)
    }

    private var fillTaskID: String {
        if let localArtworkURL {
            return "fill-local-file-\(localID)-\(localArtworkURL.lastPathComponent)"
        }
        if localArtworkData != nil {
            return "fill-local-\(localID)"
        }
        return "fill-\(item?.persistentID ?? 0)"
    }
}

// MARK: - Blurred artwork backdrops

/// A full-bleed, blurred version of an item's artwork.
struct BlurredArtwork: View {
    let item: MPMediaItem?
    var pixelSize: CGFloat = 420
    var blurRadius: CGFloat = 60

    @State private var image: UIImage?

    init(item: MPMediaItem?, pixelSize: CGFloat = 420, blurRadius: CGFloat = 60) {
        self.item = item
        self.pixelSize = pixelSize
        self.blurRadius = blurRadius
        _image = State(initialValue: ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: blurRadius)
                        .scaleEffect(1.18)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .task(id: "\(item?.persistentID ?? 0)-\(Int(pixelSize))") {
            image = ArtworkLoader.shared.cachedImage(for: item, pixelSize: pixelSize)
            guard !Task.isCancelled, image == nil else { return }
            let loaded = await ArtworkLoader.shared.image(for: item, pixelSize: pixelSize)
            guard !Task.isCancelled else { return }
            image = loaded
        }
        .animation(.easeInOut(duration: 0.5), value: image != nil)
    }
}

/// Subtle black background with a soft, blurred artwork glow for library pages.
struct AmbientBackdrop: View {
    let item: MPMediaItem?

    var body: some View {
        ZStack {
            Color.black
            if item != nil {
                BlurredArtwork(item: item, pixelSize: 300, blurRadius: 80)
                    .opacity(0.34)
                LinearGradient(
                    colors: [Color.black.opacity(0.20), Color.black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Darker, saturated blurred-artwork backdrop for the Now Playing sheet.
struct NowPlayingBackdrop: View {
    let item: MPMediaItem?

    var body: some View {
        ZStack {
            Color(hex: "111113")
            if item != nil {
                BlurredArtwork(item: item, pixelSize: 500, blurRadius: 70)
                    .opacity(0.9)
                Color.black.opacity(0.42)
                LinearGradient(
                    colors: [Color.black.opacity(0.12), Color.black.opacity(0.58)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Color(hex: "2B2B30"), Color.black],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Animated album artwork

/// Looping, muted MP4 artwork layer used for user-supplied animated album covers.
struct AnimatedArtworkView: UIViewRepresentable {
    let url: URL
    var revision: Int = 0

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var configuredURL: URL?
        var configuredRevision: Int = -1
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspectFill
        configure(view: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        if context.coordinator.configuredURL != url ||
            context.coordinator.configuredRevision != revision {
            configure(view: uiView, coordinator: context.coordinator)
        }
    }

    static func dismantleUIView(_ uiView: PlayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.player?.replaceCurrentItem(with: nil)
        coordinator.looper?.disableLooping()
        uiView.playerLayer.player = nil
    }

    private func configure(view: PlayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.player?.replaceCurrentItem(with: nil)
        coordinator.looper?.disableLooping()

        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        let looper = AVPlayerLooper(player: queuePlayer, templateItem: item)

        view.playerLayer.player = queuePlayer
        queuePlayer.play()
        coordinator.player = queuePlayer
        coordinator.looper = looper
        coordinator.configuredURL = url
        coordinator.configuredRevision = revision
    }
}

/// Square album artwork with rounded, soft edges. Uses the looping MP4 cover when
/// available and falls back to the static cover while it loads.
struct SquareAlbumArtworkView: View {
    let item: MPMediaItem?
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil
    var animatedArtworkURL: URL? = nil
    var animationRevision: Int = 0
    var size: CGFloat
    var cornerRadius: CGFloat = 20

    var body: some View {
        ZStack {
            FillArtworkView(
                item: item,
                localArtworkData: localArtworkData,
                localID: localID,
                localArtworkURL: localArtworkURL
            )
            if let animatedArtworkURL {
                AnimatedArtworkView(url: animatedArtworkURL, revision: animationRevision)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.42), radius: 20, x: 0, y: 12)
    }
}
