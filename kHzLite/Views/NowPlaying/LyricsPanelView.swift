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
            ambientBackground

            if let song = player.currentSong {
                VStack(spacing: 0) {
                    songHeader(song)

                    if !song.isAppleMusic, let lyrics = song.localLyrics, !lyrics.isEmpty {
                        SyncedLyricsView(lyrics: lyrics)
                            .id(song.id)
                    } else if song.isAppleMusic {
                        messageCard(
                            systemName: "quote.bubble",
                            title: "Lyrics in Apple Music",
                            message: "Apple's MediaPlayer library doesn't expose lyrics to third-party apps. Open this song in Apple Music to see full and synced lyrics.",
                            actionTitle: "Open Apple Music",
                            actionSystemName: "music.note",
                            action: openMusicApp
                        )
                    } else {
                        messageCard(
                            systemName: "quote.bubble",
                            title: "No Lyrics",
                            message: "This audio file doesn't include embedded lyrics."
                        )
                    }
                }
            } else {
                messageCard(
                    systemName: "quote.bubble",
                    title: "No Lyrics",
                    message: "Play a song to see its lyrics information here."
                )
            }
        }
    }

    private var ambientBackground: some View {
        ZStack {
            Color(hex: "0B0B0E")
            LinearGradient(
                colors: [Color(hex: "24242A"), Color(hex: "111114"), Color(hex: "070708")],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Theme.accent.opacity(0.16), .clear],
                center: .topLeading,
                startRadius: 12,
                endRadius: 340
            )
            RadialGradient(
                colors: [Color.white.opacity(0.07), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 280
            )
        }
        .ignoresSafeArea()
    }

    private func songHeader(_ song: Song) -> some View {
        HStack(spacing: 12) {
            ArtworkView(
                item: song.mediaItem,
                cornerRadius: 11,
                pixelSize: 160,
                localArtworkData: song.localArtworkData,
                localID: song.id,
                localArtworkURL: song.localArtworkFileURL
            )
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: .black.opacity(0.38), radius: 10, x: 0, y: 5)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(Theme.font(17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(song.artistName)
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            Text("LYRICS")
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(Color.white.opacity(0.42))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private func messageCard(
        systemName: String,
        title: String,
        message: String,
        actionTitle: String? = nil,
        actionSystemName: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 12) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Theme.accent.opacity(0.12)))

            Text(title)
                .font(Theme.font(21, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(message)
                .font(Theme.font(14, weight: .regular))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: actionSystemName ?? "arrow.up.right")
                        .font(Theme.font(15, weight: .semibold))
                        .padding(.horizontal, 20)
                        .frame(height: 42)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.055))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .frame(maxHeight: .infinity)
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
    var animateNextScroll = true
}

private struct LyricsTimeline {
    let lines: [LyricLine]
    let hasRealTimestamps: Bool
    let cumulativeWeights: [Double]
    let totalWeight: Double

    init(lyrics: String) {
        let parsed = LyricsParser.parse(lyrics)
        lines = parsed
        hasRealTimestamps = parsed.contains { $0.time != nil }

        var running = 0.0
        var cumulative: [Double] = []
        cumulative.reserveCapacity(parsed.count)
        for line in parsed {
            running += max(1.0, Double(line.text.count))
            cumulative.append(running)
        }
        cumulativeWeights = cumulative
        totalWeight = running
    }

    func index(at time: TimeInterval, duration: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }

