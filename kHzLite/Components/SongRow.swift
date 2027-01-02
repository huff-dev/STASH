import MediaPlayer
import SwiftUI

// MARK: - Explicit badge

/// Original minimal "E" mark used for explicit songs in lists and Now Playing.
struct ExplicitBadge: View {
    var lightOnDark: Bool = false

    private var foreground: Color {
        lightOnDark ? Color.white.opacity(0.82) : Theme.secondaryText
    }

    var body: some View {
        Text("E")
            .font(Theme.font(9, weight: .heavy))
            .foregroundStyle(foreground)
            .frame(width: 15, height: 15)
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(foreground, lineWidth: 1)
            }
            .accessibilityLabel("Explicit")
    }
}

/// Animated Parental Advisory label shown on individual album pages.
struct ParentalAdvisoryBadge: View {
    var height: CGFloat = 40

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnimating = false

    var body: some View {
        Image("ParentalAdvisory")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
            }
            .shadow(
                color: Color.white.opacity(isAnimating ? 0.22 : 0.08),
                radius: isAnimating ? 10 : 5
            )
            .scaleEffect(isAnimating ? 1.03 : 0.985)
            .rotation3DEffect(
                .degrees(isAnimating ? 4 : -4),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.35
            )
            .offset(y: isAnimating ? -1.5 : 1.0)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                    isAnimating = true
                }
            }
            .accessibilityLabel("Parental Advisory: Explicit Content")
    }
}

/// Small golden star badge for favorited songs, matching the explicit badge.
struct FavoriteBadge: View {
    var lightOnDark: Bool = false

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(Color(hex: "FFD60A"))
            .frame(width: 9, height: 9)
            .shadow(color: Color(hex: "FFD60A").opacity(lightOnDark ? 0.25 : 0), radius: 1.5, x: 0, y: 0)
            .accessibilityLabel("Favorite")
    }
}

// MARK: - Equalizer indicator

struct EqualizerBars: View {
    private let cycles: [Double] = [0.84, 1.06, 1.28]
    private let idleHeights: [CGFloat] = [7, 14, 9]
    private let activeHeights: [CGFloat] = [14, 9, 16]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: 3, height: height(for: index, at: time))
                }
            }
        }
        .frame(width: 16, height: 18, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func height(for index: Int, at time: TimeInterval) -> CGFloat {
        let wave = (1 - cos(time * 2 * .pi / cycles[index] + Double(index) * 0.9)) / 2
        return idleHeights[index] + (activeHeights[index] - idleHeights[index]) * CGFloat(wave)
    }
}

// MARK: - Media cards

/// Reusable artwork + title + optional subtitle tile for albums and playlists.
struct MediaCard: View {
    let artworkItem: MPMediaItem?
    let title: String
    var subtitle: String? = nil
    var cornerRadius: CGFloat = 14
    var showsAppleMusicBadge: Bool = false
    var showsStashBadge: Bool = false
    var source: SongSource? = nil
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil
    var isExplicit: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ArtworkView(
                item: artworkItem,
                cornerRadius: cornerRadius,
                pixelSize: 420,
                localArtworkData: localArtworkData,
                localID: localID,
                localArtworkURL: localArtworkURL
            )
                .overlay(alignment: .topTrailing) {
                    if showsAppleMusicBadge, let source {
                        SourceMiniBadge(source: source)
                            .padding(6)
                    } else if showsAppleMusicBadge {
                        AppleMusicBadge()
                            .padding(6)
                    } else if showsStashBadge {
                        StashFolderBadge(showsAppIcon: true)
                            .padding(6)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(Theme.font(16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if isExplicit {
                        ExplicitBadge()
                    }
                }
                .frame(height: 20, alignment: .leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.font(15, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .frame(height: 18, alignment: .leading)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct AlbumCard: View {
    let album: Album
    var showsAppleMusicBadge: Bool = false

    var body: some View {
        MediaCard(
            artworkItem: album.artworkItem,
            title: album.title,
            subtitle: album.artistName,
            showsAppleMusicBadge: showsAppleMusicBadge,
            source: album.source,
            localArtworkData: album.artworkData,
            localID: album.id,
            localArtworkURL: album.artworkFileURL,
            isExplicit: album.isExplicit
        )
    }
}

/// Compact neutral source badge displayed on Apple Music album artwork.
struct AppleMusicBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "music.note")
                .font(.system(size: 9, weight: .bold))
            Text("Apple Music")
                .font(.system(size: 9, weight: .heavy))
                .lineLimit(1)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(0.94))
                .shadow(color: .black.opacity(0.22), radius: 2, x: 0, y: 1)
        }
        .accessibilityHidden(true)
    }
}

/// Black source label used for Navidrome/Jellyfin albums and Now Playing.
struct ServerSourceBadge: View {
    let source: SongSource
    var height: CGFloat = 20

