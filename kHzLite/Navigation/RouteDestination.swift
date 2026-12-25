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
        case .album(let id):
            AlbumDetailView(albumID: id)
        case .artist(let id):
            ArtistDetailView(artistID: id)
        case .playlist(let id):
            PlaylistDetailView(playlistID: id)
        }
    }
}
