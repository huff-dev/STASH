import SwiftUI

/// Search tab container. Searches the user's Apple Music library (songs, albums,
/// artists and playlists) with no network or demo catalog.
struct SearchView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.searchPath) {
            SearchContent()
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
    }
}

private struct SearchContent: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var query = ""
    @State private var scope: SearchScope = .all
    @State private var showsCompactTitle = false
    @State private var showsSources = false
    @FocusState private var isSearchFocused: Bool

    enum SearchScope: String, CaseIterable, Identifiable {
        case all
        case songs
        case albums
        case artists
        case playlists

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .songs: return "Songs"
            case .albums: return "Albums"
            case .artists: return "Artists"
            case .playlists: return "Playlists"
            }
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top)
    ]

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchedSongs: [Song] { library.searchSongs(trimmedQuery) }
    private var matchedAlbums: [Album] { library.searchAlbums(trimmedQuery) }
    private var matchedArtists: [Artist] { library.searchArtists(trimmedQuery) }
    private var matchedPlaylists: [Playlist] { library.searchPlaylists(trimmedQuery) }

    private var showsSongs: Bool { scope == .all || scope == .songs }
    private var showsAlbums: Bool { scope == .all || scope == .albums }
    private var showsArtists: Bool { scope == .all || scope == .artists }
    private var showsPlaylists: Bool { scope == .all || scope == .playlists }

    private var hasVisibleResults: Bool {
        (showsSongs && !matchedSongs.isEmpty)
            || (showsAlbums && !matchedAlbums.isEmpty)
            || (showsArtists && !matchedArtists.isEmpty)
            || (showsPlaylists && !matchedPlaylists.isEmpty)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Search")
                        .padding(.top, 2)
                        .collapsingLargeTitle(showsCompactTitle)

                    SearchField(
                        text: $query,
                        placeholder: "Artists, Songs, Albums and Playlists",
                        focusBinding: $isSearchFocused
                    )

                    if trimmedQuery.isEmpty {
                        browseContent
                    } else {
                        resultsContent
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .floatingBarInset()
            .safeAreaInset(edge: .top, spacing: 0) {
                LibraryHeaderBar(
                    title: "Search",
                    showsCompactTitle: showsCompactTitle,
                    showsSources: $showsSources
                )
                .frame(maxWidth: .infinity)
                .collapsedHeaderBackground(showsCompactTitle)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let collapsed = offset > 44
                if collapsed != showsCompactTitle {
                    showsCompactTitle = collapsed
                }
            }

            LibrarySourcesMenuOverlay(isPresented: $showsSources)
        }
        .hideSystemNavigationBar()
        .task(id: router.searchFocusRequest) {
            guard router.searchFocusRequest > 0, router.selectedTab == .search else { return }
            // Let the tab transition finish before raising the keyboard.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, router.selectedTab == .search else { return }
            isSearchFocused = true
        }
    }

    // MARK: Empty-query content

    private var browseContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Quick Picks")

            SongList(songs: Array(library.recentlyAddedSongs.prefix(5))) { song in
                player.play(song, from: library.recentlyAddedSongs)
            }
        }
        .padding(.top, 22)
        .padding(.bottom, 28)
    }

    // MARK: Results

    private var resultsContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SearchScope.allCases) { option in
                        FilterChip(title: option.title, isSelected: scope == option) {
                            withAnimation(.snappy(duration: 0.25)) {
                                scope = option
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.vertical, 16)
            }

            if !hasVisibleResults {
                EmptyStateView(
                    systemName: "magnifyingglass",
                    title: "No Results",
                    message: "No matches for \u{201C}\(trimmedQuery)\u{201D} in your Apple Music library. Check the spelling or try a different search."
                )
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    if showsSongs && !matchedSongs.isEmpty {
                        songsSection
                    }
                    if showsAlbums && !matchedAlbums.isEmpty {
                        albumsSection
                    }
                    if showsArtists && !matchedArtists.isEmpty {
                        artistsSection
                    }
                    if showsPlaylists && !matchedPlaylists.isEmpty {
                        playlistsSection
                    }
                }
                .padding(.bottom, 28)
            }
        }
    }

    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Songs")
            SongList(songs: matchedSongs) { song in
                player.play(song, from: matchedSongs)
            }
        }
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Albums")
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(matchedAlbums) { album in
                    Button {
                        router.push(.album(album.id))
                    } label: {
                        MediaCard(
                            artworkItem: album.artworkItem,
                            title: album.title,
                            subtitle: album.artistName,
                            showsAppleMusicBadge: true,
                            source: album.source,
                            localArtworkData: album.artworkData,
                            localID: album.id,
                            localArtworkURL: album.artworkFileURL,
                            isExplicit: album.isExplicit,
                            showsParentalAdvisoryOnArtwork: true
                        )
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
        }
    }

    private var artistsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Artists")
            VStack(spacing: 0) {
                ForEach(Array(matchedArtists.enumerated()), id: \.element.id) { index, artist in
                    Button {
                        router.push(.artist(artist.id))
                    } label: {
                        CatalogRow(
                            artworkItem: artist.artworkItem,
                            title: artist.name,
                            subtitle: "\(artist.songs.count) \(artist.songs.count == 1 ? "song" : "songs")",
                            isCircle: true,
                            localArtworkData: artist.artworkData,
                            localID: artist.id,
                            localArtworkURL: artist.artworkFileURL
                        )
                    }
                    .buttonStyle(TapOnlyButtonStyle())

                    if index < matchedArtists.count - 1 {
                        Divider().overlay(Theme.separator).padding(.leading, 66)
                    }
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Playlists")
            VStack(spacing: 0) {
                ForEach(Array(matchedPlaylists.enumerated()), id: \.element.id) { index, playlist in
                    Button {
                        router.push(.playlist(playlist.id))
                    } label: {
                        CatalogRow(
                            artworkItem: playlist.artworkItem,
                            title: playlist.title,
                            subtitle: "\(playlist.songs.count) \(playlist.songs.count == 1 ? "song" : "songs")",
                            showsAppleMusicBadge: !playlist.isCustom,
                            showsStashBadge: playlist.isCustom,
                            localID: playlist.id,
                            localArtworkURL: playlist.artworkFileURL
                        )
                    }
                    .buttonStyle(TapOnlyButtonStyle())

                    if index < matchedPlaylists.count - 1 {
                        Divider().overlay(Theme.separator).padding(.leading, 66)
                    }
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
        }
    }
}
