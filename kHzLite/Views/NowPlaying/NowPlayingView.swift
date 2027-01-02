import Foundation
import MediaPlayer
import SwiftUI

enum NowPlayingPanel: String, Identifiable {
    case queue

    var id: String { rawValue }
}

/// Full-screen Now Playing sheet matching the reference layout: full-bleed artwork
/// backdrop, left-aligned title/artist, heart + ellipsis, thin scrubber, Lossless pill,
/// five transport controls, thick volume bar and bottom utility icons.
struct NowPlayingView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router

    let onDismiss: () -> Void

    @State private var activePanel: NowPlayingPanel?
    @State private var showsLyrics = false
    @State private var showsNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistSong: Song?

    private var customPlaylists: [Playlist] {
        library.playlists.filter(\.isCustom)
    }

    init(onDismiss: @escaping () -> Void = {}) {
        self.onDismiss = onDismiss
    }

    var body: some View {
        ZStack {
            if let song = player.currentSong {
                playerContent(song: song)
            } else {
                emptyState
            }
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $activePanel) { panel in
            Group {
                switch panel {
                case .queue:
                    QueueView()
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(hex: "111113"))
        }
        .alert("New Playlist", isPresented: $showsNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                if let song = pendingPlaylistSong,
                   let id = library.createCustomPlaylist(named: newPlaylistName) {
                    library.addSong(song, toPlaylistID: id)
                }
                pendingPlaylistSong = nil
                newPlaylistName = ""
            }
            Button("Cancel", role: .cancel) {
                pendingPlaylistSong = nil
                newPlaylistName = ""
            }
        } message: {
            Text("Create a Stash playlist and add this song to it.")
        }
    }

    // MARK: Layout

    private func playerContent(song: Song) -> some View {
        ZStack {
            FullBleedArtworkBackground(
                item: song.mediaItem,
                localArtworkData: song.localArtworkData,
                localID: song.id,
                localArtworkURL: song.localArtworkFileURL,
                animatedArtworkURL: library.albumAnimatedArtworkURL(for: song.albumID),
                animationRevision: library.albumAnimationRevision
            )
            .id(song.id)

            GeometryReader { proxy in
                VStack(spacing: 0) {
                    // Everything above the audio track is the swipe-down-to-close area:
                    // top artwork, grabber, title/artist row and the strip below it.
                    VStack(spacing: 0) {
                        grabber
                            .padding(.top, 16)

                        if showsLyrics {
                            inlineLyricsOverlay(song: song)
                                .padding(.horizontal, 14)
                                .padding(.top, 6)
                                .padding(.bottom, 10)
                                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        } else {
                            Spacer(minLength: 8)
                        }

                        titleRow(song: song)
                            .padding(.leading, 28)
                            .padding(.trailing, 36)

                        Spacer().frame(height: 20)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                    controlsArea(song: song)
                }
                .padding(.bottom, 10)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            }
        }
    }

    private func inlineLyricsOverlay(song: Song) -> some View {
        NowPlayingLyricsView(song: song)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.black.opacity(0.42))
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.08),
                                    Color.clear,
                                    Color.black.opacity(0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    /// Scrubber + transport + volume + utility controls.
    private func controlsArea(song: Song) -> some View {
        VStack(spacing: 0) {
            // Isolated so 4 Hz playback-time updates only refresh the scrubber/times,
            // not the entire Now Playing hierarchy. Keyed by song so a newly selected
            // track starts fresh instead of animating from the previous track's fill.
            NowPlayingProgressSection(
                source: song.source,
                isLossless: song.isLossless,
                losslessQuality: song.losslessQuality,
                audioFormat: song.audioFormat,
                audioBitrateKbps: song.audioBitrateKbps
            )
                .id(song.id)

            transportRow
                .padding(.horizontal, 24)
                .padding(.top, 28)

            volumeRow
                .padding(.horizontal, 28)
                .padding(.top, 30)

            bottomRow
                .padding(.top, 23)
        }
        .frame(maxWidth: .infinity)
    }

    private var grabber: some View {
        Capsule()
            .fill(Color.white.opacity(0.38))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private func titleRow(song: Song) -> some View {
        let favorite = library.isFavorite(song)

        return HStack(alignment: .center, spacing: 26) {
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    onDismiss()
                    router.showAlbum(song.albumID)
                } label: {
                    HStack(spacing: 6) {
                        Text(song.title)
                            .font(Theme.font(20, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if song.isExplicit {
                            ExplicitBadge(lightOnDark: true)
                        }
                    }
                    .frame(height: 24, alignment: .leading)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel(song.title)
                .accessibilityHint("Opens album")

                Button {
                    onDismiss()
                    router.showArtist(song.artistID)
                } label: {
                    Text(song.artistName)
                        .font(Theme.font(20, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(height: 24, alignment: .leading)
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel(song.artistName)
                .accessibilityHint("Opens artist")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Button {
                library.toggleFavorite(song)
            } label: {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(favorite ? Color.yellow : Color.white)
                    .frame(width: 24, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(favorite ? "Remove from Favorites" : "Add to Favorites")

            Menu {
                nowPlayingMenu(song: song, favorite: favorite)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More options for \(song.title)")
        }
    }

    // MARK: Transport

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(player.isShuffled ? Color.white : Color.white.opacity(0.40))
                    .frame(width: 48, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(player.isShuffled ? "Shuffle on" : "Shuffle off")

            Spacer(minLength: 6)

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .disabled(!player.hasPrevious)
            .opacity(player.hasPrevious ? 1.0 : 0.35)
            .accessibilityLabel("Previous Track")

            Spacer(minLength: 20)

            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Image(systemName: "pause.fill")
                        .opacity(player.isPlaying ? 1 : 0)
                        .scaleEffect(player.isPlaying ? 1 : 0.82)

                    Image(systemName: "play.fill")
                        .opacity(player.isPlaying ? 0 : 1)
                        .scaleEffect(player.isPlaying ? 0.82 : 1)
                }
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 52)
                .contentShape(Rectangle())
                .animation(.easeInOut(duration: 0.16), value: player.isPlaying)
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityHint(player.isPlaying ? "Pauses playback" : "Resumes playback")

            Spacer(minLength: 20)

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .disabled(!player.canGoNext)
            .opacity(player.canGoNext ? 1.0 : 0.35)
            .accessibilityLabel("Next Track")

            Spacer(minLength: 6)

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatMode.symbolName)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(player.repeatMode.isEnabled ? Color.white : Color.white.opacity(0.40))
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(player.repeatMode.accessibilityLabel)
        }
        .frame(height: 52)
        .foregroundStyle(.white)
        .animation(.snappy(duration: 0.25), value: player.isShuffled)
        .animation(.snappy(duration: 0.25), value: player.repeatMode)
    }

    // MARK: Volume

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.58))
                .frame(width: 18)

            ReferenceVolumeBar()

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.84))
                .frame(width: 24)
        }
        .frame(height: 28)
    }

    // MARK: Bottom utility row

    private var bottomRow: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.28)) {
                    showsLyrics.toggle()
                }
            } label: {
                Image(systemName: showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(showsLyrics ? Color.white : Color.white.opacity(0.78))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(showsLyrics ? "Hide Lyrics" : "Show Lyrics")

            Spacer(minLength: 0)

            AirPlayRoutePicker()
                .frame(width: 48, height: 48)
                .accessibilityLabel("AirPlay")

            Spacer(minLength: 0)

            Button {
                activePanel = .queue
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel("Up Next, \(player.upNext.count) songs queued")
        }
        .padding(.horizontal, 46)
        .frame(height: 48)
    }

    // MARK: Menus

    @ViewBuilder
    private func nowPlayingMenu(song: Song, favorite: Bool) -> some View {
        Button {
            player.playNext(song)
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button {
            player.addToQueue(song)
        } label: {
            Label("Add to Queue", systemImage: "text.badge.plus")
        }
        Menu {
            if customPlaylists.isEmpty {
                Text("No Stash Playlists")
            } else {
                ForEach(customPlaylists) { playlist in
                    let added = playlist.songs.contains { $0.id == song.id }
                    Button {
                        library.addSong(song, toPlaylistID: playlist.id)
                    } label: {
                        Label(playlist.title, systemImage: added ? "checkmark" : "music.note.list")
                    }
                    .disabled(added)
                }
                Divider()
            }
            Button {
                pendingPlaylistSong = song
                newPlaylistName = ""
                showsNewPlaylistAlert = true
            } label: {
                Label("New Playlist…", systemImage: "plus")
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        Divider()
        Button {
            library.toggleFavorite(song)
        } label: {
            Label(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "star.fill" : "star")
        }
        Button {
            onDismiss()
            router.showAlbum(song.albumID)
        } label: {
            Label("Go to Album", systemImage: "square.stack")
        }
        Divider()
        if let fileURL = song.fileURL {
            ShareLink(item: fileURL) {
                Label("Share Song", systemImage: "square.and.arrow.up")
            }
        } else {
            ShareLink(item: "\(song.title) — \(song.artistName) on Stash") {
                Label("Share Song", systemImage: "square.and.arrow.up")
            }
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "3A474B"), Color(hex: "1B2122"), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        onDismiss()
                    } label: {
                        CircleIconLabel(systemName: "xmark")
                    }
                    .buttonStyle(TapOnlyButtonStyle())
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 12)

                Spacer(minLength: 12)

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Theme.accent.opacity(0.50), Color.white.opacity(0.18)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 186, height: 186)
                        .blur(radius: 36)
                    Image(systemName: "music.note")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 124, height: 124)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                }

                Text("Nothing Playing")
                    .font(Theme.font(28, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 28)

                Text("Pick a song from your Apple Music library and Stash will keep the queue going from here.")
                    .font(Theme.font(16, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 38)
                    .padding(.top, 10)

                VStack(spacing: 12) {
                    Button {
                        player.playAll(library.recentlyAddedSongs, shuffled: true)
                    } label: {
                        Label("Shuffle Library", systemImage: "shuffle")
                            .font(Theme.font(17, weight: .semibold))
                            .padding(.horizontal, 26)
                            .frame(height: 50)
                    }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)

                Button {
                    onDismiss()
                    router.selectedTab = .library
                    } label: {
                        Text("Browse Library")
                            .font(Theme.font(16, weight: .semibold))
                            .padding(.horizontal, 26)
                            .frame(height: 46)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }
                .padding(.top, 28)

                Spacer(minLength: 24)
            }
        }
    }
}

