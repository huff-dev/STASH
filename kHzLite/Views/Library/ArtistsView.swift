import SwiftUI

/// Library → Artists: circular artwork, name and chevron rows with a sort menu.
/// Search is revealed by pulling down at the top of the list.
struct ArtistsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @AppStorage("stash.artists.sort.v2") private var storedSort = ArtistSort.recentlyAdded.rawValue
    @State private var searchText = ""
    @State private var sourceFilter: LibrarySourceFilter = .all

    private var sort: ArtistSort {
        get { ArtistSort(rawValue: storedSort) ?? .recentlyAdded }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var showSearch = false
    @State private var showsCompactTitle = false
    @State private var searchCollapse: CGFloat = 0
    private let searchFieldHeight: CGFloat = 42
    private let searchCollapseHeight: CGFloat = 56

    enum ArtistSort: String, CaseIterable, Identifiable {
        case nameAscending
        case nameDescending
        case songCount
        case recentlyAdded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .nameAscending: return "Name (A–Z)"
            case .nameDescending: return "Name (Z–A)"
            case .songCount: return "Most Songs"
            case .recentlyAdded: return "Recently Added"
            }
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchActive: Bool {
        showSearch || !trimmedQuery.isEmpty
    }

    private var displayedArtists: [Artist] {
        let sourceFiltered = library.artists.filter { artist in
            guard let source = sourceFilter.source else { return true }
            return artist.songs.contains { $0.source == source }
        }
        let filtered = trimmedQuery.isEmpty
            ? sourceFiltered
            : sourceFiltered.filter { $0.name.localizedCaseInsensitiveContains(trimmedQuery) }

        switch sort {
        case .nameAscending:
            return filtered.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .nameDescending:
            return filtered.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending
            }
        case .songCount:
            return filtered.sorted {
                if $0.songs.count == $1.songs.count {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return $0.songs.count > $1.songs.count
            }
        case .recentlyAdded:
            return filtered.sorted { lhs, rhs in
                if lhs.dateAdded != rhs.dateAdded {
                    return lhs.dateAdded > rhs.dateAdded
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    var body: some View {
        let artists = displayedArtists

        ZStack {
            Theme.background.ignoresSafeArea()

            GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Artists")
                        .collapsingLargeTitle(showsCompactTitle)

                    if isSearchActive {
                        SearchField(text: $searchText, placeholder: "Search Artists")
                            .padding(.top, 2)
                            .frame(height: searchSlotHeight, alignment: .top)
                            .clipped()
                            .opacity(searchFieldOpacity)
                    }

                    if artists.isEmpty {
                        EmptyStateView(
                            systemName: "magnifyingglass",
                            title: "No Artists Found",
                            message: trimmedQuery.isEmpty
                                ? "No artists match the selected source filter."
                                : "No artists in your library match \u{201C}\(trimmedQuery)\u{201D}."
                        )
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                                Button {
                                    router.push(.artist(artist.id))
                                } label: {
                                    HStack(spacing: 14) {
                                        AvatarArtwork(
                                            item: artist.artworkItem,
                                            size: 54,
                                            pixelSize: 220,
                                            localArtworkData: artist.artworkData,
                                            localID: artist.id,
                                            localArtworkURL: artist.artworkFileURL
                                        )

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(artist.name)
                                                .font(Theme.font(20, weight: .regular))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                            Text("\(artist.songs.count) \(artist.songs.count == 1 ? "song" : "songs")")
                                                .font(Theme.font(13, weight: .regular))
                                                .foregroundStyle(Theme.secondaryText)
                                                .lineLimit(1)
                                        }
                                        .frame(height: 40, alignment: .leading)

                                        Spacer(minLength: 8)

                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(Theme.tertiaryText)
                                    }
                                    .padding(.vertical, 8)
                                    .frame(height: 70)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TapOnlyButtonStyle())
                                .contextMenu {
                                    Button {
                                        player.playAll(artist.songs)
                                    } label: {
                                        Label("Play Artist", systemImage: "play.fill")
                                    }
                                    Button {
                                        player.playAll(artist.songs, shuffled: true)
                                    } label: {
                                        Label("Shuffle Artist", systemImage: "shuffle")
                                    }
                                    Divider()
                                    Button {
                                        router.push(.artist(artist.id))
                                    } label: {
                                        Label("View Artist", systemImage: "music.mic")
                                    }
                                }

                                if index < artists.count - 1 {
                                    Divider()
                                        .overlay(Theme.separator)
                                        .padding(.leading, 68)
                                }
                            }
                        }
                        .padding(.horizontal, Theme.horizontalPadding)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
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
            title: "Artists",
            showsCompactTitle: showsCompactTitle
        ) {
            HStack(spacing: 10) {
                Menu {
                    LibrarySourceFilterMenu(selection: $sourceFilter)
                } label: {
                    CircleIconLabel(
                        systemName: sourceFilter == .all
                            ? "line.3.horizontal.decrease.circle"
                            : "line.3.horizontal.decrease.circle.fill",
                        isActive: sourceFilter != .all
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter artists by source")

                Menu {
                    sortMenu
                } label: {
                    CircleIconLabel(systemName: "line.3.horizontal.decrease")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sort artists")
            }
        }
        .frame(maxWidth: .infinity)
        .collapsedHeaderBackground(showsCompactTitle)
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
        ForEach(ArtistSort.allCases) { option in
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
}
