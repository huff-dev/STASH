import Combine
import Foundation
import SwiftUI
import UIKit

/// Home tab container with its own navigation path.
struct HomeView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.homePath) {
            HomeContent()
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
    }
}

private struct HomeContent: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var slideshowAlbums: [Album] = []
    @State private var slideshowIndex = 0
    @State private var pullDistance: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var lastSourceSignature = ""

    private var sourceSignature: String {
        "\(library.isAppleMusicSourceEnabled)-\(library.isFolderSourceEnabled)"
    }

    @MainActor
    private var topSafeAreaInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
    }

    private var recentSongs: [Song] {
        library.recentlyAddedSongs
    }

    var body: some View {
        let topInset = topSafeAreaInset

        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            // Only the slideshow artwork stays pinned behind the content. Its header
            // text and bottom fade live inside the ScrollView so they scroll away
            // with the rest of the page while sections cover the image.
            AlbumSlideshowBackground(
                albums: slideshowAlbums,
                index: slideshowIndex,
                isActive: router.selectedTab == .home,
                topInset: topInset,
                pullDistance: pullDistance,
                scrollOffset: scrollOffset
            )
            .frame(height: 448 + topInset)
            .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AlbumSlideshowHeader(
                        albums: slideshowAlbums,
                        index: $slideshowIndex,
                        isActive: router.selectedTab == .home,
                        onOpen: { album in router.push(.album(album.id)) }
                    )
                    .frame(height: 448 + topInset)

                    VStack(alignment: .leading, spacing: 24) {
                        if !library.favoriteSongs.isEmpty {
                            favoritesSection
                        }

                        recentlyAddedSection
                        albumsSection
                        artistsSection
                        if library.songs.isEmpty || !library.playlists.isEmpty {
                            playlistsSection
                        }
                        logoFooter
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 28)
                    .background(alignment: .top) {
                        Theme.background
                            .frame(maxWidth: .infinity, minHeight: 2400, maxHeight: 2400, alignment: .top)
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .floatingBarInset()
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let distance = max(0, -offset)
                if abs(distance - pullDistance) > 0.5 {
                    pullDistance = distance
                }
                let scrolled = max(0, offset)
                if abs(scrolled - scrollOffset) > 0.5 {
                    scrollOffset = scrolled
                }
            }

            // Sticky Home search button stays fixed at the top-right corner while the
            // slideshow and sections scroll/pull underneath.
            VStack {
                HStack(alignment: .center) {
                    Spacer(minLength: 0)

                    CircleIconButton(systemName: "magnifyingglass", accessibilityLabel: "Search") {
                        router.focusSearch()
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, topInset + 8)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            if lastSourceSignature != sourceSignature {
                lastSourceSignature = sourceSignature
                refreshSlideshow()
            } else if library.albums.isEmpty {
                slideshowAlbums = []
                slideshowIndex = 0
            } else if slideshowAlbums.isEmpty {
                refreshSlideshow()
            }
        }
        .onChange(of: library.albums.map(\.id)) { _, _ in
            refreshSlideshow()
        }
        .onChange(of: library.isAppleMusicSourceEnabled) { _, _ in
            lastSourceSignature = sourceSignature
            refreshSlideshow()
        }
        .onChange(of: library.isFolderSourceEnabled) { _, _ in
            lastSourceSignature = sourceSignature
            refreshSlideshow()
        }
        .hideSystemNavigationBar()
    }

    private var logoFooter: some View {
        VStack(spacing: 8) {
            Image("Logo")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 26)
                .foregroundStyle(.primary)
                .accessibilityLabel("Stash")

            Text("Developed by Drag Region.")
                .font(Theme.font(13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }

    /// Rebuilds the slideshow from the currently available albums, picking a fresh
    /// random set whenever the active music sources change.
    private func refreshSlideshow() {
        let availableAlbums = library.albums
        guard !availableAlbums.isEmpty else {
            slideshowAlbums = []
            slideshowIndex = 0
            return
        }

        let picks = Array(availableAlbums.shuffled().prefix(6))
        slideshowAlbums = picks
        slideshowIndex = 0

        let items = picks.map(\.artworkItem)
        let localEntries: [(url: URL, id: UInt64)] = picks.compactMap { album in
            guard let url = album.artworkFileURL else { return nil }
            return (url, album.id)
        }
        Task(priority: .utility) {
            await ArtworkLoader.shared.prewarm(items: items, sizes: [1200])
            await ArtworkLoader.shared.prewarmLocalFiles(localEntries, sizes: [1200])
        }
    }

    // MARK: Sections

    private var favoritesSection: some View {
        let favorites = library.favoriteSongs
        return VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Favorites", actionTitle: "See All") {
                router.push(.favorites)
            }

            SongList(songs: Array(favorites.prefix(5)), showsFavoriteStar: false) { song in
                player.play(song, from: favorites)
            }
        }
    }

    private var recentlyAddedSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Recently Added", actionTitle: "See All") {
                router.push(.songs)
            }

            if recentSongs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { _ in
                        HStack(spacing: 12) {
                            HomeSkeletonBlock(cornerRadius: 8)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 7) {
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 148, height: 13)
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 96, height: 11)
                            }
                            Spacer(minLength: 8)
                        }
                        .frame(height: 56)
                        .padding(.horizontal, Theme.horizontalPadding)
                    }
                }
            } else {
                SongList(songs: Array(recentSongs.prefix(5)), showsFavoriteStar: false) { song in
                    player.play(song, from: recentSongs)
                }
            }
        }
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your Albums", actionTitle: "See All") {
                router.push(.albums)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    if library.albums.isEmpty {
                        ForEach(0..<3, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 9) {
                                HomeSkeletonBlock(cornerRadius: 14)
                                    .frame(width: 150, height: 150)
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 112, height: 14)
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 82, height: 12)
                            }
                            .frame(width: 150, alignment: .leading)
                        }
                    } else {
                        ForEach(library.albums.prefix(12)) { album in
                            Button {
                                router.push(.album(album.id))
                            } label: {
                                AlbumCard(album: album, showsAppleMusicBadge: true)
                                    .frame(width: 150, alignment: .leading)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.horizontalPadding, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        }
    }

    private var artistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your Artists", actionTitle: "See All") {
                router.push(.artists)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    if library.artists.isEmpty {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(spacing: 8) {
                                HomeSkeletonBlock(cornerRadius: 44)
                                    .frame(width: 88, height: 88)
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 66, height: 12)
                            }
                            .frame(width: 96)
                        }
                    } else {
                        ForEach(library.artists.prefix(12)) { artist in
                            Button {
                                router.push(.artist(artist.id))
                            } label: {
                                VStack(spacing: 8) {
                                    AvatarArtwork(
                                        item: artist.artworkItem,
                                        size: 88,
                                        pixelSize: 340,
                                        localArtworkData: artist.artworkData,
                                        localID: artist.id,
                                        localArtworkURL: artist.artworkFileURL
                                    )
                                    Text(artist.name)
                                        .font(Theme.font(14, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .frame(width: 96)
                                }
                            }
                            .buttonStyle(PressableButtonStyle())
                            .accessibilityLabel(artist.name)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.horizontalPadding, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your Playlists", actionTitle: "See All") {
                router.push(.playlists)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    if library.playlists.isEmpty {
                        ForEach(0..<3, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 9) {
                                HomeSkeletonBlock(cornerRadius: 14)
                                    .frame(width: 160, height: 160)
                                HomeSkeletonBlock(cornerRadius: 4)
                                    .frame(width: 116, height: 14)
                            }
                            .frame(width: 160, alignment: .leading)
                        }
                    } else {
                        ForEach(library.playlists.prefix(12)) { playlist in
                            Button {
                                router.push(.playlist(playlist.id))
                            } label: {
                                MediaCard(
                                    artworkItem: playlist.artworkItem,
                                    title: playlist.title,
                                    subtitle: nil,
                                    showsAppleMusicBadge: !playlist.isCustom,
                                    showsStashBadge: playlist.isCustom,
                                    localID: playlist.id,
                                    localArtworkURL: playlist.artworkFileURL
                                )
                                .frame(width: 160, alignment: .leading)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.horizontalPadding, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        }
    }
}

// MARK: - Home skeleton placeholders

/// Neutral placeholder shape shown on Home so empty sections keep the same layout
/// and the user can preview how the populated page will look.
private struct HomeSkeletonBlock: View {
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.09))
    }
}

