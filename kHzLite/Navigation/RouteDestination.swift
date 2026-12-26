import SwiftUI

/// Resolves an `AppRoute` to its destination screen.
struct RouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case .albums:
            AlbumsView()
        case .songs:
            SongsView()
        case .artists:
            ArtistsView()
        case .playlists:
            PlaylistsView()
        case .favorites:
            FavoritesView()
        case .wireless:
            WirelessPlaceholderView()
        case .album(let id):
            AlbumDetailView(albumID: id)
        case .artist(let id):
            ArtistDetailView(artistID: id)
        case .playlist(let id):
            PlaylistDetailView(playlistID: id)
        }
    }
}

/// Blank destination opened from the Home wireless icon.
private struct WirelessPlaceholderView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScreenTopBar(
                onBack: { router.pop() },
                title: "",
                showsCompactTitle: false
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
    }
}