    var body: some View {
        let isNavidrome = source == .navidrome
        let backgroundColor = isNavidrome ? Color(hex: "FFFFFF") : Color(hex: "000B25")
        let foregroundColor = isNavidrome ? Color.black : Color.white
        HStack(spacing: height * 0.2) {
            Image(isNavidrome ? "NavidromeIcon" : "JellyfinIcon")
                .resizable()
                .scaledToFit()
                .frame(width: height * 0.7, height: height * 0.7)
            Text(source.displayName)
                .font(.system(size: max(7, height * 0.34), weight: .semibold))
                .foregroundStyle(foregroundColor)
                .lineLimit(1)
        }
        .padding(.horizontal, height * 0.28)
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                .fill(backgroundColor)
                .overlay {
                    RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                        .strokeBorder(
                            isNavidrome ? Color.black.opacity(0.10) : Color.white.opacity(0.16),
                            lineWidth: 0.5
                        )
                }
                .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
        }
        .accessibilityHidden(true)
    }
}

struct SourceBadge: View {
    let source: SongSource
    var height: CGFloat = 20

    var body: some View {
        switch source {
        case .appleMusic:
            AppleMusicBadge()
        case .folder:
            StashFolderBadge(showsAppIcon: true, height: height)
        case .navidrome, .jellyfin:
            ServerSourceBadge(source: source, height: height)
        }
    }
}

/// Compact square source icon used on album/playlist card artwork.
struct SourceMiniBadge: View {
    let source: SongSource
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            switch source {
            case .appleMusic:
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "FB5C74"), Color(hex: "FA233B")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(.white)
            case .folder:
                Image("LaunchIcon")
                    .resizable()
                    .scaledToFit()
            case .navidrome:
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(Color(hex: "FFFFFF"))
                Image("NavidromeIcon")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.11)
            case .jellyfin:
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(Color(hex: "000B25"))
                Image("JellyfinIcon")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.16)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.30), radius: 2, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}

/// Black Stash source label used on folder albums and Now Playing.
struct StashFolderBadge: View {
    var showsAppIcon: Bool = false
    var height: CGFloat = 20

    var body: some View {
        Group {
            if showsAppIcon {
                Image("LaunchIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: height * 0.75, height: height * 0.75)
                    .clipShape(RoundedRectangle(cornerRadius: height * 0.175, style: .continuous))
                    .padding(.horizontal, height * 0.25)
            } else {
                Image("Logo")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height * 0.5)
                    .foregroundStyle(.white)
                    .padding(.horizontal, height * 0.3)
            }
        }
            .frame(height: height)
            .background {
                RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .fill(Color.black.opacity(0.92))
                    .overlay {
                        RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
            }
            .accessibilityHidden(true)
    }
}

/// Minimal neutral music-note badge used for Apple Music songs.
struct AppleMusicSongBadge: View {
    var body: some View {
        Image(systemName: "music.note")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 17, height: 17)
            .shadow(color: .black.opacity(0.75), radius: 2, x: 0, y: 1)
            .accessibilityHidden(true)
    }
}

/// App icon marker placed at the top-right of artwork for app-folder songs.
struct StashFolderSongBadge: View {
    var body: some View {
        Image("LaunchIcon")
            .resizable()
            .scaledToFit()
            .frame(width: 17, height: 17)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
            .accessibilityHidden(true)
    }
}

struct ServerSourceSongBadge: View {
    let source: SongSource

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(source == .navidrome ? Color(hex: "FFFFFF") : Color(hex: "000B25"))
            Image(source == .navidrome ? "NavidromeIcon" : "JellyfinIcon")
                .resizable()
                .scaledToFit()
                .padding(2)
        }
        .frame(width: 17, height: 17)
        .overlay {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}

