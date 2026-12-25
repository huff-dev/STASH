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

                    if displayedSongs.isEmpty {
                        EmptyStateView(
                            systemName: "magnifyingglass",
                            title: "No Songs Found",
                            message: "No songs in your Apple Music library match \u{201C}\(trimmedQuery)\u{201D}."
                        )
                    } else {
                        SongList(songs: displayedSongs) { song in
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
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
    }

    private var header: some View {
        ScreenTopBar(
            onBack: { router.pop() },
            title: "Songs",
            showsCompactTitle: showsCompactTitle
        ) {
            CapsuleActionBar {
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
        Divider()
        Button {
            library.loadLibrary()
        } label: {
            Label("Refresh Library", systemImage: "arrow.clockwise")
        }
    }
}
