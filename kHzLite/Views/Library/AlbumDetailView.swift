import CoreTransferable
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Album detail with a pinned full-bleed artwork hero like the Home slideshow.
struct AlbumDetailView: View {
    let albumID: UInt64

    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var showsCompactTitle = false
    @State private var pullDistance: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var showsDeleteAlbumConfirmation = false
    @State private var showsAnimatedArtworkPicker = false
    @State private var selectedAnimatedArtworkItem: PhotosPickerItem?
    @State private var showsAnimatedArtworkTooLargeAlert = false
    @AppStorage(AppSettingKeys.classicLayout) private var classicLayout = false

    private var album: Album? { library.album(id: albumID) }

    @MainActor
    private var topSafeAreaInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
    }

    var body: some View {
        let topInset = topSafeAreaInset

        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            if let album {
                if classicLayout {
                    classicAlbumContent(album)
                } else {
                    ZStack(alignment: .top) {
                        Theme.background.ignoresSafeArea()

                        // Pinned artwork is strictly clipped to the hero region so it can
                        // never peek out below short albums when the content scrolls up.
                        AlbumDetailArtworkBackground(
                            album: album,
                            topInset: topInset,
                            pullDistance: pullDistance,
                            scrollOffset: scrollOffset,
                            animatedArtworkURL: library.albumAnimatedArtworkURL(for: album.id),
                            animationRevision: library.albumAnimationRevision
                        )
                        .frame(height: 448 + topInset)
                        .frame(maxWidth: .infinity, alignment: .top)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                albumHero(album)
                                    .frame(height: 448 + topInset)

                                VStack(alignment: .leading, spacing: 0) {
                                    PlayShuffleRow(
                                        onPlay: { player.playAll(album.songs) },
                                        onShuffle: { player.playAll(album.songs, shuffled: true) }
                                    )
                                    .padding(.top, 18)

                                    SongList(
                                        songs: album.songs,
                                        showsAppleMusicBadge: false,
                                        showsTrackNumber: true,
                                        playlistID: nil
                                    ) { song in
                                        player.play(song, from: album.songs)
                                    }
                                    .padding(.top, 14)

                                    footer(album)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(alignment: .top) {
                                    Theme.background
                                        .frame(maxWidth: .infinity, minHeight: 2400, maxHeight: 2400, alignment: .top)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .floatingBarInset()
                        .onScrollGeometryChange(for: CGFloat.self) { geometry in
                            geometry.contentOffset.y + geometry.contentInsets.top
                        } action: { _, offset in
                            let collapsed = offset > 250
                            if collapsed != showsCompactTitle {
                                showsCompactTitle = collapsed
                            }
                            let distance = max(0, -offset)
                            if abs(distance - pullDistance) > 0.5 {
                                pullDistance = distance
                            }
                            let scrolled = max(0, offset)
                            if abs(scrolled - scrollOffset) > 0.5 {
                                scrollOffset = scrolled
                            }
                        }

                        albumTopBar(album)
                            .frame(maxWidth: .infinity)
                            .padding(.top, topInset)
                    }
                    .ignoresSafeArea(edges: .top)
                }
            } else {
                MissingContentView(onBack: { router.pop() })
            }
        }
        // Single-album page intentionally has no pull-down/swipe-down back gesture;
        // swipe-right and the back button remain.
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
        .photosPicker(
            isPresented: $showsAnimatedArtworkPicker,
            selection: $selectedAnimatedArtworkItem,
            matching: .videos
        )
        .onChange(of: selectedAnimatedArtworkItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                defer { selectedAnimatedArtworkItem = nil }
                do {
                    guard let picked = try await item.loadTransferable(type: PickedAnimatedArtwork.self) else {
                        return
                    }
                    defer { try? FileManager.default.removeItem(at: picked.url) }
                    if let fileSize = (try? picked.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                       Int64(fileSize) > LibraryStore.maxAnimatedArtworkBytes {
                        showsAnimatedArtworkTooLargeAlert = true
                        return
                    }
                    library.importAlbumAnimatedArtwork(albumID: albumID, from: picked.url)
                } catch {
                    // Ignore cancelled/unreadable picks.
                }
            }
        }
        .alert("Video Too Large", isPresented: $showsAnimatedArtworkTooLargeAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose an animated album artwork video that is 50 MB or smaller.")
        }
        .confirmationDialog(
            "Delete Album?",
            isPresented: $showsDeleteAlbumConfirmation,
            titleVisibility: .visible
        ) {
            if let album {
                Button("Delete Album", role: .destructive) {
                    showsDeleteAlbumConfirmation = false
                    let deleted = library.deleteFolderSongs(album.songs)
                    if !deleted.isEmpty {
                        player.removeDeletedSongs(deleted)
                    }
                    if library.album(id: album.id) == nil {
                        router.pop()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let album {
                Text("This permanently deletes all audio files for \(album.title) from your Stash folder.")
            }
        }
    }

    @ViewBuilder
    private func albumTopBar(_ album: Album) -> some View {
        ScreenTopBar(
            onBack: { router.pop() },
            title: album.title,
            showsCompactTitle: showsCompactTitle
        ) {
            CapsuleActionBar {
                Menu {
                    albumMenu(album)
                } label: {
                    BarIconLabel(systemName: "ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Album options")
            }
        }
    }

    private func classicAlbumContent(_ album: Album) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                classicAlbumHeader(album)

                PlayShuffleRow(
                    onPlay: { player.playAll(album.songs) },
                    onShuffle: { player.playAll(album.songs, shuffled: true) }
                )
                .padding(.top, 18)

                SongList(
                    songs: album.songs,
                    showsAppleMusicBadge: false,
                    showsTrackNumber: true,
                    playlistID: nil
                ) { song in
                    player.play(song, from: album.songs)
                }
                .padding(.top, 14)

                footer(album)
            }
        }
        .scrollIndicators(.hidden)
        .floatingBarInset()
        .safeAreaInset(edge: .top, spacing: 0) {
            albumTopBar(album)
                .frame(maxWidth: .infinity)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            let collapsed = offset > 250
            if collapsed != showsCompactTitle {
                showsCompactTitle = collapsed
            }
        }
    }

    private func classicAlbumHeader(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SquareAlbumArtworkView(
                item: album.artworkItem,
                localArtworkData: album.artworkData,
                localID: album.id,
                localArtworkURL: album.artworkFileURL,
                animatedArtworkURL: library.albumAnimatedArtworkURL(for: album.id),
                animationRevision: library.albumAnimationRevision,
                size: 300,
                cornerRadius: 20
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text(album.title)
                    .font(Theme.font(26, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Button {
                    if let artistID = album.artistID {
                        router.push(.artist(artistID))
                    }
                } label: {
                    Text(album.artistName)
                        .font(Theme.font(20, weight: .regular))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .disabled(album.artistID == nil)

                HStack(spacing: 6) {
                    Text(album.genre.formattedGenreList)
                    if let year = album.year {
                        Text("•")
                        Text(String(year))
                    }
                    if album.isExplicit {
                        Text("•")
                        ExplicitBadge()
                    }
                }
                .font(Theme.font(14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)

                HStack(alignment: .center, spacing: 8) {
                    Text("\(album.songs.count) \(album.songs.count == 1 ? "song" : "songs") • \(album.totalDuration.compactDuration)")
                        .font(Theme.font(14, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)

                    Spacer(minLength: 8)

                    if album.source == .appleMusic {
                        AppleMusicBadge()
                            .badgeShine(cornerRadius: 6, highlight: .black.opacity(0.18))
                    } else {
                        StashFolderBadge(showsAppIcon: false, height: 26)
                            .badgeShine(cornerRadius: 26 * 0.3, highlight: .white.opacity(0.42))
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 22)
            .collapsingLargeTitle(showsCompactTitle)
        }
    }

    /// Scrolling hero overlay: the same bottom fade and caption treatment as the
    /// Home slideshow, leaving the artwork itself pinned behind the ScrollView.
    private func albumHero(_ album: Album) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.40),
                    .init(color: Theme.background.opacity(0.30), location: 0.60),
                    .init(color: Theme.background.opacity(0.84), location: 0.84),
                    .init(color: Theme.background, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 3) {
                Text(album.title)
                    .font(Theme.font(24, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Button {
                    if let artistID = album.artistID {
                        router.push(.artist(artistID))
                    }
                } label: {
                    Text(album.artistName)
                        .font(Theme.font(15, weight: .regular))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .disabled(album.artistID == nil)

                HStack(spacing: 6) {
                    Text(album.genre.formattedGenreList)
                    if let year = album.year {
                        Text("•")
                        Text(String(year))
                    }
                    if album.isExplicit {
                        Text("•")
                        ExplicitBadge()
                    }
                }
                .font(Theme.font(13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 3)

                HStack(alignment: .center, spacing: 8) {
                    Text("\(album.songs.count) \(album.songs.count == 1 ? "song" : "songs") • \(album.totalDuration.compactDuration)")
                        .font(Theme.font(13, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)

                    Spacer(minLength: 8)

                    if album.source == .appleMusic {
                        AppleMusicBadge()
                            .badgeShine(cornerRadius: 6, highlight: .black.opacity(0.18))
                    } else {
                        StashFolderBadge(showsAppIcon: false, height: 26)
                            .badgeShine(cornerRadius: 26 * 0.3, highlight: .white.opacity(0.42))
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.bottom, 14)
            .collapsingLargeTitle(showsCompactTitle)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private func footer(_ album: Album) -> some View {
        let creditLines = albumCreditLines(album)

        return VStack(alignment: .leading, spacing: 12) {
            if !creditLines.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(creditLines) { line in
                        HStack(alignment: .top, spacing: 4) {
                            Text("\(line.role):")
                                .font(Theme.font(13, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            Text(line.value)
                                .font(Theme.font(13, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if album.source == .appleMusic {
                FooterInfoRow(
                    title: "From your Apple Music library",
                    message: "Stash plays Apple Music tracks through the media player, so streaming and downloads stay in sync with your library."
                ) {
                    Image("AppleMusicIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Theme.secondaryText)
                }
            } else {
                FooterInfoRow(
                    title: "From your Stash",
                    message: "This album was imported from your Stash."
                ) {
                    Image("StashOutlineIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 30)
    }

    private func albumCreditLines(_ album: Album) -> [AlbumCreditLine] {
        let credits = album.songs.flatMap(\.credits)
        guard !credits.isEmpty else { return [] }

        var grouped: [String: [String]] = [:]
        for credit in credits {
            var values = grouped[credit.role] ?? []
            if !values.contains(where: { $0.caseInsensitiveCompare(credit.value) == .orderedSame }) {
                values.append(credit.value)
            }
            grouped[credit.role] = values
        }

        let preferredOrder = [
            "Record Label",
            "Recording Studio",
            "Producer",
            "Engineer",
            "Mixed By",
            "Mastered By"
        ]
        let roles = grouped.keys.sorted { lhs, rhs in
            let lhsIndex = preferredOrder.firstIndex(of: lhs) ?? preferredOrder.count
            let rhsIndex = preferredOrder.firstIndex(of: rhs) ?? preferredOrder.count
            if lhsIndex != rhsIndex { return lhsIndex < rhsIndex }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
        return roles.map { role in
            AlbumCreditLine(role: role, value: (grouped[role] ?? []).joined(separator: ", "))
        }
    }

    @ViewBuilder
    private func albumMenu(_ album: Album) -> some View {
        Button {
            player.playAll(album.songs)
        } label: {
            Label("Play Album", systemImage: "play.fill")
        }
        Button {
            player.playAll(album.songs, shuffled: true)
        } label: {
            Label("Shuffle Album", systemImage: "shuffle")
        }
        Button {
            album.songs.forEach { player.addToQueue($0) }
        } label: {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        Divider()
        Button {
            showsAnimatedArtworkPicker = true
        } label: {
            let hasAnimatedArtwork = library.albumAnimatedArtworkURL(for: album.id) != nil
            Label(
                hasAnimatedArtwork ? "Replace Animated Artwork" : "Set Animated Artwork",
                systemImage: hasAnimatedArtwork ? "arrow.triangle.2.circlepath" : "livephoto"
            )
        }
        if library.albumAnimatedArtworkURL(for: album.id) != nil {
            Button {
                library.removeAlbumAnimatedArtwork(albumID: album.id)
            } label: {
                Label("Remove Animated Artwork", systemImage: "trash")
            }
        }
        if let artistID = album.artistID {
            Divider()
            Button {
                router.push(.artist(artistID))
            } label: {
                Label("Go to Artist", systemImage: "music.mic")
            }
        }
        if album.source == .folder {
            Divider()
            Button(role: .destructive) {
                showsDeleteAlbumConfirmation = true
            } label: {
                Label("Delete Album", systemImage: "trash")
            }
        }
    }
}

/// Pinned full-bleed album artwork layer behind the album detail ScrollView.
private struct AlbumDetailArtworkBackground: View {
    let album: Album
    let topInset: CGFloat
    let pullDistance: CGFloat
    let scrollOffset: CGFloat
    let animatedArtworkURL: URL?
    let animationRevision: Int

    private let minimumArtworkScale: CGFloat = 0.90

    /// Pulling down zooms the artwork in to keep its lower edge covered, while
    /// scrolling down the page zooms the pinned artwork out.
    private var artworkScale: CGFloat {
        let height = max(448 + topInset, 1)
        if pullDistance > 0 {
            return 1 + pullDistance / height
        }
        guard scrollOffset > 0 else { return 1 }
        let progress = min(scrollOffset / height, 1)
        return max(minimumArtworkScale, 1 - progress * 0.10)
    }

    private var artworkBlur: CGFloat {
        guard pullDistance == 0, scrollOffset > 0 else { return 0 }
        let height = max(448 + topInset, 1)
        let progress = min(scrollOffset / height, 1)
        let eased = progress * progress * (3 - 2 * progress)
        return eased * 12
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Theme.background
                ZStack {
                    FillArtworkView(
                        item: album.artworkItem,
                        localArtworkData: album.artworkData,
                        localID: album.id,
                        localArtworkURL: album.artworkFileURL
                    )
                    if let animatedArtworkURL {
                        AnimatedArtworkView(url: animatedArtworkURL, revision: animationRevision)
                    }
                }
                .frame(
                    width: proxy.size.width / minimumArtworkScale,
                    height: proxy.size.height / minimumArtworkScale
                )
                .scaleEffect(artworkScale, anchor: .top)
                .blur(radius: artworkBlur, opaque: true)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

/// Receives a selected video as a temporary file URL without loading it into memory.
private struct PickedAnimatedArtwork: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { artwork in
            SentTransferredFile(artwork.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("album-artwork-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedAnimatedArtwork(url: copy)
        }
    }
}

private struct AlbumCreditLine: Identifiable {
    let role: String
    let value: String
    var id: String { role }
}
