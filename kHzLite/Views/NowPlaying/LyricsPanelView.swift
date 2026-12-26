import Combine
import Foundation
import SwiftUI
import UIKit

/// Now Playing lyrics panel. Local files show embedded lyrics when present; Apple
/// Music songs explain that MediaPlayer does not expose lyrics to third-party apps.
struct LyricsPanelView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color(hex: "111113").ignoresSafeArea()

            if let song = player.currentSong {
                VStack(spacing: 0) {
                    ArtworkView(
                        item: song.mediaItem,
                        cornerRadius: 12,
                        pixelSize: 240,
                        localArtworkData: song.localArtworkData,
                        localID: song.id,
                        localArtworkURL: song.localArtworkFileURL
                    )
                        .frame(width: 84, height: 84)
                        .shadow(color: .black.opacity(0.4), radius: 14, x: 0, y: 8)
                        .padding(.top, 26)

                    Text(song.title)
                        .font(Theme.font(20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 30)
                        .padding(.top, 14)

                    Text(song.artistName)
                        .font(Theme.font(15, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .padding(.top, 2)

                    if !song.isAppleMusic, let lyrics = song.localLyrics, !lyrics.isEmpty {
                        lyricsSection(lyrics)
                            .id(song.id)
                    } else if song.isAppleMusic {
                        appleMusicMessage
                    } else {
                        noLyricsMessage
                    }
                }
            } else {
                EmptyStateView(
                    systemName: "quote.bubble",
                    title: "No Lyrics",
                    message: "Play a song to see its lyrics information here."
                )
            }
        }
    }

    private func lyricsSection(_ lyrics: String) -> some View {
        SyncedLyricsView(lyrics: lyrics)
            .padding(.top, 10)
    }

    private var appleMusicMessage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 14)

            VStack(spacing: 9) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Lyrics in Apple Music")
                    .font(Theme.font(22, weight: .bold))
                    .foregroundStyle(.white)
                Text("Apple's MediaPlayer library doesn't expose lyrics to third-party apps. Open this song in Apple Music to see full and synced lyrics.")
                    .font(Theme.font(15, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 34)
            }

            Button {
                openMusicApp()
            } label: {
                Label("Open Apple Music", systemImage: "music.note")
                    .font(Theme.font(16, weight: .semibold))
                    .padding(.horizontal, 22)
                    .frame(height: 46)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .padding(.top, 18)

            Spacer(minLength: 20)
        }
    }

    private var noLyricsMessage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 14)

            VStack(spacing: 9) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("No Lyrics")
                    .font(Theme.font(22, weight: .bold))
                    .foregroundStyle(.white)
                Text("This audio file doesn't include embedded lyrics.")
                    .font(Theme.font(15, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 34)
            }

            Spacer(minLength: 20)
        }
    }

    private func openMusicApp() {
        if let url = URL(string: "music://") {
            openURL(url)
        }
    }
}

private struct LyricLine: Identifiable {
    let id: Int
    let time: TimeInterval?
    let text: String
}

private enum LyricsParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let wordTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)

    static func parse(_ raw: String) -> [LyricLine] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var offsetMs: Double = 0
        var timedEntries: [(time: TimeInterval, text: String, order: Int)] = []
        var plainLines: [String] = []
        var hasTimed = false

        for rawLine in rawLines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("[offset:"), line.hasSuffix("]") {
                let value = line.dropFirst(8).dropLast()
                if let parsed = Double(value) { offsetMs = parsed }
                continue
            }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = timestampRegex.matches(in: line, range: fullRange)

            if matches.isEmpty {
                if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                    let inside = line[line.index(after: line.startIndex)..<close]
                    if inside.contains(":") { continue }
                }
                let stripped = stripWordTags(line).trimmingCharacters(in: .whitespaces)
                plainLines.append(stripped)
                continue
            }

            hasTimed = true
            let stripped = stripWordTags(
                timestampRegex.stringByReplacingMatches(in: line, range: fullRange, withTemplate: "")
            ).trimmingCharacters(in: .whitespaces)
            guard !stripped.isEmpty else { continue }

            for match in matches {
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    fraction = (Double(digits) ?? 0) / pow(10.0, Double(digits.count))
                }
                let time = minutes * 60 + seconds + fraction
                timedEntries.append((time: time, text: stripped, order: timedEntries.count))
            }
        }

        if hasTimed {
            let sorted = timedEntries.sorted { lhs, rhs in
                if lhs.time != rhs.time { return lhs.time < rhs.time }
                return lhs.order < rhs.order
            }
            return sorted.enumerated().map { index, entry in
                LyricLine(
                    id: index,
                    time: max(0, entry.time + offsetMs / 1000.0),
                    text: entry.text
                )
            }
        }

        var trimmed = plainLines
        while let first = trimmed.first, first.isEmpty { trimmed.removeFirst() }
        while let last = trimmed.last, last.isEmpty { trimmed.removeLast() }
        return trimmed.enumerated().map { index, text in
            LyricLine(id: index, time: nil, text: text.isEmpty ? " " : text)
        }
    }

    private static func stripWordTags(_ line: String) -> String {
        let range = NSRange(location: 0, length: (line as NSString).length)
        return wordTagRegex.stringByReplacingMatches(in: line, range: range, withTemplate: "")
    }
}

