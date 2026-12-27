import SwiftUI

/// All songs the user has marked as favorites, stored locally on the device.
struct FavoritesView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var showsCompactTitle = false

    private var favorites: [Song] { library.favoriteSongs }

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

                        SongList(songs: favorites) { song in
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
                ScreenTopBar(
                    onBack: { router.pop() },
                    title: "Favorites",
                    showsCompactTitle: showsCompactTitle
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
        }
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
    }
}