// MARK: - Home album slideshow

/// Pinned full-bleed album artwork layer. It stays behind the ScrollView so the
/// sections below scroll over and cover the image.
private struct AlbumSlideshowBackground: View {
    @Environment(LibraryStore.self) private var library

    let albums: [Album]
    let index: Int
    let isActive: Bool
    let topInset: CGFloat
    let pullDistance: CGFloat
    let scrollOffset: CGFloat

    private let minimumArtworkScale: CGFloat = 0.90

    private var scrollProgress: CGFloat {
        guard pullDistance == 0, scrollOffset > 0 else { return 0 }
        let height = max(448 + topInset, 1)
        let progress = min(scrollOffset / height, 1)
        return progress * progress * (3 - 2 * progress)
    }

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
        scrollProgress * 12
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Theme.background

                if !albums.isEmpty {
                    ZStack {
                        ForEach(Array(albums.enumerated()), id: \.element.id) { slideIndex, album in
                            if slideIndex == index {
                                ZStack {
                                    FillArtworkView(
                                        item: album.artworkItem,
                                        localArtworkData: album.artworkData,
                                        localID: album.id,
                                        localArtworkURL: album.artworkFileURL
                                    )
                                    if isActive,
                                       let animatedArtworkURL = library.albumAnimatedArtworkURL(for: album.id) {
                                        AnimatedArtworkView(
                                            url: animatedArtworkURL,
                                            revision: library.albumAnimationRevision
                                        )
                                    }
                                }
                                .transition(.opacity)
                            }
                        }
                    }
                    .frame(
                        width: proxy.size.width / minimumArtworkScale,
                        height: proxy.size.height / minimumArtworkScale
                    )
                    .animation(.easeInOut(duration: 0.9), value: index)
                    .scaleEffect(artworkScale, anchor: .top)
                    .blur(radius: artworkBlur, opaque: true)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height + pullDistance, alignment: .top)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

/// Scrolling slideshow overlay: bottom black fade, title/artist/dots, swipe
/// navigation and auto-advance. It scrolls away with the Home content while the
/// artwork layer stays pinned behind the page.
private struct AlbumSlideshowHeader: View {
    let albums: [Album]
    @Binding var index: Int
    let isActive: Bool
    let onOpen: (Album) -> Void

