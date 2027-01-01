import SwiftUI

/// Library → Albums grid built from the user's Apple Music library.
struct AlbumsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var searchText = ""
    @State private var sourceFilter: LibrarySourceFilter = .all
    @State private var showSearch = false
    @State private var showsCompactTitle = false
    @State private var searchCollapse: CGFloat = 0
    @State private var isSelecting = false
    @State private var selectedAlbumIDs: Set<UInt64> = []
    @State private var showsDeleteConfirmation = false
    private let searchFieldHeight: CGFloat = 42
    private let searchCollapseHeight: CGFloat = 54
    @AppStorage("stash.albums.sort.v2") private var storedSort = AlbumSort.recentlyAdded.rawValue

    private var sort: AlbumSort {
        get { AlbumSort(rawValue: storedSort) ?? .recentlyAdded }
        nonmutating set { storedSort = newValue.rawValue }
    }

    private var isSearchActive: Bool {
        showSearch || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    enum AlbumSort: String, CaseIterable, Identifiable {
        case title
        case artist
        case year
        case recentlyAdded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .title: return "Title"
            case .artist: return "Artist"
            case .year: return "Year"
            case .recentlyAdded: return "Recently Added"
            }
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]

    private var displayedAlbums: [Album] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceFiltered = library.albums.filter { sourceFilter.matches($0.source) }
        let filtered = needle.isEmpty ? sourceFiltered : sourceFiltered.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.artistName.localizedCaseInsensitiveContains(needle)
                || $0.genre.localizedCaseInsensitiveContains(needle)
        }

        switch sort {
        case .title:
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return filtered.sorted {
                let first = $0.artistName.localizedCaseInsensitiveCompare($1.artistName)
                if first == .orderedSame {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return first == .orderedAscending
            }
        case .year:
            return filtered.sorted {
                let lhsYear = $0.year ?? 0
                let rhsYear = $1.year ?? 0
                if lhsYear == rhsYear {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return lhsYear > rhsYear
            }
        case .recentlyAdded:
            return filtered.sorted { lhs, rhs in
                if lhs.dateAdded != rhs.dateAdded {
                    return lhs.dateAdded > rhs.dateAdded
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    /// Songs of the albums currently visible, in grid order. Drives Play and Shuffle.
    private var displayedSongs: [Song] {
        displayedAlbums.flatMap(\.songs)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Albums")
                        .collapsingLargeTitle(showsCompactTitle)

                    if isSearchActive {
                        SearchField(text: $searchText, placeholder: "Search Albums")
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

                    if displayedAlbums.isEmpty {
                        EmptyStateView(
                            systemName: "magnifyingglass",
                            title: "No Albums Found",
                            message: trimmedQuery.isEmpty
                                ? "No albums match the selected source filter."
                                : "No albums in your library match \u{201C}\(trimmedQuery)\u{201D}."
                        )
                    } else {
                        LazyVGrid(columns: columns, spacing: 22) {
                            ForEach(displayedAlbums) { album in
                                let isSelected = selectedAlbumIDs.contains(album.id)
                                let isSelectable = album.source == .folder
                                Button {
                                    if isSelecting {
                                        guard isSelectable else { return }
                                        if isSelected {
                                            selectedAlbumIDs.remove(album.id)
                                        } else {
                                            selectedAlbumIDs.insert(album.id)
                                        }
                                    } else {
                                        router.push(.album(album.id))
                                    }
                                } label: {
                                    AlbumCard(album: album, showsAppleMusicBadge: true)
                                        .overlay(alignment: .topLeading) {
                                            if isSelecting {
                                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                    .font(.system(size: 24, weight: .semibold))
                                                    .foregroundStyle(isSelected ? Theme.accent : Color.white)
                                                    .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)
                                                    .padding(8)
                                            }
                                        }
                                        .opacity(isSelecting && !isSelectable ? 0.45 : 1)
                                }
                                .buttonStyle(PressableButtonStyle())
                                .contextMenu {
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
                                    Divider()
                                    Button {
                                        router.push(.album(album.id))
                                    } label: {
                                        Label("View Album", systemImage: "square.stack")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.horizontalPadding)
                        .padding(.top, 22)
                        .padding(.bottom, 28)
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
            Button(selectedAlbumIDs.count == 1 ? "Delete Album" : "Delete Albums", role: .destructive) {
                deleteSelectedAlbums()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all audio files for the selected albums from your Stash folder.")
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var header: some View {
        ScreenTopBar(
            onBack: { handleBack() },
            title: isSelecting ? "Select Albums" : "Albums",
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
            CapsuleActionBar {
                if isSelecting {
                    Button {
                        showsDeleteConfirmation = true
                    } label: {
                        Text(selectedAlbumIDs.isEmpty ? "Delete" : "Delete (\(selectedAlbumIDs.count))")
                            .font(Theme.font(15, weight: .semibold))
                            .foregroundStyle(selectedAlbumIDs.isEmpty ? Theme.tertiaryText : Color.red)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .contentShape(Rectangle())
                    }
                    .disabled(selectedAlbumIDs.isEmpty)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete selected albums")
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
                    .accessibilityLabel("Filter albums by source")

                    Menu {
                        sortMenu
                    } label: {
                        BarIconLabel(systemName: "line.3.horizontal.decrease")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sort albums")

                    Menu {
                        optionsMenu
                    } label: {
                        BarIconLabel(systemName: "ellipsis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Album options")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .collapsedHeaderBackground(showsCompactTitle)
    }

    private var selectedAlbumsForDeletion: [Album] {
        library.albums.filter { selectedAlbumIDs.contains($0.id) && $0.source == .folder }
    }

    private var deleteDialogTitle: String {
        let count = selectedAlbumIDs.count
        return "Delete \(count) \(count == 1 ? "Album" : "Albums")?"
    }

    private func enterSelectionMode() {
        selectedAlbumIDs.removeAll()
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = true
        }
    }

    private func exitSelectionMode() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = false
            selectedAlbumIDs.removeAll()
        }
    }

    private func handleBack() {
        if isSelecting {
            exitSelectionMode()
        } else {
            router.pop()
        }
    }

    private func deleteSelectedAlbums() {
        let albums = selectedAlbumsForDeletion
        guard !albums.isEmpty else {
            exitSelectionMode()
            return
        }
        let deleted = library.deleteFolderSongs(albums.flatMap(\.songs))
        if !deleted.isEmpty {
            player.removeDeletedSongs(deleted)
        }
        exitSelectionMode()
    }

    /// Pull down at the top to reveal the reference-style search bar; scrolling into
    /// the list hides it again while the query is empty.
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
        ForEach(AlbumSort.allCases) { option in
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
        Divider()
        Button {
            router.push(.songs)
        } label: {
            Label("Show Songs", systemImage: "music.note")
        }
        if displayedAlbums.contains(where: { $0.source == .folder }) {
            Divider()
            Button {
                enterSelectionMode()
            } label: {
                Label("Select Albums", systemImage: "checkmark.circle")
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
