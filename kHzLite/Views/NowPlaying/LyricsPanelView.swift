import Combine
import Foundation
import SwiftUI
import UIKit

struct LyricTextHitKey: Hashable {
    let owner: UInt64
    let line: Int
}

/// Tracks the on-screen text bounds of visible lyric lines so the Now Playing
/// overlay can restrict lyric scrolling to the text itself while leaving the
/// surrounding background free for the swipe-down-to-close gesture.
final class LyricTextHitRegistry {
    static let shared = LyricTextHitRegistry()

    private var rects: [LyricTextHitKey: CGRect] = [:]
    private var isActive = false
    var isSuspended = false

    private init() {}

    func setActive(_ active: Bool) {
        isActive = active
        if !active {
            rects.removeAll()
        }
    }

    func update(_ key: LyricTextHitKey, rect: CGRect) {
        rects[key] = rect
    }

    func remove(_ key: LyricTextHitKey) {
        rects.removeValue(forKey: key)
    }

    func allowsScroll(at point: CGPoint) -> Bool {
        guard isActive, !isSuspended else { return true }
        return rects.values.contains { rect in
            rect.insetBy(dx: -6, dy: -4).contains(point)
        }
    }
}

/// Inline lyrics shown above the artwork and title in Now Playing. Local files show
/// embedded lyrics when present; Apple Music songs explain why lyrics aren't exposed.
struct NowPlayingLyricsView: View {
    let song: Song

    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if !song.isAppleMusic, let lyrics = song.localLyrics, !lyrics.isEmpty {
                SyncedLyricsView(lyrics: lyrics, ownerID: song.id)
                    .id(song.id)
            } else if song.isAppleMusic {
                message(
                    systemName: "quote.bubble",
                    title: "Lyrics in Apple Music",
                    message: "Apple's MediaPlayer library doesn't expose lyrics to third-party apps. Open this song in Apple Music to see full and synced lyrics.",
                    actionTitle: "Open Apple Music",
                    actionSystemName: "music.note",
                    action: openMusicApp
                )
            } else {
                message(
                    systemName: "quote.bubble",
                    title: "No Lyrics",
                    message: "This audio file doesn't include embedded lyrics."
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            LyricTextHitRegistry.shared.setActive(true)
        }
        .onDisappear {
            LyricTextHitRegistry.shared.setActive(false)
        }
    }

    private func message(
        systemName: String,
        title: String,
        message: String,
        actionTitle: String? = nil,
        actionSystemName: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemName)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.accent.opacity(0.14)))

            Text(title)
                .font(Theme.font(19, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(message)
                .font(Theme.font(13, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: actionSystemName ?? "arrow.up.right")
                        .font(Theme.font(14, weight: .semibold))
                        .padding(.horizontal, 18)
                        .frame(height: 38)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    // LRC convention: a positive [offset:] advances lyrics (shows them earlier).
                    time: max(0, entry.time - offsetMs / 1000.0),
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
    var scrollGeneration = 0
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
    let ownerID: UInt64

    @State private var activeLineIndex: Int?
    @State private var clockState = LyricClockState()
    @State private var followPlayback = true
    @State private var hasPendingResume = false
    @State private var scrollRequest = 0
    @State private var resumeTask: Task<Void, Never>?

    private static let autoResumeDelay: UInt64 = 2_500_000_000

    init(lyrics: String, ownerID: UInt64) {
        self.timeline = LyricsTimeline(lyrics: lyrics)
        self.ownerID = ownerID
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
                                hitKey: LyricTextHitKey(owner: ownerID, line: line.id),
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
                    let target = updateActiveLine(animated: false)
                        ?? activeLineIndex
                        ?? timeline.lines.first?.id
                    if let target {
                        DispatchQueue.main.async {
                            scrollToLine(target, proxy: scrollProxy, animated: false)
                        }
                    }
                }
                .onDisappear {
                    resumeTask?.cancel()
                    resumeTask = nil
                }
                .onChange(of: activeLineIndex) { _, newValue in
                    guard followPlayback, let newValue else { return }
                    scrollToLine(newValue, proxy: scrollProxy, animated: clockState.animateNextScroll)
                }
                .onChange(of: scrollRequest) { _, _ in
                    guard followPlayback, let target = activeLineIndex ?? timeline.lines.first?.id else { return }
                    scrollToLine(target, proxy: scrollProxy, animated: true)
                }
                .onChange(of: player.seekRevision) { _, _ in
                    resumeTask?.cancel()
                    resumeTask = nil
                    hasPendingResume = false
                    followPlayback = true
                    clockState.animateNextScroll = false
                    let target = updateActiveLine(animated: false)
                        ?? activeLineIndex
                        ?? timeline.lines.first?.id
                    if let target {
                        scrollToLine(target, proxy: scrollProxy, animated: false)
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

    private func scrollToLine(_ line: Int, proxy: ScrollViewProxy, animated: Bool) {
        clockState.scrollGeneration &+= 1
        let generation = clockState.scrollGeneration

        if animated {
            withAnimation(.easeInOut(duration: 0.32)) {
                proxy.scrollTo(line, anchor: .center)
            }
            return
        }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            proxy.scrollTo(line, anchor: .center)
        }

        // LazyVStack estimates offscreen row heights, so confirm the jump after
        // layout. Generation guards keep an older retry from overriding a newer
        // target (which previously left the view 1-2 lines behind after seeking).
        DispatchQueue.main.async {
            guard clockState.scrollGeneration == generation else { return }
            proxy.scrollTo(line, anchor: .center)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            guard clockState.scrollGeneration == generation else { return }
            proxy.scrollTo(line, anchor: .center)
        }
    }

    @discardableResult
    private func updateActiveLine(animated: Bool) -> Int? {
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
        guard nextIndex != activeLineIndex else { return nextIndex }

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
        return nextIndex
    }
}

private struct LyricLineRow: View {
    let hitKey: LyricTextHitKey
    let text: String
    let isActive: Bool
    let isPast: Bool

    var body: some View {
        Text(text)
            .font(Theme.font(22, weight: .semibold))
            .foregroundStyle(
                Color.white.opacity(isActive ? 1.0 : (isPast ? 0.34 : 0.56))
            )
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { rect in
                LyricTextHitRegistry.shared.update(hitKey, rect: rect)
            }
            .frame(maxWidth: .infinity)
            .scaleEffect(isActive ? 1.06 : 1.0)
            .shadow(color: Color.black.opacity(isActive ? 0.45 : 0.28), radius: 6, x: 0, y: 1)
            .animation(.easeInOut(duration: 0.25), value: isActive)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .onDisappear {
                LyricTextHitRegistry.shared.remove(hitKey)
            }
    }
}