    @State private var lastManualSwipe = Date.distantPast
    private let timer = Timer.publish(every: 4.5, on: .main, in: .common).autoconnect()

    private var currentAlbum: Album? {
        if albums.indices.contains(index) { return albums[index] }
        return albums.first
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if albums.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HomeSkeletonBlock(cornerRadius: 5)
                        .frame(width: 180, height: 22)
                    HomeSkeletonBlock(cornerRadius: 4)
                        .frame(width: 108, height: 13)
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle()
                                .fill(Color.primary.opacity(0.22))
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.bottom, 14)
            } else {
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

                if let album = currentAlbum {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(album.title)
                            .font(Theme.font(24, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(album.artistName)
                            .font(Theme.font(15, weight: .regular))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            ForEach(albums.indices, id: \.self) { dotIndex in
                                Capsule()
                                    .fill(dotIndex == index ? Color.primary : Color.primary.opacity(0.28))
                                    .frame(width: dotIndex == index ? 18 : 6, height: 6)
                                    .animation(.snappy(duration: 0.3), value: index)
                            }
                        }
                        .padding(.top, 9)
                    }
                    .padding(.horizontal, Theme.horizontalPadding)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .contentShape(Rectangle())
        .onTapGesture {
            if let album = currentAlbum {
                onOpen(album)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(currentAlbum.map { "Open album \($0.title) by \($0.artistName)" } ?? "Album slideshow")
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) * 1.1, abs(dx) > 32 else { return }
                    advance(by: dx < 0 ? 1 : -1, manual: true)
                }
        )
        .onReceive(timer) { _ in
            guard isActive, Date().timeIntervalSince(lastManualSwipe) >= 8 else { return }
            advance()
        }
        .onChange(of: albums.map(\.id)) { _, _ in
            if !albums.indices.contains(index) {
                index = 0
            }
        }
    }

    private func advance(by step: Int = 1, manual: Bool = false) {
        guard albums.count > 1 else { return }
        if manual {
            lastManualSwipe = Date()
        }
        let count = albums.count
        withAnimation(.easeInOut(duration: manual ? 0.6 : 0.9)) {
            index = (index + step + count) % count
        }
    }
}
