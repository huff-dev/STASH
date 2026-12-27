import SwiftUI

/// Artist detail: circular artwork, Play/Shuffle, top songs and albums from the library.
struct ArtistDetailView: View {
    let artistID: UInt64

    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var showsCompactTitle = false

    private var artist: Artist? { library.artist(id: artistID) }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if let artist {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(artist)

                        PlayShuffleRow(
                            onPlay: { player.playAll(artist.songs) },
                            onShuffle: { player.playAll(artist.songs, shuffled: true) }
                        )
                        .padding(.top, 20)

                        if !artist.songs.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader(title: "Top Songs")
                                    .padding(.top, 26)

                                SongList(songs: Array(artist.topSongs.prefix(5))) { song in
                                    player.play(song, from: artist.songs)
                                }
                            }
                        }

                        if !artist.albums.isEmpty {
                            albumsSection(artist)
                        }

                        footer(artist)
                    }
                }
                .scrollIndicators(.hidden)
                .floatingBarInset()
                .safeAreaInset(edge: .top, spacing: 0) {
                    ScreenTopBar(
                        onBack: { router.pop() },
                        title: artist.name,
                        showsCompactTitle: showsCompactTitle
                    ) {
                        CapsuleActionBar {
                            Menu {
                                artistMenu(artist)
                            } label: {
                                BarIconLabel(systemName: "ellipsis")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Artist options")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .collapsedHeaderBackground(showsCompactTitle)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    let collapsed = offset > 150
                    if collapsed != showsCompactTitle {
                        showsCompactTitle = collapsed
                    }
                }
            } else {
                MissingContentView(onBack: { router.pop() })
            }
        }
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
    }

    private func header(_ artist: Artist) -> some View {
        VStack(spacing: 12) {
            AvatarArtwork(
                item: artist.artworkItem,
                size: 156,
                pixelSize: 520,
                localArtworkData: artist.artworkData,
                localID: artist.id,
                localArtworkURL: artist.artworkFileURL
            )
            .overlay {
                Circle()
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1.5)
            }
            .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 8)
            .frame(height: 188)

            VStack(spacing: 12) {
                Text(artist.name)
                    .font(Theme.font(28, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)

                Text("\(artist.songs.count) \(artist.songs.count == 1 ? "song" : "songs") · \(artist.albums.count) \(artist.albums.count == 1 ? "album" : "albums")")
                    .font(Theme.font(14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            .collapsingLargeTitle(showsCompactTitle)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 4)
    }

    private func albumsSection(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Albums")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(artist.albums) { album in
                        Button {
                            router.push(.album(album.id))
                        } label: {
                            AlbumCard(album: album, showsAppleMusicBadge: true)
                                .frame(width: 160, alignment: .leading)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
            }
        }
        .padding(.top, 26)
    }

    private func footer(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("From your library", systemImage: "music.note")
                .font(Theme.font(13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            Text("Stats and top songs are calculated from the tracks in your own library.")
                .font(Theme.font(13, weight: .regular))
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 26)
        .padding(.bottom, 32)
    }

    @ViewBuilder
    private func artistMenu(_ artist: Artist) -> some View {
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
        Button {
            artist.topSongs.prefix(5).forEach { player.addToQueue($0) }
        } label: {
            Label("Add Top Songs to Queue", systemImage: "text.badge.plus")
        }
        Divider()
        Button {
            router.push(.albums)
        } label: {
            Label("Browse Albums", systemImage: "square.stack")
        }
    }
}
