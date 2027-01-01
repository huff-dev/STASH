import SwiftUI

/// Library → Songs list built from the user's Apple Music library.
/// The search bar stays hidden until the user pulls down at the top.
struct SongsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @AppStorage("stash.songs.sort.v2") private var storedSort = SongSort.recentlyAdded.rawValue
    @State private var searchText = ""
    @State private var sourceFilter: LibrarySourceFilter = .all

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
        let sourceFiltered = library.songs.filter { sourceFilter.matches($0.source) }
        let base: [Song]
        if trimmedQuery.isEmpty {
            base = sourceFiltered
        } else {
            base = sourceFiltered.filter {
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
                            message: trimmedQuery.isEmpty
                                ? "No songs match the selected source filter."
                                : "No songs in your library match \u{201C}\(trimmedQuery)\u{201D}."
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
    }

    private var header: some View {
        ScreenTopBar(
            onBack: { handleBack() },
            title: isSelecting ? "Select Songs" : "Songs",
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
            CapsuleActionBar {
                if isSelecting {
                    Button {
                        showsDeleteConfirmation = true
                    } label: {
                        Text(selectedSongIDs.isEmpty ? "Delete" : "Delete (\(selectedSongIDs.count))")
                            .font(Theme.font(15, weight: .semibold))
                            .foregroundStyle(selectedSongIDs.isEmpty ? Theme.tertiaryText : Color.red)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .contentShape(Rectangle())
                    }
                    .disabled(selectedSongIDs.isEmpty)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete selected songs")
                } else {
                    Menu {
                        LibrarySourceFilterMenu(selection: $sourceFilter)
                    } label: {
                        BarIconLabel(
                            systemName: sourceFilter == .all
                                ? "line.3.horizontal.decrease.circle"
                                : "line.3.horizontal.decrease.circle.fill",
                            isActive: sourceFilter != .all
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Filter songs by source")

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

    private var selectedSongsForDeletion: [Song] {
        library.songs.filter { selectedSongIDs.contains($0.id) && $0.source == .folder }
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