        if hasRealTimestamps {
            var low = 0
            var high = lines.count - 1
            var active: Int?
            while low <= high {
                let mid = (low + high) / 2
                if let lineTime = lines[mid].time, lineTime <= time {
                    active = lines[mid].id
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return active
        }

        guard duration > 0, time > 0 else { return lines.first?.id }
        let progress = min(max(time / duration, 0), 0.9999)
        guard totalWeight > 0 else { return lines.first?.id }
        let target = progress * totalWeight
        var low = 0
        var high = cumulativeWeights.count - 1
        while low < high {
            let mid = (low + high) / 2
            if target <= cumulativeWeights[mid] {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return lines[min(low, lines.count - 1)].id
    }
}

private struct SyncedLyricsView: View {
    @Environment(PlayerEngine.self) private var player

    let timeline: LyricsTimeline

    @State private var activeLineIndex: Int?
    @State private var clockState = LyricClockState()
    @State private var followPlayback = true
    @State private var hasPendingResume = false
    @State private var scrollRequest = 0
    @State private var resumeTask: Task<Void, Never>?

    private static let autoResumeDelay: UInt64 = 2_500_000_000

    init(lyrics: String) {
        self.timeline = LyricsTimeline(lyrics: lyrics)
    }

    var body: some View {
        GeometryReader { proxy in
            let current = activeLineIndex
            let verticalPadding = max(64, proxy.size.height * 0.34)

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 18) {
                        ForEach(timeline.lines) { line in
                            LyricLineRow(
                                text: line.text,
                                isActive: current == line.id,
                                isPast: (current ?? -1) > line.id
                            )
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, verticalPadding)
                    .frame(maxWidth: .infinity)
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white, location: 0.10),
                            .init(color: .white, location: 0.90),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .onScrollPhaseChange { _, newPhase in
                    switch newPhase {
                    case .tracking, .interacting, .decelerating:
                        followPlayback = false
                        hasPendingResume = true
                        resumeTask?.cancel()
                        resumeTask = nil
                    case .idle:
                        if hasPendingResume {
                            hasPendingResume = false
                            scheduleAutoResume()
                        }
                    case .animating:
                        break
                    @unknown default:
                        break
                    }
                }
                .onAppear {
                    player.refreshPlaybackClock()
                    updateActiveLine(animated: false)
                    if let target = activeLineIndex ?? timeline.lines.first?.id {
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
                .onDisappear {
                    resumeTask?.cancel()
                    resumeTask = nil
                }
                .onChange(of: activeLineIndex) { _, newValue in
                    guard followPlayback, let newValue else { return }
                    if clockState.animateNextScroll {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            scrollProxy.scrollTo(newValue, anchor: .center)
                        }
                    } else {
                        scrollProxy.scrollTo(newValue, anchor: .center)
                    }
                }
                .onChange(of: scrollRequest) { _, _ in
                    guard followPlayback, let target = activeLineIndex ?? timeline.lines.first?.id else { return }
                    withAnimation(.easeInOut(duration: 0.4)) {
                        scrollProxy.scrollTo(target, anchor: .center)
                    }
                }
                .onChange(of: player.lyricElapsed) { _, _ in
                    updateActiveLine(animated: true)
                }
                .onChange(of: player.duration) { _, _ in
                    updateActiveLine(animated: false)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    player.refreshPlaybackClock()
                    updateActiveLine(animated: false)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    player.refreshPlaybackClock()
                    updateActiveLine(animated: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scheduleAutoResume() {
        resumeTask?.cancel()
        resumeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.autoResumeDelay)
            guard !Task.isCancelled else { return }
            followPlayback = true
            scrollRequest += 1
        }
    }

    private func updateActiveLine(animated: Bool) {
        let time = player.lyricElapsed
        let previousTime = clockState.lastTime
        clockState.lastTime = time

        let jumped: Bool
        if let previousTime {
            jumped = time < previousTime - 0.2 || time - previousTime > 0.75
        } else {
            jumped = true
        }

        let nextIndex = timeline.index(at: time, duration: player.duration)
        guard nextIndex != activeLineIndex else { return }

        let isAdjacent: Bool
        if let oldIndex = activeLineIndex, let nextIndex {
            isAdjacent = abs(nextIndex - oldIndex) == 1
        } else {
            isAdjacent = false
        }
        clockState.animateNextScroll = animated && !jumped && isAdjacent

        if animated {
            activeLineIndex = nextIndex
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                activeLineIndex = nextIndex
            }
        }
    }
}

private struct LyricLineRow: View {
    let text: String
    let isActive: Bool
    let isPast: Bool

    var body: some View {
        Text(text)
            .font(Theme.font(22, weight: .semibold))
            .foregroundStyle(
                Color.white.opacity(isActive ? 1.0 : (isPast ? 0.26 : 0.48))
            )
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .scaleEffect(isActive ? 1.06 : 1.0)
            .shadow(color: Color.white.opacity(isActive ? 0.12 : 0), radius: 10)
            .animation(.easeInOut(duration: 0.25), value: isActive)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