struct SourceSongBadge: View {
    let source: SongSource

    var body: some View {
        switch source {
        case .appleMusic:
            AppleMusicSongBadge()
        case .folder:
            StashFolderSongBadge()
        case .navidrome, .jellyfin:
            ServerSourceSongBadge(source: source)
        }
    }
}

// MARK: - Song row

struct SongRow: View {
    let song: Song
    let isActive: Bool
    let isPlaying: Bool
    let isFavorite: Bool
    let showsAppleMusicBadge: Bool
    let showsTrackNumber: Bool
    let trackNumber: Int
    let customPlaylists: [Playlist]
    let onAddToPlaylist: (Playlist) -> Void
    let onNewPlaylistWithSong: () -> Void
    let onRemoveFromPlaylist: (() -> Void)?
    let onDelete: (() -> Void)?
    let isSelectionMode: Bool
    let isSelected: Bool
    let isSelectable: Bool
    let showsFavoriteStar: Bool
    let onToggleSelection: () -> Void
    let onPlay: () -> Void
    let onPlayNext: () -> Void
    let onAddToQueue: () -> Void
    let onToggleFavorite: () -> Void
    let onGoToAlbum: () -> Void
    var onLongPress: (() -> Void)? = nil
    var isDownloading: Bool = false
    var isDownloadedToStash: Bool = false
    var onDownloadToStash: (() -> Void)? = nil

    @State private var suppressNextTap = false

