import SwiftUI

/// Album detail from the user's Apple Music library.
struct AlbumDetailView: View {
    let albumID: UInt64

    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var showsCompactTitle = false

    private var album: Album? { library.album(id: albumID) }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if let album {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(album)

                        PlayShuffleRow(
                            onPlay: { player.playAll(album.songs) },
                            onShuffle: { player.playAll(album.songs, shuffled: true) }
                        )
                        .padding(.top, 18)

                        SongList(
                            songs: album.songs,
                            showsAppleMusicBadge: false,
                            showsTrackNumber: true
                        ) { song in
                            player.play(song, from: album.songs)
                        }
                        .padding(.top, 14)

                        footer(album)
                    }
                }
                .scrollIndicators(.hidden)
                .floatingBarInset()
                .safeAreaInset(edge: .top, spacing: 0) {
                    ScreenTopBar(
                        onBack: { router.pop() },
                        title: album.title,
                        showsCompactTitle: showsCompactTitle
                    ) {
                        CapsuleActionBar {
                            Menu {
                                albumMenu(album)
                            } label: {
                                BarIconLabel(systemName: "ellipsis")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Album options")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    // Fully transparent header background on the single album page.
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    let collapsed = offset > 250
                    if collapsed != showsCompactTitle {
                        showsCompactTitle = collapsed
                    }
                }
            } else {
                MissingContentView(onBack: { router.pop() })
            }
        }
        // Single-album page intentionally has no pull-down/swipe-down back gesture;
        // swipe-right and the back button remain.
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
    }

    private func header(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ArtworkView(
                item: album.artworkItem,
                cornerRadius: 16,
                pixelSize: 640,
                localArtworkData: album.artworkData,
                localID: album.id,
                localArtworkURL: album.artworkFileURL
            )
                .frame(width: 236, height: 236)
                .overlay(alignment: .topTrailing) {
                    if album.source == .appleMusic {
                        AppleMusicBadge()
                            .padding(6)
                    } else {
                        StashFolderBadge(showsAppIcon: true)
                            .padding(6)
                    }
                }
                .shadow(color: .black.opacity(0.52), radius: 26, x: 0, y: 14)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text(album.title)
                    .font(Theme.font(26, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Button {
                    if let artistID = album.artistID {
                        router.push(.artist(artistID))
                    }
                } label: {
                    Text(album.artistName)
                        .font(Theme.font(20, weight: .regular))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .disabled(album.artistID == nil)

                HStack(spacing: 6) {
                    Text(album.genre)
                    if let year = album.year {
                        Text("·")
                        Text(String(year))
                    }
                    if album.isExplicit {
                        Text("·")
                        ExplicitBadge()
                    }
                }
                .font(Theme.font(14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)

                Text("\(album.songs.count) \(album.songs.count == 1 ? "song" : "songs") · \(album.totalDuration.compactDuration)")
                    .font(Theme.font(14, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 2)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 22)
            .collapsingLargeTitle(showsCompactTitle)
        }
    }

    private func footer(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if album.source == .appleMusic {
                Label("From your Apple Music library", systemImage: "music.note")
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            } else {
                HStack(spacing: 6) {
                    Image("StashOutlineIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Theme.secondaryText)
                    Text("From your Stash")
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Text(album.source == .appleMusic
                ? "Stash plays Apple Music tracks through the media player, so streaming and downloads stay in sync with your library."
                : "This album was imported from your Stash.")
                .font(Theme.font(13, weight: .regular))
                .foregroundStyle(Theme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 30)
    }

    @ViewBuilder
    private func albumMenu(_ album: Album) -> some View {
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
        Button {
            album.songs.forEach { player.addToQueue($0) }
        } label: {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        if let artistID = album.artistID {
            Divider()
            Button {
                router.push(.artist(artistID))
            } label: {
                Label("Go to Artist", systemImage: "music.mic")
            }
        }
    }
}
