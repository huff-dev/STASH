import SwiftUI

/// All songs the user has marked as favorites, stored locally on the device.
struct FavoritesView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var showsCompactTitle = false
    @State private var isSelecting = false
    @State private var selectedSongIDs: Set<UInt64> = []
    @State private var showsDeleteSongsConfirmation = false
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistSelection: [Song] = []

    private var favorites: [Song] { library.favoriteSongs }

    private var selectedSongs: [Song] {
        favorites.filter { selectedSongIDs.contains($0.id) }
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

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Favorites")
                        .collapsingLargeTitle(showsCompactTitle)

                    if favorites.isEmpty {
                        EmptyStateView(
                            systemName: "star",
                            title: "No Favorites Yet",
                            message: "Tap the star on any song to add it to your favorites."
                        )
                        .padding(.top, 8)
                    } else {
                        PlayShuffleRow(
                            onPlay: { player.playAll(favorites) },
                            onShuffle: { player.playAll(favorites, shuffled: true) }
                        )
                        .padding(.top, 6)
                        .allowsHitTesting(!isSelecting)
                        .opacity(isSelecting ? 0.35 : 1)

                        SongList(
                            songs: favorites,
                            selectionMode: isSelecting ? $selectedSongIDs : nil,
                            onEnterSelection: { song in
                                enterSelectionMode(selecting: song)
                            }
                        ) { song in
                            player.play(song, from: favorites)
                        }
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .floatingBarInset()
            .safeAreaInset(edge: .top, spacing: 0) {
                header
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let collapsed = offset > 44
                if collapsed != showsCompactTitle {
                    showsCompactTitle = collapsed
                }
            }
        }
        .edgeSwipeToGoBack { handleBack() }
        .hideSystemNavigationBar()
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

    private var header: some View {
        ScreenTopBar(
            onBack: { handleBack() },
            title: isSelecting ? "Select Songs" : "Favorites",
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
            if isSelecting || !favorites.isEmpty {
                CapsuleActionBar {
                    if isSelecting {
                        Menu {
                            selectionMenu
                        } label: {
                            BarIconLabel(systemName: "ellipsis")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Selected song options")
                    } else {
                        Menu {
                            Button {
                                enterSelectionMode()
                            } label: {
                                Label("Select Songs", systemImage: "checkmark.circle")
                            }
                        } label: {
                            BarIconLabel(systemName: "ellipsis")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Favorites options")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .collapsedHeaderBackground(showsCompactTitle)
    }

    @ViewBuilder
    private var selectionMenu: some View {
        let selectableSongs = favorites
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
}
