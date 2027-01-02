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
    @State private var isSelecting = false
    @State private var selectedSongIDs: Set<UInt64> = []
    @State private var showsDeleteSongsConfirmation = false
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistSelection: [Song] = []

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
                                    .allowsHitTesting(!isSelecting)
                                    .opacity(isSelecting ? 0.35 : 1)

                                    if playlist.songs.isEmpty {
                                        EmptyStateView(
                                            systemName: "music.note",
                                            title: "Empty Playlist",
                                            message: "This playlist has no playable songs in your library."
                                        )
                                    } else {
                                        SongList(
                                            songs: playlist.songs,
                                            playlistID: playlist.isCustom ? playlist.id : nil,
                                            selectionMode: isSelecting ? $selectedSongIDs : nil,
                                            onEnterSelection: { song in
                                                enterSelectionMode(selecting: song)
                                            }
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
            } else {
                MissingContentView(onBack: { router.pop() })
            }
        }
        .edgeSwipeToGoBack { handleBack() }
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
        .confirmationDialog(
            deleteSongsDialogTitle,
            isPresented: $showsDeleteSongsConfirmation,
            titleVisibility: .visible
        ) {
            Button(selectedFolderSongs.count == 1 ? "Delete Song" : "Delete Songs", role: .destructive) {
                deleteSelectedSongs()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the selected audio files from your Stash folder.")
        }
        .alert("New Playlist", isPresented: $showsNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                let songs = pendingPlaylistSelection
                let name = newPlaylistName
                pendingPlaylistSelection = []
                newPlaylistName = ""
                if let id = library.createCustomPlaylist(named: name) {
                    library.addSongsToPlaylist(songs, playlistID: id)
                    exitSelectionMode()
                }
            }
            Button("Cancel", role: .cancel) {
                pendingPlaylistSelection = []
                newPlaylistName = ""
            }
        } message: {
            Text("Create a Stash playlist with the selected songs.")
        }
    }

    @ViewBuilder
    private func playlistTopBar(_ playlist: Playlist) -> some View {
        ScreenTopBar(
            onBack: { handleBack() },
            title: isSelecting ? "Select Songs" : playlist.title,
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
            CapsuleActionBar {
                if isSelecting {
                    Menu {
                        selectionMenu(playlist)
                    } label: {
                        BarIconLabel(systemName: "ellipsis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Selected song options")
                } else {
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
    }

    private var selectedSongs: [Song] {
        guard let playlist else { return [] }
        return playlist.songs.filter { selectedSongIDs.contains($0.id) }
    }

    private var selectedFolderSongs: [Song] {
        selectedSongs.filter { $0.source == .folder }
    }

    private var customPlaylists: [Playlist] {
        library.playlists.filter(\.isCustom)
    }

    private var deleteSongsDialogTitle: String {
        let count = selectedFolderSongs.count
        return "Delete \(count) \(count == 1 ? "Song" : "Songs")?"
    }

    @ViewBuilder
    private func selectionMenu(_ playlist: Playlist) -> some View {
        let selectableSongs = playlist.songs
        let allSelected = !selectableSongs.isEmpty && selectableSongs.allSatisfy {
            selectedSongIDs.contains($0.id)
        }
        Button {
            if allSelected {
                selectedSongIDs.removeAll()
            } else {
                selectedSongIDs = Set(selectableSongs.map(\.id))
            }
        } label: {
            Label(
                allSelected ? "Deselect All" : "Select All",
                systemImage: allSelected ? "checkmark.circle.fill" : "checkmark.circle"
            )
        }
        .disabled(selectableSongs.isEmpty)

        Divider()

        let hasSelection = !selectedSongs.isEmpty
        Menu {
            Button {
                pendingPlaylistSelection = selectedSongs
                newPlaylistName = ""
                showsNewPlaylistAlert = true
            } label: {
                Label("New Playlist\u{2026}", systemImage: "plus")
            }
            Divider()
            if customPlaylists.isEmpty {
                Text("No Stash Playlists")
            } else {
                ForEach(customPlaylists) { target in
                    let allAdded = selectedSongs.allSatisfy { song in
                        target.songs.contains { $0.id == song.id }
                    }
                    Button {
                        addSelectedSongsToPlaylist(target)
                    } label: {
                        Label(target.title, systemImage: allAdded ? "checkmark" : "music.note.list")
                    }
                    .disabled(allAdded)
                }
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        .disabled(!hasSelection)

        let allFavorites = !selectedSongs.isEmpty && selectedSongs.allSatisfy { library.isFavorite($0) }
        Button {
            if allFavorites {
                removeSelectedSongsFromFavorites()
            } else {
                addSelectedSongsToFavorites()
            }
        } label: {
            Label(
                allFavorites ? "Remove from Favorites" : "Add to Favorites",
                systemImage: allFavorites ? "star.fill" : "star"
            )
        }
        .disabled(!hasSelection)

        if playlist.isCustom {
            Button(role: .destructive) {
                removeSelectedSongsFromPlaylist(playlist)
            } label: {
                Label("Remove from Playlist", systemImage: "minus.circle")
            }
            .disabled(!hasSelection)
        }

        Divider()
        Button(role: .destructive) {
            showsDeleteSongsConfirmation = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
        .disabled(selectedFolderSongs.isEmpty)
    }

    private func enterSelectionMode(selecting song: Song? = nil) {
        if let song {
            selectedSongIDs = [song.id]
        } else {
            selectedSongIDs.removeAll()
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = true
        }
    }

    private func exitSelectionMode() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = false
            selectedSongIDs.removeAll()
        }
    }

    private func handleBack() {
        if isSelecting {
            exitSelectionMode()
        } else {
            router.pop()
        }
    }

    private func addSelectedSongsToPlaylist(_ target: Playlist) {
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        library.addSongsToPlaylist(songs, playlistID: target.id)
        exitSelectionMode()
    }

    private func addSelectedSongsToFavorites() {
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        library.addSongsToFavorites(songs)
        exitSelectionMode()
    }

    private func removeSelectedSongsFromFavorites() {
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        library.removeSongsFromFavorites(songs)
        exitSelectionMode()
    }

    private func removeSelectedSongsFromPlaylist(_ playlist: Playlist) {
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        library.removeSongsFromPlaylist(songs, playlistID: playlist.id)
        exitSelectionMode()
    }

    private func deleteSelectedSongs() {
        let targets = selectedFolderSongs
        guard !targets.isEmpty else {
            exitSelectionMode()
            return
        }
        let deleted = library.deleteFolderSongs(targets)
        if !deleted.isEmpty {
            player.removeDeletedSongs(deleted)
        }
        exitSelectionMode()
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

    private func remoteSource(for playlist: Playlist) -> SongSource? {
        guard let first = playlist.songs.first?.source, first.isRemoteServer else { return nil }
        return playlist.songs.allSatisfy { $0.source == first } ? first : nil
    }

    private func footer(_ playlist: Playlist) -> some View {
        Group {
            if let serverSource = remoteSource(for: playlist) {
                switch serverSource {
                case .navidrome:
                    FooterInfoRow(
                        title: "From your Navidrome server",
                        message: "This playlist streams songs from your Navidrome library."
                    ) {
                        FooterServerIcon(assetName: "NavidromeOutlineIcon", inset: 6)
                    }
                case .jellyfin:
                    FooterInfoRow(
                        title: "From your Jellyfin server",
                        message: "This playlist streams songs from your Jellyfin library."
                    ) {
                        FooterServerIcon(assetName: "JellyfinIcon", inset: 5)
                    }
                default:
                    EmptyView()
                }
            } else if playlist.isCustom {
                FooterInfoRow(
                    title: "Stash playlist",
                    message: "You can mix Apple Music, Stash folder, and server songs in this playlist."
                ) {
                    Image("StashOutlineIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Theme.secondaryText)
                }
            } else {
                FooterInfoRow(
                    title: "From your Apple Music library",
                    message: "To change this playlist's songs, edit it in Apple Music and refresh Stash."
                ) {
                    FooterSymbolIcon(systemName: "music.note")
                }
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
        if !playlist.songs.isEmpty {
            Button {
                enterSelectionMode()
            } label: {
                Label("Select Songs", systemImage: "checkmark.circle")
            }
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
            .frame(width: proxy.size.width, height: proxy.size.height + pullDistance, alignment: .top)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}
