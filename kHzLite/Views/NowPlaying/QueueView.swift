import Foundation
import SwiftUI

/// Sheet listing the current track and the upcoming playback queue.
struct QueueView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color(hex: "111113").ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Up Next")
                        .font(Theme.font(24, weight: .bold))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 8)

                    Text("\(player.queue.count) in queue")
                        .font(Theme.font(14, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 24)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let current = player.currentSong {
                            currentSection(current)
                        }

                        if player.upNext.isEmpty {
                            EmptyStateView(
                                systemName: "list.bullet",
                                title: "Nothing Queued",
                                message: "Use the ••• menu on any song and choose Play Next or Add to Queue."
                            )
                        } else {
                            upNextSection
                        }
                    }
                    .padding(.horizontal, Theme.horizontalPadding)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func currentSection(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NOW PLAYING")
                .font(Theme.font(11, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(Theme.secondaryText)

            HStack(spacing: 12) {
                ArtworkView(
                    item: song.mediaItem,
                    cornerRadius: 10,
                    pixelSize: 180,
                    localArtworkData: song.localArtworkData,
                    localID: song.id,
                    localArtworkURL: song.localArtworkFileURL
                )
                    .frame(width: 52, height: 52)
                    .overlay(alignment: .topTrailing) {
                        if song.isAppleMusic {
                            AppleMusicSongBadge()
                                .padding(4)
                        } else {
                            StashFolderSongBadge()
                                .padding(4)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(Theme.font(17, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                    Text(song.artistName)
                        .font(Theme.font(14, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if player.isPlaying {
                    EqualizerBars()
                } else {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityLabel("Paused")
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NEXT UP")
                .font(Theme.font(11, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(Theme.secondaryText)

            LazyVStack(spacing: 0) {
                ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, song in
                    Button {
                        player.jump(to: player.currentIndex + 1 + offset)
                        dismiss()
                    } label: {
                        queueRow(song)
                    }
                    .buttonStyle(TapOnlyButtonStyle())
                    .accessibilityLabel("\(song.title) by \(song.artistName). Play next.")
                    .accessibilityHint("Skips directly to this song")

                    if offset < player.upNext.count - 1 {
                        Divider()
                            .overlay(Theme.separator)
                            .padding(.leading, 60)
                    }
                }
            }
        }
    }

    private func queueRow(_ song: Song) -> some View {
        HStack(spacing: 12) {
            ArtworkView(
                item: song.mediaItem,
                cornerRadius: 9,
                pixelSize: 160,
                localArtworkData: song.localArtworkData,
                localID: song.id,
                localArtworkURL: song.localArtworkFileURL
            )
                .frame(width: 48, height: 48)
                .overlay(alignment: .topTrailing) {
                    if song.isAppleMusic {
                        AppleMusicSongBadge()
                            .padding(4)
                    } else {
                        StashFolderSongBadge()
                            .padding(4)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Theme.font(16, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song.artistName)
                    .font(Theme.font(14, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(song.duration.playbackTime)
                .font(Theme.font(13, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
