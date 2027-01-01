import SwiftUI
import UIKit

/// Library → Playlists from the user's Apple Music library.
/// Search appears when the user pulls down at the top.
struct PlaylistsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.openURL) private var openURL

    @AppStorage("stash.playlists.sort.v2") private var storedSort = PlaylistSort.recentlyAdded.rawValue
    @State private var searchText = ""
    @State private var sourceFilter: LibrarySourceFilter = .all
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""

    private var sort: PlaylistSort {
        get { PlaylistSort(rawValue: storedSort) ?? .recentlyAdded }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var showSearch = false
    @State private var showsCompactTitle = false
    @State private var searchCollapse: CGFloat = 0
    @State private var isSelecting = false
    @State private var selectedPlaylistIDs: Set<UInt64> = []
    @State private var showsDeleteConfirmation = false
    private let searchFieldHeight: CGFloat = 42
    private let searchCollapseHeight: CGFloat = 56

    enum PlaylistSort: String, CaseIterable, Identifiable {
        case name
        case songCount
        case recentlyAdded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .name: return "Name"
            case .songCount: return "Song Count"
            case .recentlyAdded: return "Recently Added"
            }
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchActive: Bool {
        showSearch || !trimmedQuery.isEmpty
    }

    private var displayedPlaylists: [Playlist] {
        let sourceFiltered = library.playlists.filter { playlist in
            guard let source = sourceFilter.source else { return true }
            if playlist.isCustom {
                return playlist.songs.contains { $0.source == source }
            }
            return source == .appleMusic
        }
        let filtered = trimmedQuery.isEmpty
            ? sourceFiltered
            : sourceFiltered.filter { $0.title.localizedCaseInsensitiveContains(trimmedQuery) }

        switch sort {
        case .name:
            return filtered.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .songCount:
            return filtered.sorted {
                if $0.songs.count == $1.songs.count {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return $0.songs.count > $1.songs.count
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

    private var allPlaylistSongs: [Song] {
        displayedPlaylists.flatMap(\.songs)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Playlists")
                        .collapsingLargeTitle(showsCompactTitle)

                    if isSearchActive {
                        SearchField(text: $searchText, placeholder: "Search Playlists")
                            .padding(.top, 2)
                            .frame(height: searchSlotHeight, alignment: .top)
                            .clipped()
                            .opacity(searchFieldOpacity)
                    }

                    if displayedPlaylists.isEmpty {
                        if trimmedQuery.isEmpty {
                            EmptyStateView(
                                systemName: "music.note.list",
                                title: "No Playlists",
                                message: "Create a Stash playlist with the + button, or add playlists in Apple Music."
                            )
                        } else {
                            EmptyStateView(
                                systemName: "magnifyingglass",
                                title: "No Playlists Found",
                                message: "No playlists in your Apple Music library match \u{201C}\(trimmedQuery)\u{201D}."
                            )
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 22) {
                            ForEach(displayedPlaylists) { playlist in
                                let isSelected = selectedPlaylistIDs.contains(playlist.id)
                                let isSelectable = playlist.isCustom
                                Button {
                                    if isSelecting {
                                        guard isSelectable else { return }
                                        if isSelected {
                                            selectedPlaylistIDs.remove(playlist.id)
                                        } else {
                                            selectedPlaylistIDs.insert(playlist.id)
                                        }
                                    } else {
                                        router.push(.playlist(playlist.id))
                                    }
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
                                        player.playAll(playlist.songs)
                                    } label: {
                                        Label("Play Playlist", systemImage: "play.fill")
                                    }
                                    Button {
                                        player.playAll(playlist.songs, shuffled: true)
                                    } label: {
                                        Label("Shuffle Playlist", systemImage: "shuffle")
                                    }
                                    Divider()
                                    Button {
                                        router.push(.playlist(playlist.id))
                                    } label: {
                                        Label("View Playlist", systemImage: "music.note.list")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.horizontalPadding)
                        .padding(.top, 4)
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
        .alert("New Playlist", isPresented: $showsNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                if let id = library.createCustomPlaylist(named: newPlaylistName) {
                    newPlaylistName = ""
                    router.push(.playlist(id))
                }
            }
            Button("Cancel", role: .cancel) {
                newPlaylistName = ""
            }
        } message: {
            Text("Create a Stash playlist that can mix Apple Music and folder songs.")
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(selectedPlaylistIDs.count == 1 ? "Delete Playlist" : "Delete Playlists", role: .destructive) {
                deleteSelectedPlaylists()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the selected Stash playlists and their covers. Songs stay in your library.")
        }
    }

    private var header: some View {
        ScreenTopBar(
            onBack: { handleBack() },
            title: isSelecting ? "Select Playlists" : "Playlists",
            showsCompactTitle: isSelecting || showsCompactTitle
        ) {
            CapsuleActionBar {
                if isSelecting {
                    Button {
                        showsDeleteConfirmation = true
                    } label: {
                        Text(selectedPlaylistIDs.isEmpty ? "Delete" : "Delete (\(selectedPlaylistIDs.count))")
                            .font(Theme.font(15, weight: .semibold))
                            .foregroundStyle(selectedPlaylistIDs.isEmpty ? Theme.tertiaryText : Color.red)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .contentShape(Rectangle())
                    }
                    .disabled(selectedPlaylistIDs.isEmpty)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete selected playlists")
                } else {
                    Button {
                        newPlaylistName = ""
                        showsNewPlaylistAlert = true
                    } label: {
                        BarIconLabel(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New Playlist")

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
                    .accessibilityLabel("Filter playlists by source")

                    Menu {
                        sortMenu
                    } label: {
                        BarIconLabel(systemName: "line.3.horizontal.decrease")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sort playlists")

                    Menu {
                        optionsMenu
                    } label: {
                        BarIconLabel(systemName: "ellipsis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Playlist options")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .collapsedHeaderBackground(showsCompactTitle)
    }

    private var deleteDialogTitle: String {
        let count = selectedPlaylistIDs.count
        return "Delete \(count) \(count == 1 ? "Playlist" : "Playlists")?"
    }

    private func enterSelectionMode() {
        selectedPlaylistIDs.removeAll()
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = true
        }
    }

    private func exitSelectionMode() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isSelecting = false
            selectedPlaylistIDs.removeAll()
        }
    }

    private func handleBack() {
        if isSelecting {
            exitSelectionMode()
        } else {
            router.pop()
        }
    }

    private func deleteSelectedPlaylists() {
        let ids = selectedPlaylistIDs
        guard !ids.isEmpty else {
            exitSelectionMode()
            return
        }
        for id in ids {
            library.deleteCustomPlaylist(id: id)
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
        ForEach(PlaylistSort.allCases) { option in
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
            newPlaylistName = ""
            showsNewPlaylistAlert = true
        } label: {
            Label("New Playlist", systemImage: "plus")
        }
        Divider()
        Button {
            player.playAll(allPlaylistSongs)
        } label: {
            Label("Play All", systemImage: "play.fill")
        }
        Button {
            player.playAll(allPlaylistSongs, shuffled: true)
        } label: {
            Label("Shuffle All", systemImage: "shuffle")
        }
        if displayedPlaylists.contains(where: { $0.isCustom }) {
            Divider()
            Button {
                enterSelectionMode()
            } label: {
                Label("Select Playlists", systemImage: "checkmark.circle")
            }
        }
        Divider()
        Button {
            library.loadLibrary()
        } label: {
            Label("Refresh Library", systemImage: "arrow.clockwise")
        }
        Button {
            openMusicApp()
        } label: {
            Label("Open Apple Music", systemImage: "music.note")
        }
    }

    private func openMusicApp() {
        if let url = URL(string: "music://") {
            openURL(url)
        }
    }
}