/// Scrubber + time labels + Apple Music pill. Kept in its own view so playback-time
/// ticks (4 Hz) don't invalidate the whole Now Playing page.
private struct NowPlayingProgressSection: View {
    @Environment(PlayerEngine.self) private var player

    let source: SongSource
    let isLossless: Bool
    let losslessQuality: String?
    let audioFormat: String?
    let audioBitrateKbps: Int?

    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0

    private var displayTime: TimeInterval {
        let raw = isScrubbing ? scrubTime : player.currentTime
        return min(max(raw, 0), max(player.duration, 0))
    }

    private var progressFraction: Double {
        guard player.duration > 0 else { return 0 }
        return min(max(displayTime / player.duration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            AudioProgressSlider(
                progress: progressFraction,
                onScrub: { fraction in
                    let target = fraction * max(player.duration, 0.01)
                    scrubTime = target
                    if !isScrubbing {
                        player.seek(to: target)
                    }
                },
                onEditingChanged: { editing in
                    if editing {
                        scrubTime = player.currentTime
                        isScrubbing = true
                    } else {
                        player.seek(to: scrubTime)
                        isScrubbing = false
                    }
                }
            )
            .padding(.horizontal, 28)

            ZStack {
                HStack {
                    Text(displayTime.playbackTime)
                    Spacer(minLength: 8)
                    Text(max(0, player.duration - displayTime).remainingPlaybackTime)
                }
                .font(Theme.font(14, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.62))

                if source == .appleMusic {
                    AppleMusicBadge()
                } else if isLossless {
                    HStack(spacing: 6) {
                        LosslessBadge()

                        if let quality = losslessQuality, !quality.isEmpty {
                            if let format = audioFormat,
                               !format.isEmpty,
                               !quality.localizedCaseInsensitiveContains(format) {
                                audioInfoDot
                                audioInfoText(format)
                                audioInfoDot
                            } else {
                                audioInfoDot
                            }

                            audioInfoText(quality)
                        } else if let format = audioFormat, !format.isEmpty {
                            audioInfoDot
                            audioInfoText(format)
                        }
                    }
                } else if source.isRemoteServer, let description = lossyAudioDescription {
                    audioInfoText(description)
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 28)
            .padding(.top, 7)
        }
    }

    private var audioInfoDot: some View {
        Circle()
            .fill(Color.white.opacity(0.55))
            .frame(width: 3, height: 3)
    }

    private func audioInfoText(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(12, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.78))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private var lossyAudioDescription: String? {
        guard !isLossless else { return nil }
        var parts: [String] = []
        if let format = audioFormat?.trimmingCharacters(in: .whitespacesAndNewlines), !format.isEmpty {
            parts.append(format)
        }
        if let bitrate = audioBitrateKbps, bitrate > 0 {
            parts.append("\(bitrate) kbps")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
