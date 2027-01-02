import SwiftUI

/// Library → Songs list built from the user's Apple Music library.
/// The search bar stays hidden until the user pulls down at the top.
struct SongsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @AppStorage("stash.songs.sort.v2") private var storedSort = SongSort.recentlyAdded.rawValue
    @State private var searchText = ""

    private var sort: SongSort {
        get { SongSort(rawValue: storedSort) ?? .recentlyAdded }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var showSearch = false
    @State private var showsCompactTitle = false
    @State private var searchCollapse: CGFloat = 0
    @State private var isSelecting = false
    @State private var selectedSongIDs: Set<UInt64> = []
    @State private var showsDeleteConfirmation = false
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistSelection: [Song] = []
    private let searchFieldHeight: CGFloat = 42
    private let searchCollapseHeight: CGFloat = 54

    enum SongSort: String, CaseIterable, Identifiable {
        case title
        case artist
        case album
        case recentlyAdded
        case duration

        var id: String { rawValue }

        var title: String {
            switch self {
            case .recentlyAdded: return "Recently Added"
            case .title: return "Title"
            case .artist: return "Artist"
            case .album: return "Album"
            case .duration: return "Duration"
            }
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchActive: Bool {
        showSearch || !trimmedQuery.isEmpty
    }

    private var displayedSongs: [Song] {
        let base: [Song]
        if trimmedQuery.isEmpty {
            base = library.songs
        } else {
            base = library.songs.filter {
                $0.title.localizedCaseInsensitiveContains(trimmedQuery)
                    || $0.artistName.localizedCaseInsensitiveContains(trimmedQuery)
                    || $0.albumTitle.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }

        switch sort {
        case .recentlyAdded:
            return base.sorted { lhs, rhs in
                if lhs.dateAdded != rhs.dateAdded {
                    return lhs.dateAdded > rhs.dateAdded
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .title:
            return base.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .artist:
            return base.sorted {
                let first = $0.artistName.localizedCaseInsensitiveCompare($1.artistName)
                if first == .orderedSame {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return first == .orderedAscending
            }
        case .album:
            return base.sorted {
                let first = $0.albumTitle.localizedCaseInsensitiveCompare($1.albumTitle)
                if first == .orderedSame {
                    return $0.trackNumber < $1.trackNumber
                }
                return first == .orderedAscending
            }
        case .duration:
            return base.sorted { $0.duration < $1.duration }
        }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Songs")
                        .collapsingLargeTitle(showsCompactTitle)

                    if isSearchActive {
                        SearchField(text: $searchText, placeholder: "Search Songs")
                            .padding(.top, 2)
                            .frame(height: searchSlotHeight, alignment: .top)
                            .clipped()
                            .opacity(searchFieldOpacity)
                    }

                    PlayShuffleRow(
                        onPlay: { player.playAll(displayedSongs) },
                        onShuffle: { player.playAll(displayedSongs, shuffled: true) }
                    )
                    .padding(.top, 6)
                    .allowsHitTesting(!isSelecting)
                    .opacity(isSelecting ? 0.35 : 1)

                    if displayedSongs.isEmpty {
                        EmptyStateView(
                            systemName: "magnifyingglass",
                            title: "No Songs Found",
                            message: "No songs in your Apple Music library match \u{201C}\(trimmedQuery)\u{201D}."
                        )
                    } else {
                        SongList(
                            songs: displayedSongs,
                            selectionMode: isSelecting ? $selectedSongIDs : nil,
                            onEnterSelection: { song in
                                enterSelectionMode(selecting: song)
                            }
                        ) { song in
                            player.play(song, from: displayedSongs)
                        }
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                    }
                }
                .frame(minHeight: proxy.size.height + (isSearchActive ? searchCollapseHeight + 44 : 0), alignment: .top)
                .offset(y: isSearchActive ? searchCollapse : 0)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .floatingBarInset()
            .safeAreaInset(edge: .top, spacing: 0) {
                header
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                handleScroll(offset)
            }
            }
        }
        .edgeSwipeToGoBack { handleBack() }
        .hideSystemNavigationBar()
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(selectedSongIDs.count == 1 ? "Delete Song" : "Delete Songs", role: .destructive) {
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
            title: isSelecting ? "Select Songs" : "Songs",
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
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
                        sortMenu
                    } label: {
                        BarIconLabel(systemName: "line.3.horizontal.decrease")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sort songs")

                    Menu {
                        optionsMenu
                    } label: {
                        BarIconLabel(systemName: "ellipsis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Song options")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .collapsedHeaderBackground(showsCompactTitle)
    }

    private var selectedSongs: [Song] {
        library.songs.filter { selectedSongIDs.contains($0.id) }
    }

    private var selectedSongsForDeletion: [Song] {
        selectedSongs.filter { $0.source == .folder }
    }

    private var customPlaylists: [Playlist] {
        library.playlists.filter(\.isCustom)
    }

    @ViewBuilder
    private var selectionMenu: some View {
        let selectableSongs = displayedSongs.filter { $0.source == .folder }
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

        let hasSelection = !selectedSongIDs.isEmpty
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
                ForEach(customPlaylists) { playlist in
                    let allAdded = selectedSongs.allSatisfy { song in
                        playlist.songs.contains { $0.id == song.id }
                    }
                    Button {
                        addSelectedSongsToPlaylist(playlist)
                    } label: {
                        Label(playlist.title, systemImage: allAdded ? "checkmark" : "music.note.list")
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
            showsDeleteConfirmation = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
        .disabled(!hasSelection)
    }

    private func addSelectedSongsToPlaylist(_ playlist: Playlist) {
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        library.addSongsToPlaylist(songs, playlistID: playlist.id)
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

    private var deleteDialogTitle: String {
        let count = selectedSongIDs.count
        return "Delete \(count) \(count == 1 ? "Song" : "Songs")?"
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

    private func deleteSelectedSongs() {
        let targets = selectedSongsForDeletion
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

    private var searchSlotHeight: CGFloat {
        max(0, searchCollapseHeight - searchCollapse)
    }

    private var searchFieldOpacity: Double {
        Double(min(searchFieldHeight, searchSlotHeight) / searchFieldHeight)
    }

    private func handleScroll(_ offset: CGFloat) {
        let collapseBase: CGFloat = isSearchActive ? searchCollapseHeight : 0
        let collapsed = offset > collapseBase + 44
        if collapsed != showsCompactTitle {
            showsCompactTitle = collapsed
        }
        if isSearchActive {
            let clamped = min(max(offset, 0), searchCollapseHeight)
            if abs(clamped - searchCollapse) > 0.5 {
                searchCollapse = clamped
            }
        } else if searchCollapse != 0 {
            searchCollapse = 0
        }
        if offset < -26, !showSearch {
            withAnimation(.snappy(duration: 0.28)) {
                showSearch = true
            }
        }
    }

    @ViewBuilder
    private var sortMenu: some View {
        ForEach(SongSort.allCases) { option in
            Button {
                sort = option
            } label: {
                if sort == option {
                    Label(option.title, systemImage: "checkmark")
                } else {
                    Text(option.title)
                }
            }
        }
    }

    @ViewBuilder
    private var optionsMenu: some View {
        Button {
            player.playAll(displayedSongs)
        } label: {
            Label("Play All", systemImage: "play.fill")
        }
        Button {
            player.playAll(displayedSongs, shuffled: true)
        } label: {
            Label("Shuffle All", systemImage: "shuffle")
        }
        if displayedSongs.contains(where: { $0.source == .folder }) {
            Divider()
            Button {
                enterSelectionMode()
            } label: {
                Label("Select Songs", systemImage: "checkmark.circle")
            }
        }
        Divider()
        Button {
            library.loadLibrary()
        } label: {
            Label("Refresh Library", systemImage: "arrow.clockwise")
        }
    }
}
