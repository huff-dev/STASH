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
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""

    private var sort: PlaylistSort {
        get { PlaylistSort(rawValue: storedSort) ?? .recentlyAdded }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var showSearch = false
    @State private var showsCompactTitle = false
    @State private var searchCollapse: CGFloat = 0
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
        let filtered = trimmedQuery.isEmpty
            ? library.playlists
            : library.playlists.filter { $0.title.localizedCaseInsensitiveContains(trimmedQuery) }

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
                                message: "Create a Stash playlist with the + button, or add playlists in Apple Music.",
                                actionTitle: "Open Apple Music"
                            ) {
                                openMusicApp()
                            }

                            Button {
                                library.loadLibrary()
                            } label: {
                                Text("Refresh Library")
                                    .font(Theme.font(16, weight: .semibold))
                                    .padding(.horizontal, 24)
                                    .frame(height: 42)
                                    .background { Capsule().fill(Color(uiColor: .secondarySystemBackground)) }
                            }
                            .buttonStyle(PressableButtonStyle())
                            .frame(maxWidth: .infinity)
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
        .edgeSwipeToGoBack { router.pop() }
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
    }

    private var header: some View {
        ScreenTopBar(
            onBack: { router.pop() },
            title: "Playlists",
            showsCompactTitle: showsCompactTitle
        ) {
            CapsuleActionBar {
                Button {
                    newPlaylistName = ""
                    showsNewPlaylistAlert = true
                } label: {
                    BarIconLabel(systemName: "plus")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New Playlist")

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
        .frame(maxWidth: .infinity)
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