private final class LyricClockState {
    var lastTime: TimeInterval?
}

private struct SyncedLyricsView: View {
    @Environment(PlayerEngine.self) private var player

    let lines: [LyricLine]
    let hasRealTimestamps: Bool

    @State private var activeLineIndex: Int?
    @State private var clockState = LyricClockState()
    // Stable high-frequency publisher: recreating it on every SwiftUI body
    // evaluation would cancel pending updates. 60 Hz keeps line transitions
    // within a frame or two of their timestamps.
    private static let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    init(lyrics: String) {
        let parsed = LyricsParser.parse(lyrics)
        self.lines = parsed
        self.hasRealTimestamps = parsed.contains { $0.time != nil }
    }

    private func lineIndex(at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }

        if hasRealTimestamps {
            var active: Int?
            for line in lines {
                guard let lineTime = line.time else { continue }
                // Strictly advance only once the line's timestamp has been reached.
                if lineTime <= time {
                    active = line.id
                } else {
                    break
                }
            }
            return active
        }

        // Plain embedded lyrics have no timestamps, so distribute them across the
        // track duration (weighted by line length) to keep the modal alive and in step.
        guard player.duration > 0, time > 0 else { return lines.first?.id }
        let progress = min(max(time / player.duration, 0), 0.9999)
        let weights = lines.map { max(1.0, Double($0.text.count)) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return lines.first?.id }
        let target = progress * total
        var cumulative = 0.0
        for (line, weight) in zip(lines, weights) {
            cumulative += weight
            if target <= cumulative {
                return line.id
            }
        }
        return lines.last?.id
    }

    var body: some View {
        GeometryReader { proxy in
            let hasActiveLine = activeLineIndex != nil
            let current = activeLineIndex ?? 0
            let slotHeight = min(68, max(44, proxy.size.height * 0.22))

            ZStack {
                ForEach(lines) { line in
                    let relative = line.id - current
                    let isCenter = relative == 0
                    let isCurrent = hasActiveLine && isCenter
                    let scale = isCenter && !hasActiveLine ? 0.95 : reelScale(for: relative)

                    Text(line.text)
                        .font(Theme.font(19, weight: .semibold))
                        .foregroundStyle(.white.opacity(isCurrent ? 1 : (isCenter ? 0.55 : (abs(relative) == 1 ? 0.50 : 0.24))))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.70)
                        .lineSpacing(2)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 24)
                        .rotation3DEffect(
                            .degrees(reelRotation(for: relative)),
                            axis: (x: 1, y: 0, z: 0),
                            anchor: relative < 0 ? .bottom : .top,
                            perspective: 0.55
                        )
                        .scaleEffect(scale)
                        .opacity(reelOpacity(for: relative))
                        .offset(y: CGFloat(relative) * slotHeight)
                        .zIndex(isCenter ? 1 : 0)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white, location: 0.12),
                        .init(color: .white, location: 0.88),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            updateActiveLine(animated: false)
        }
        .onReceive(Self.timer) { _ in
            updateActiveLine(animated: true)
        }
        .onChange(of: player.currentTime) { _, _ in
            updateActiveLine(animated: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            updateActiveLine(animated: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            updateActiveLine(animated: false)
        }
    }

    private func updateActiveLine(animated: Bool) {
        let time = player.livePlaybackTime
        let previousTime = clockState.lastTime
        clockState.lastTime = time

        let jumped: Bool
        if let previousTime {
            jumped = time < previousTime - 0.2 || time - previousTime > 0.75
        } else {
            jumped = true
        }

        let nextIndex = lineIndex(at: time)
        guard nextIndex != activeLineIndex else { return }

        if animated, !jumped, let oldIndex = activeLineIndex, let nextIndex,
           abs(nextIndex - oldIndex) == 1 {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) {
                activeLineIndex = nextIndex
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                activeLineIndex = nextIndex
            }
        }
    }

    private func reelRotation(for relative: Int) -> Double {
        guard relative != 0 else { return 0 }
        let steps = Double(min(abs(relative), 2))
        return steps * 22.0 * (relative < 0 ? 1 : -1)
    }

    private func reelScale(for relative: Int) -> CGFloat {
        switch abs(relative) {
        case 0: return 1.12
        case 1: return 0.86
        case 2: return 0.74
        default: return 0.62
        }
    }

    private func reelOpacity(for relative: Int) -> Double {
        switch abs(relative) {
        case 0: return 1.0
        case 1: return 1.0
        case 2: return 0.45
        default: return 0.0
        }
    }
}
