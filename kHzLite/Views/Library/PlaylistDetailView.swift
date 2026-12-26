import PhotosUI
import SwiftUI

/// Playlist detail for both read-only Apple Music playlists and editable Stash playlists.
struct PlaylistDetailView: View {
    let playlistID: UInt64

    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    @State private var showsCompactTitle = false
    @State private var showsRenameAlert = false
    @State private var renameText = ""
    @State private var showsCoverPicker = false
    @State private var selectedCoverItem: PhotosPickerItem?
    @State private var showsDeletePlaylistConfirmation = false

    private var playlist: Playlist? { library.playlist(id: playlistID) }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if let playlist {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(playlist)

                        PlayShuffleRow(
                            onPlay: { player.playAll(playlist.songs) },
                            onShuffle: { player.playAll(playlist.songs, shuffled: true) }
                        )
                        .padding(.top, 18)

                        if playlist.songs.isEmpty {
                            EmptyStateView(
                                systemName: "music.note",
                                title: "Empty Playlist",
                                message: "This playlist has no playable songs in your library."
                            )
                        } else {
                            SongList(
                                songs: playlist.songs,
                                playlistID: playlist.isCustom ? playlist.id : nil
                            ) { song in
                                player.play(song, from: playlist.songs)
                            }
                            .padding(.top, 14)

                            footer(playlist)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .floatingBarInset()
                .safeAreaInset(edge: .top, spacing: 0) {
                    ScreenTopBar(
                        onBack: { router.pop() },
                        title: playlist.title,
                        showsCompactTitle: showsCompactTitle
                    ) {
                        CapsuleActionBar {
                            Menu {
                                playlistMenu(playlist)
                            } label: {
                                BarIconLabel(systemName: "ellipsis")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Playlist options")
                        }
                    }
                    .frame(maxWidth: .infinity)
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
        .edgeSwipeToGoBack { router.pop() }
        .hideSystemNavigationBar()
        .photosPicker(isPresented: $showsCoverPicker, selection: $selectedCoverItem, matching: .images)
        .onChange(of: selectedCoverItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self) {
                    library.setCustomPlaylistCover(id: playlistID, imageData: data)
                }
                selectedCoverItem = nil
            }
        }
        .alert("Rename Playlist", isPresented: $showsRenameAlert) {
            TextField("Playlist name", text: $renameText)
            Button("Save") {
                library.renameCustomPlaylist(id: playlistID, to: renameText)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete Playlist?",
            isPresented: $showsDeletePlaylistConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                showsDeletePlaylistConfirmation = false
                library.deleteCustomPlaylist(id: playlistID)
                router.pop()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the Stash playlist and its cover. Songs stay in your library.")
        }
    }

    private func header(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ArtworkView(
                item: playlist.artworkItem,
                cornerRadius: 16,
                pixelSize: 640,
                localID: playlist.id,
                localArtworkURL: playlist.artworkFileURL
            )
                .frame(width: 248, height: 248)
                .overlay(alignment: .topTrailing) {
                    if playlist.isCustom {
                        StashFolderBadge(showsAppIcon: true)
                            .padding(8)
                    } else {
                        AppleMusicBadge()
                            .padding(8)
                    }
                }
                .shadow(color: .black.opacity(0.52), radius: 26, x: 0, y: 14)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text(playlist.title)
                    .font(Theme.font(26, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                Text(playlist.isCustom ? "Stash playlist" : "Apple Music playlist")
                    .font(Theme.font(15, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)

                HStack(spacing: 6) {
                    Text("\(playlist.songs.count) \(playlist.songs.count == 1 ? "song" : "songs")")
                    Text("·")
                    Text(playlist.totalDuration.compactDuration)
                }
                .font(Theme.font(14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 22)
            .collapsingLargeTitle(showsCompactTitle)
        }
    }

    private func footer(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if playlist.isCustom {
                HStack(spacing: 6) {
                    Image("StashOutlineIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Theme.secondaryText)
                    Text("Stash playlist")
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Text("You can mix Apple Music songs and songs from your Stash folder in this playlist.")
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("From your Apple Music library", systemImage: "music.note")
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Text("To change this playlist's songs, edit it in Apple Music and refresh Stash.")
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 30)
    }

    @ViewBuilder
    private func playlistMenu(_ playlist: Playlist) -> some View {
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
        Button {
            playlist.songs.forEach { player.addToQueue($0) }
        } label: {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        if playlist.isCustom {
            Divider()
            Button {
                renameText = playlist.title
                showsRenameAlert = true
            } label: {
                Label("Rename Playlist", systemImage: "pencil")
            }
            Button {
                showsCoverPicker = true
            } label: {
                Label("Edit Cover", systemImage: "photo")
            }
            Divider()
            Button(role: .destructive) {
                showsDeletePlaylistConfirmation = true
            } label: {
                Label("Delete Playlist", systemImage: "trash")
            }
        } else {
            Divider()
            Button {
                library.loadLibrary()
            } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        }
    }
}