    var body: some View {
        HStack(spacing: 10) {
            if isSelectionMode {
                Button(action: onToggleSelection) {
                    SelectionCheckbox(isSelected: isSelected, isEnabled: isSelectable)
                        .frame(width: 26, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .disabled(!isSelectable)
                .accessibilityLabel(isSelected ? "Deselect \(song.title)" : "Select \(song.title)")
            }

            Button(action: {
                if suppressNextTap {
                    suppressNextTap = false
                    return
                }
                if isSelectionMode {
                    onToggleSelection()
                } else {
                    onPlay()
                }
            }) {
                HStack(spacing: 12) {
                    if showsTrackNumber {
                        trackNumberLabel
                    } else {
                        artwork
                    }
                    textBlock
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .disabled(isSelectionMode && !isSelectable)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onEnded { _ in
                        guard !isSelectionMode, let onLongPress else { return }
                        suppressNextTap = true
                        onLongPress()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                            suppressNextTap = false
                        }
                    }
            )
            .accessibilityLabel(
                isSelectionMode
                    ? (isSelected ? "Deselect \(song.title)" : "Select \(song.title)")
                    : (showsTrackNumber
                        ? "Track \(trackNumber), \(song.title), \(song.artistName)"
                        : "\(song.title), \(song.artistName)")
            )
            .accessibilityHint(isSelectionMode ? "Toggles selection" : "Plays this song")

            if !isSelectionMode {
                if isActive && isPlaying {
                    EqualizerBars()
                        .padding(.trailing, 2)
                }

                if isDownloading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .frame(width: 22, height: 40)
                        .accessibilityLabel("Downloading")
                }

                Menu {
                    menuContent
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(0.9))
                        .frame(width: 28, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More options for \(song.title)")
            }
        }
        .frame(height: 56)
        .overlay(alignment: .leading) {
            if isFavorite && showsFavoriteStar && !isSelectionMode {
                FavoriteBadge()
                    .offset(x: -14)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .opacity(isSelectionMode && !isSelectable ? 0.45 : 1)
    }

    private var trackNumberLabel: some View {
        Text(trackNumber > 0 ? "\(trackNumber)" : "")
            .font(Theme.font(16, weight: .semibold).monospacedDigit())
            .foregroundStyle(isActive ? Theme.accent : Theme.secondaryText)
            .frame(width: 28, height: 46)
            .contentShape(Rectangle())
    }

    private var artwork: some View {
        ZStack {
            ArtworkView(
                item: song.mediaItem,
                cornerRadius: 8,
                pixelSize: 150,
                localArtworkData: song.localArtworkData,
                localID: song.id,
                localArtworkURL: song.localArtworkFileURL
            )
                .frame(width: 46, height: 46)

            if isActive && !isPlaying {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.42))
                    .frame(width: 46, height: 46)
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 46, height: 46)
        .overlay(alignment: .topTrailing) {
            if showsAppleMusicBadge {
                SourceSongBadge(source: song.source)
                    .padding(4)
            }
        }
    }

    private var textBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(song.title)
                    .font(Theme.font(16, weight: .medium))
                    .foregroundStyle(isActive ? Theme.accent : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if song.isExplicit {
                    ExplicitBadge()
                }
            }
            .frame(height: 20, alignment: .leading)

            Text(song.artistName)
                .font(Theme.font(14, weight: .regular))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 16, alignment: .leading)
        }
        .frame(height: 38, alignment: .center)
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private var menuContent: some View {
        Button(action: onPlay) {
            Label("Play", systemImage: "play.fill")
        }
        Button(action: onPlayNext) {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button(action: onAddToQueue) {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        Menu {
            Button(action: onNewPlaylistWithSong) {
                Label("New Playlist…", systemImage: "plus")
            }
            Divider()
            if customPlaylists.isEmpty {
                Text("No Stash Playlists")
            } else {
                ForEach(customPlaylists) { playlist in
                    let added = playlist.songs.contains { $0.id == song.id }
                    Button {
                        onAddToPlaylist(playlist)
                    } label: {
                        Label(playlist.title, systemImage: added ? "checkmark" : "music.note.list")
                    }
                    .disabled(added)
                }
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        Divider()
        Button(action: onToggleFavorite) {
            Label(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "star.fill" : "star")
        }
        Button(action: onGoToAlbum) {
            Label("Go to Album", systemImage: "square.stack")
        }
        if let onDownloadToStash {
            Button(action: onDownloadToStash) {
                Label {
                    Text(isDownloadedToStash ? "Downloaded to Stash" : "Download to Stash")
                } icon: {
                    Image("StashDownloadIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 10, height: 10)
                }
            }
            .disabled(isDownloadedToStash)
        }
        if let onDelete {
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("Delete Song", systemImage: "trash")
            }
        }
        if let onRemoveFromPlaylist {
            Divider()
            Button(role: .destructive, action: onRemoveFromPlaylist) {
                Label("Remove from Playlist", systemImage: "minus.circle")
            }
        }
    }
}

// MARK: - Generic catalog row

/// Compact tappable row used for search results and other simple lists.
struct CatalogRow: View {
    let artworkItem: MPMediaItem?
    let title: String
    let subtitle: String
    var isCircle: Bool = false
    var showsAppleMusicBadge: Bool = false
    var showsStashBadge: Bool = false
    var localArtworkData: Data? = nil
    var localID: UInt64 = 0
    var localArtworkURL: URL? = nil

    var body: some View {
        HStack(spacing: 12) {
            if isCircle {
                AvatarArtwork(
                    item: artworkItem,
                    size: 46,
                    pixelSize: 190,
                    localArtworkData: localArtworkData,
                    localID: localID,
                    localArtworkURL: localArtworkURL
                )
            } else {
                ArtworkView(
                    item: artworkItem,
                    cornerRadius: 8,
                    pixelSize: 150,
                    localArtworkData: localArtworkData,
                    localID: localID,
                    localArtworkURL: localArtworkURL
                )
                    .frame(width: 46, height: 46)
                    .overlay(alignment: .topTrailing) {
                        if showsAppleMusicBadge {
                            AppleMusicBadge()
                                .scaleEffect(0.55, anchor: .topTrailing)
                                .padding(3)
                        } else if showsStashBadge {
                            StashFolderBadge(showsAppIcon: true)
                                .scaleEffect(0.55, anchor: .topTrailing)
                                .padding(3)
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.font(16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(height: 20, alignment: .leading)
                Text(subtitle)
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .frame(height: 16, alignment: .leading)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Song list

/// Styled list of song rows with dividers, active-track highlighting and per-row menus.
struct SongList: View {
    let songs: [Song]
    let onPlay: (Song) -> Void
    let showsAppleMusicBadge: Bool
    let showsTrackNumber: Bool
    let playlistID: MPMediaEntityPersistentID?
    let selectionMode: Binding<Set<MPMediaEntityPersistentID>>?
    let showsFavoriteStar: Bool
    let onEnterSelection: ((Song) -> Void)?

    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router

    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingSong: Song?
    @State private var pendingDeletionSong: Song?

    init(
        songs: [Song],
        showsAppleMusicBadge: Bool = true,
        showsTrackNumber: Bool = false,
        playlistID: MPMediaEntityPersistentID? = nil,
        selectionMode: Binding<Set<MPMediaEntityPersistentID>>? = nil,
        showsFavoriteStar: Bool = true,
        onEnterSelection: ((Song) -> Void)? = nil,
        onPlay: @escaping (Song) -> Void
    ) {
        self.songs = songs
        self.showsAppleMusicBadge = showsAppleMusicBadge
        self.showsTrackNumber = showsTrackNumber
        self.playlistID = playlistID
        self.selectionMode = selectionMode
        self.showsFavoriteStar = showsFavoriteStar
        self.onEnterSelection = onEnterSelection
        self.onPlay = onPlay
    }

    private var customPlaylists: [Playlist] {
        library.playlists.filter(\.isCustom)
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                let isSelecting = selectionMode != nil
                let isSelectable = true
                let isSelected = selectionMode?.wrappedValue.contains(song.id) ?? false
                SongRow(
                    song: song,
                    isActive: player.currentSong?.id == song.id,
                    isPlaying: player.isPlaying,
                    isFavorite: library.isFavorite(song),
                    showsAppleMusicBadge: showsAppleMusicBadge,
                    showsTrackNumber: showsTrackNumber,
                    trackNumber: song.trackNumber > 0 ? song.trackNumber : index + 1,
                    customPlaylists: customPlaylists,
                    onAddToPlaylist: { playlist in
                        library.addSong(song, toPlaylistID: playlist.id)
                    },
                    onNewPlaylistWithSong: {
                        pendingSong = song
                        newPlaylistName = ""
                        showsNewPlaylistAlert = true
                    },
                    onRemoveFromPlaylist: playlistID.map { id in
                        { library.removeSong(song, fromPlaylistID: id) }
                    },
                    onDelete: song.source == .folder ? {
                        pendingDeletionSong = song
                    } : nil,
                    isSelectionMode: isSelecting,
                    isSelected: isSelected,
                    isSelectable: isSelectable,
                    showsFavoriteStar: showsFavoriteStar,
                    onToggleSelection: {
                        guard let selectionMode, isSelectable else { return }
                        if selectionMode.wrappedValue.contains(song.id) {
                            selectionMode.wrappedValue.remove(song.id)
                        } else {
                            selectionMode.wrappedValue.insert(song.id)
                        }
                    },
                    onPlay: { onPlay(song) },
                    onPlayNext: { player.playNext(song) },
                    onAddToQueue: { player.addToQueue(song) },
                    onToggleFavorite: { library.toggleFavorite(song) },
                    onGoToAlbum: { router.push(.album(song.albumID)) },
                    onLongPress: (!isSelecting && isSelectable) ? onEnterSelection.map { handler in
                        { handler(song) }
                    } : nil,
                    isDownloading: library.isDownloading(song),
                    isDownloadedToStash: library.isRemoteSongDownloaded(song),
                    onDownloadToStash: song.source.isRemoteServer ? {
                        library.downloadRemoteSongToStash(song)
                    } : nil
                )

                if index < songs.count - 1 {
                    Divider()
                        .overlay(Theme.separator)
                        .padding(.leading, 58)
                }
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .alert("New Playlist", isPresented: $showsNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                if let song = pendingSong,
                   let id = library.createCustomPlaylist(named: newPlaylistName) {
                    library.addSong(song, toPlaylistID: id)
                }
                pendingSong = nil
                newPlaylistName = ""
            }
            Button("Cancel", role: .cancel) {
                pendingSong = nil
                newPlaylistName = ""
            }
        } message: {
            Text("Create a Stash playlist and add this song to it.")
        }
        .confirmationDialog(
            "Delete Song?",
            isPresented: Binding(
                get: { pendingDeletionSong != nil },
                set: { if !$0 { pendingDeletionSong = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Song", role: .destructive) {
                guard let song = pendingDeletionSong else { return }
                let deleted = library.deleteFolderSongs([song])
                if !deleted.isEmpty {
                    player.removeDeletedSongs(deleted)
                }
                pendingDeletionSong = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDeletionSong = nil
            }
        } message: {
            if let song = pendingDeletionSong {
                Text("\(song.title) will be permanently deleted from your Stash folder.")
            }
        }
    }
}
