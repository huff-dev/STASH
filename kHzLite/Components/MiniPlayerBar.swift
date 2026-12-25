import MediaPlayer
import SwiftUI

/// Content for the native Liquid Glass tab-bar accessory (shown above the tab bar).
/// The system supplies the glass capsule; this view only lays out artwork and controls.
struct MiniPlayerBar: View {
    let onOpen: () -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    if let song = player.currentSong {
                        ArtworkView(
                            item: song.mediaItem,
                            cornerRadius: 7,
                            pixelSize: 110,
                            localArtworkData: song.localArtworkData,
                            localID: song.id,
                            localArtworkURL: song.localArtworkFileURL
                        )
                        .frame(width: 32, height: 32)
                        // Reset artwork state synchronously when the song changes so
                        // the previous track's cover can never linger or race back in.
                        .id(song.id)
                    } else {
                        // No song yet: show just a small music note with no placeholder
                        // gradient/background behind it.
                        Image(systemName: "music.note")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 32, height: 32)
                            .accessibilityHidden(true)
                    }

                    labels

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .disabled(player.currentSong == nil)
            .accessibilityLabel(
                player.currentSong == nil
                    ? "Not Playing"
                    : "Now Playing: \(player.currentSong?.title ?? ""). Open player"
            )

            Button(action: togglePlayback) {
                Image(systemName: playSymbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .accessibilityLabel(player.currentSong != nil && player.isPlaying ? "Pause" : "Play")

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TapOnlyButtonStyle())
            .disabled(!player.canGoNext)
            .opacity(player.canGoNext ? 1.0 : 0.32)
            .accessibilityLabel("Next Track")
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .frame(maxWidth: .infinity)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(player.currentSong?.title ?? "Not Playing")
                .font(Theme.font(16, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if let song = player.currentSong {
                Text(song.artistName)
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private var playSymbol: String {
        player.currentSong != nil && player.isPlaying ? "pause.fill" : "play.fill"
    }

    private func togglePlayback() {
        if player.currentSong == nil {
            player.playAll(library.songs)
        } else {
            player.togglePlayPause()
        }
    }
}
