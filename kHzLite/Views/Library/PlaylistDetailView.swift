import PhotosUI
import SwiftUI
import UIKit

/// Playlist detail for both read-only Apple Music playlists and editable Stash playlists.
struct PlaylistDetailView: View {
    let playlistID: UInt64

    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var showsCompactTitle = false
    @State private var pullDistance: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var showsRenameAlert = false
    @State private var renameText = ""
    @State private var showsCoverPicker = false
    @State private var selectedCoverItem: PhotosPickerItem?
    @State private var showsDeletePlaylistConfirmation = false
    @AppStorage(AppSettingKeys.classicLayout) private var classicLayout = false

    private var playlist: Playlist? { library.playlist(id: playlistID) }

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

            if let playlist {
                if classicLayout {
                    classicPlaylistContent(playlist)
                } else {
                    ZStack(alignment: .top) {
                        Theme.background.ignoresSafeArea()

                        PlaylistDetailArtworkBackground(
                            playlist: playlist,
                            topInset: topInset,
                            pullDistance: pullDistance,
                            scrollOffset: scrollOffset
                        )
                        .frame(height: 448 + topInset)
                        .frame(maxWidth: .infinity, alignment: .top)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                playlistHero(playlist)
                                    .frame(height: 448 + topInset)

                                VStack(alignment: .leading, spacing: 0) {
                                    PlayShuffleRow(
                                        onPlay: { player.playAll(playlist.songs) },
                                        onShuffle: { player.playAll(playlist.songs, shuffled: true) }
                                    )
                                    .padding(.top, 18)

                                    if playlist.songs.isEmpty {
                                        EmptyStateView(
                                            systemName: "music.note",
                                            title: "Empty Playlist",
                                            message: "This playlist has no playable songs in your library."
                                        )
                                    } else {
                                        SongList(
                                            songs: playlist.songs,
                                            playlistID: playlist.isCustom ? playlist.id : nil
                                        ) { song in
                                            player.play(song, from: playlist.songs)
                                        }
                                        .padding(.top, 14)

                                        footer(playlist)
                                    }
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

                        playlistTopBar(playlist)
                            .frame(maxWidth: .infinity)
                            .padding(.top, topInset)
                    }
                    .ignoresSafeArea(edges: .top)
                }
            } else {
                MissingContentView(onBack: { router.pop() })
            }
        }
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
        .photosPicker(isPresented: $showsCoverPicker, selection: $selectedCoverItem, matching: .images)
        .onChange(of: selectedCoverItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self) {
                    library.setCustomPlaylistCover(id: playlistID, imageData: data)
                }
                selectedCoverItem = nil
            }
        }
        .alert("Rename Playlist", isPresented: $showsRenameAlert) {
            TextField("Playlist name", text: $renameText)
            Button("Save") {
                library.renameCustomPlaylist(id: playlistID, to: renameText)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete Playlist?",
            isPresented: $showsDeletePlaylistConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                showsDeletePlaylistConfirmation = false
                library.deleteCustomPlaylist(id: playlistID)
                router.pop()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the Stash playlist and its cover. Songs stay in your library.")
        }
    }

    @ViewBuilder
    private func playlistTopBar(_ playlist: Playlist) -> some View {
        ScreenTopBar(
            onBack: { router.pop() },
            title: playlist.title,
            showsCompactTitle: showsCompactTitle
        ) {
            CapsuleActionBar {
                Menu {
                    playlistMenu(playlist)
                } label: {
                    BarIconLabel(systemName: "ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Playlist options")
            }
        }
    }

    private func classicPlaylistContent(_ playlist: Playlist) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                classicPlaylistHeader(playlist)

                PlayShuffleRow(
                    onPlay: { player.playAll(playlist.songs) },
                    onShuffle: { player.playAll(playlist.songs, shuffled: true) }
                )
                .padding(.top, 18)

                if playlist.songs.isEmpty {
                    EmptyStateView(
                        systemName: "music.note",
                        title: "Empty Playlist",
                        message: "This playlist has no playable songs in your library."
                    )
                } else {
                    SongList(
                        songs: playlist.songs,
                        playlistID: playlist.isCustom ? playlist.id : nil
                    ) { song in
                        player.play(song, from: playlist.songs)
                    }
                    .padding(.top, 14)

                    footer(playlist)
                }
            }
        }
        .scrollIndicators(.hidden)
        .floatingBarInset()
        .safeAreaInset(edge: .top, spacing: 0) {
            playlistTopBar(playlist)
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

    private func classicPlaylistHeader(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SquareAlbumArtworkView(
                item: playlist.artworkItem,
                localID: playlist.id,
                localArtworkURL: playlist.artworkFileURL,
                size: 300,
                cornerRadius: 20
            )
            .overlay(alignment: .topTrailing) {
                if playlist.isCustom {
                    StashFolderBadge(showsAppIcon: false, height: 26)
                        .badgeShine(cornerRadius: 26 * 0.3, highlight: .white.opacity(0.42))
                        .padding(8)
                } else {
                    AppleMusicBadge()
                        .badgeShine(cornerRadius: 6, highlight: .black.opacity(0.18))
                        .padding(8)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text(playlist.title)
                    .font(Theme.font(26, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Text(playlist.isCustom ? "Stash playlist" : "Apple Music playlist")
                    .font(Theme.font(15, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)

                HStack(spacing: 6) {
                    Text("\(playlist.songs.count) \(playlist.songs.count == 1 ? "song" : "songs")")
                    Text("•")
                    Text(playlist.totalDuration.compactDuration)
                }
                .font(Theme.font(14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 22)
            .collapsingLargeTitle(showsCompactTitle)
        }
    }

    private func playlistHero(_ playlist: Playlist) -> some View {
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
                Text(playlist.title)
                    .font(Theme.font(24, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Text(playlist.isCustom ? "Stash playlist" : "Apple Music playlist")
                    .font(Theme.font(15, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)

                HStack(alignment: .center, spacing: 8) {
                    Text("\(playlist.songs.count) \(playlist.songs.count == 1 ? "song" : "songs") • \(playlist.totalDuration.compactDuration)")
                        .font(Theme.font(13, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)

                    Spacer(minLength: 8)

                    if playlist.isCustom {
                        StashFolderBadge(showsAppIcon: false, height: 26)
                            .badgeShine(cornerRadius: 26 * 0.3, highlight: .white.opacity(0.42))
                    } else {
                        AppleMusicBadge()
                            .badgeShine(cornerRadius: 6, highlight: .black.opacity(0.18))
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

    private func footer(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if playlist.isCustom {
                HStack(spacing: 6) {
                    Image("StashOutlineIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Theme.secondaryText)
                    Text("Stash playlist")
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Text("You can mix Apple Music songs and songs from your Stash folder in this playlist.")
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("From your Apple Music library", systemImage: "music.note")
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Text("To change this playlist's songs, edit it in Apple Music and refresh Stash.")
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 30)
    }

    @ViewBuilder
    private func playlistMenu(_ playlist: Playlist) -> some View {
        Button {
            player.playAll(playlist.songs)
        } label: {
            Label("Play Playlist", systemImage: "play.fill")
        }
        Button {
            player.playAll(playlist.songs, shuffled: true)
        } label: {
            Label("Shuffle Playlist", systemImage: "shuffle")
        }
        Button {
            playlist.songs.forEach { player.addToQueue($0) }
        } label: {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        if playlist.isCustom {
            Divider()
            Button {
                renameText = playlist.title
                showsRenameAlert = true
            } label: {
                Label("Rename Playlist", systemImage: "pencil")
            }
            Button {
                showsCoverPicker = true
            } label: {
                Label("Edit Cover", systemImage: "photo")
            }
            Divider()
            Button(role: .destructive) {
                showsDeletePlaylistConfirmation = true
            } label: {
                Label("Delete Playlist", systemImage: "trash")
            }
        } else {
            Divider()
            Button {
                library.loadLibrary()
            } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        }
    }
}

/// Pinned full-bleed playlist artwork layer behind the playlist detail ScrollView.
private struct PlaylistDetailArtworkBackground: View {
    let playlist: Playlist
    let topInset: CGFloat
    let pullDistance: CGFloat
    let scrollOffset: CGFloat

    private let minimumArtworkScale: CGFloat = 0.90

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
                FillArtworkView(
                    item: playlist.artworkItem,
                    localID: playlist.id,
                    localArtworkURL: playlist.artworkFileURL
                )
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
