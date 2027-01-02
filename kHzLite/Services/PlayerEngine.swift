import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit

enum RepeatMode: String {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var symbolName: String {
        self == .one ? "repeat.1" : "repeat"
    }

    var isEnabled: Bool { self != .off }

    var title: String {
        switch self {
        case .off: return "Off"
        case .all: return "All"
        case .one: return "One"
        }
    }

    var accessibilityLabel: String {
        "Repeat \(title.lowercased())"
    }

    var nativeMode: MPMusicRepeatMode {
        switch self {
        case .off: return .none
        case .all: return .all
        case .one: return .one
        }
    }
}

/// Plays songs straight from the user's Apple Music library using the app-scoped
/// MediaPlayer (`applicationMusicPlayer`), so DRM-protected Apple Music tracks stream
/// correctly and keep playing when the user switches to another app. Because the
/// playback session belongs to Stash instead of the Music app, tapping the system
/// Now Playing card returns to this app rather than opening Apple Music.
@Observable
final class PlayerEngine {
    // MARK: Public state

    private(set) var currentSong: Song?
    private(set) var queue: [Song] = []
    private(set) var originalQueue: [Song] = []
    private(set) var currentIndex: Int = 0
    private(set) var isPlaying: Bool = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var lyricElapsed: TimeInterval = 0
    private(set) var seekRevision: Int = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isShuffled: Bool = false
    private(set) var repeatMode: RepeatMode = .off
    private(set) var errorMessage: String?

    // MARK: Derived state

    var upNext: [Song] {
        guard queue.indices.contains(currentIndex) else { return [] }
        return Array(queue.dropFirst(currentIndex + 1))
    }

    var hasPrevious: Bool {
        currentSong != nil
    }

    var canGoNext: Bool {
        guard currentSong != nil, queue.count > 1 else { return false }
        if isShuffled { return true }
        if currentIndex + 1 < queue.count { return true }
        return repeatMode == .all
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    /// High-frequency playback clock for lyric timing, driven by AVPlayer's
    /// periodic time observer and explicit seek targets.
    func refreshPlaybackClock() {
        guard isCustomQueueActive, currentSong?.usesAVPlayer == true else { return }
        let actual = localPlayer.currentItem?.currentTime().seconds ?? .nan
        let resolved = resolveLocalLyricTime(actual)
        if abs(resolved - lyricElapsed) > 0.001 {
            lyricElapsed = resolved
        }
        if abs(resolved - currentTime) > 0.02 {
            currentTime = resolved
        }
    }

    private func handleLocalPeriodicTime(_ seconds: TimeInterval) {
        guard isCustomQueueActive, currentSong?.usesAVPlayer == true else { return }
        let actual: TimeInterval
        if let itemSeconds = localPlayer.currentItem?.currentTime().seconds, itemSeconds.isFinite {
            actual = itemSeconds
        } else {
            actual = seconds
        }
        let resolved = resolveLocalLyricTime(actual)
        if abs(resolved - lyricElapsed) > 0.001 {
            lyricElapsed = resolved
        }
    }

    /// Updates the lyrics clock while the scrubber is being dragged without moving
    /// audio playback until the drag ends.
    func previewSeek(to seconds: TimeInterval) {
        guard currentSong != nil else { return }
        let upperBound = duration > 0 ? duration : max(0, seconds)
        let clamped = min(max(seconds, 0), upperBound)
        seekPreviewTarget = clamped
        if abs(clamped - lyricElapsed) > 0.001 {
            lyricElapsed = clamped
        }
    }

    func clearSeekPreview() {
        seekPreviewTarget = nil
    }

    private func resolveLocalLyricTime(_ actual: TimeInterval) -> TimeInterval {
        if let preview = seekPreviewTarget {
            return clampedPlaybackTime(preview)
        }
        let now = Date()
        if let target = localSeekTarget {
            let elapsed = now.timeIntervalSince(localSeekStartedAt)
            let actualValid = actual.isFinite
            if actualValid, abs(actual - target) < 0.35 {
                localSeekTarget = nil
                return clampedPlaybackTime(actual)
            }
            // Don't let a slow or failed seek keep the lyrics clock pinned to the
            // requested target for long; adopt the real playback time quickly.
            if elapsed > 1.0 {
                localSeekTarget = nil
                return clampedPlaybackTime(actualValid ? actual : target)
            }
            return clampedPlaybackTime(target)
        }
        return actual.isFinite ? clampedPlaybackTime(actual) : clampedPlaybackTime(currentTime)
    }

    private func clampedPlaybackTime(_ seconds: TimeInterval) -> TimeInterval {
        let upperBound = max(duration, 0)
        if upperBound > 0 {
            return min(max(0, seconds), upperBound)
        }
        return max(0, seconds)
    }

    // MARK: Private state

    private let player = MPMusicPlayerController.applicationMusicPlayer
    private let localPlayer = AVPlayer()
    private let audioSessionQueue = DispatchQueue(label: "com.khzlite.audiosession", qos: .userInitiated)
    private var nowPlayingObserver: NSObjectProtocol?
    private var playbackStateObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var localEndObserver: NSObjectProtocol?
    private var progressTimer: Timer?
    @ObservationIgnored private var lastPersistDate = Date.distantPast
    @ObservationIgnored private var didAttemptRestore = false
    @ObservationIgnored private var didFinishQueue = false
    @ObservationIgnored private var appleQueueStarted = false
    @ObservationIgnored private var seekSettleUntil = Date.distantPast
    @ObservationIgnored private var localSeekTarget: TimeInterval?
    @ObservationIgnored private var localSeekStartedAt = Date.distantPast
    @ObservationIgnored private var localSeekToken = 0
    @ObservationIgnored private var seekPreviewTarget: TimeInterval?
    @ObservationIgnored private var localItemStatusObservation: NSKeyValueObservation?
    private var localTimeObserver: Any?
    private var foregroundObserver: NSObjectProtocol?
    private static let lastSongIDKey = "stash.player.lastSongID.v1"
    private static let lastSongSourceKey = "stash.player.lastSource.v1"
    private static let lastPositionKey = "stash.player.lastPosition.v1"
    private static let shuffleModeKey = "stash.player.shuffleEnabled.v1"
    private static let repeatModeKey = "stash.player.repeatMode.v1"
    // Queues containing app-folder files are managed manually so local AVPlayer
    // tracks and Apple Music tracks can advance through the same queue. Apple-only
    // queues keep using the system player's native queue, shuffle and repeat.
    @ObservationIgnored private var isCustomQueueActive = false
    @ObservationIgnored private var customAppleStarted = false
    @ObservationIgnored private var remoteCommandTargets: [(command: MPRemoteCommand, token: Any)] = []
    // Optimistic play/pause state while the system player catches up.
    @ObservationIgnored private var playbackIntent: Bool?
    @ObservationIgnored private var playbackIntentAt = Date.distantPast
    @ObservationIgnored private var playbackCommandToken = 0
    // While rebuilding the system queue, ignore stale now-playing notifications that
    // still report the previous track (otherwise the old artwork flashes back briefly).
    @ObservationIgnored private var staleItemID: MPMediaEntityPersistentID?
    @ObservationIgnored private var staleItemDeadline = Date.distantPast
    // After rebuilding the queue, the system player can briefly report the previous
    // track's playback time (or the old now-playing item). Ignore time updates until
    // the new queue has settled so the scrubber starts at the new song's position.
    @ObservationIgnored private var ignorePlaybackTimeUntil = Date.distantPast

    // MARK: Lifecycle

    init() {
        let defaults = UserDefaults.standard
        self.isShuffled = defaults.bool(forKey: Self.shuffleModeKey)
        if let rawRepeat = defaults.string(forKey: Self.repeatModeKey),
           let savedRepeat = RepeatMode(rawValue: rawRepeat) {
            self.repeatMode = savedRepeat
        }
        configureAudioSession()

        let center = NotificationCenter.default
        localTimeObserver = localPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { [weak self] time in
            self?.handleLocalPeriodicTime(time.seconds)
        }
        foregroundObserver = center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshPlaybackClock()
        }
        nowPlayingObserver = center.addObserver(
            forName: .MPMusicPlayerControllerNowPlayingItemDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncNowPlayingItem()
        }

        playbackStateObserver = center.addObserver(
            forName: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncPlaybackState()
        }

        // Best-effort stop when the app is terminated cleanly; switching apps keeps playing.
        terminateObserver = center.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pause()
        }

        backgroundObserver = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.persistPlaybackState(force: true)
        }

        localEndObserver = center.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, self.isCustomQueueActive, self.currentSong?.usesAVPlayer == true,
                  let item = notification.object as? AVPlayerItem,
                  item === self.localPlayer.currentItem else { return }
            self.handleTrackFinished()
        }

        player.beginGeneratingPlaybackNotifications()
        player.shuffleMode = isShuffled ? .songs : .off
        player.repeatMode = repeatMode.nativeMode

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    deinit {
        progressTimer?.invalidate()
        if let localTimeObserver {
            localPlayer.removeTimeObserver(localTimeObserver)
        }
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        if let nowPlayingObserver {
            NotificationCenter.default.removeObserver(nowPlayingObserver)
        }
        if let playbackStateObserver {
            NotificationCenter.default.removeObserver(playbackStateObserver)
        }
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
        if let localEndObserver {
            NotificationCenter.default.removeObserver(localEndObserver)
        }
        localItemStatusObservation?.invalidate()
        removeLocalRemoteCommands()
        player.endGeneratingPlaybackNotifications()
    }

    // MARK: Playback commands

    /// Plays `song` in the context of `collection`, preserving the collection's order.
    func play(_ song: Song, from collection: [Song]? = nil) {
        let source: [Song]
        if let collection, !collection.isEmpty {
            source = collection
        } else {
            source = [song]
        }

        guard let index = source.firstIndex(where: { $0.id == song.id }) else {
            playAll([song])
            return
        }

        originalQueue = source
        if isShuffled, source.contains(where: { $0.usesAVPlayer }) {
            let current = source[index]
            let rest = source.filter { $0.id != current.id }.shuffled()
            queue = [current] + rest
            startQueue(songs: queue, startAt: 0, autoplay: true)
            return
        }
        queue = source
        startQueue(songs: source, startAt: index, autoplay: true)
    }

    /// Replaces the queue and starts from the top. Shuffle/repeat preferences persist
    /// across queues and launches; Shuffle All explicitly enables shuffle.
    func playAll(_ songs: [Song], shuffled: Bool = false) {
        guard !songs.isEmpty else { return }

        originalQueue = songs
        if shuffled {
            isShuffled = true
            persistPlaybackModes()
        }
        if isShuffled, songs.contains(where: { $0.usesAVPlayer }) {
            let shuffledSongs = songs.shuffled()
            queue = shuffledSongs
            startQueue(songs: shuffledSongs, startAt: 0, autoplay: true)
            return
        }
        queue = songs
        startQueue(songs: songs, startAt: 0, autoplay: true)
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        guard currentSong != nil else { return }
        playbackCommandToken += 1
        playbackIntent = false
        playbackIntentAt = Date()
        isPlaying = false
        if isCustomQueueActive {
            if currentSong?.usesAVPlayer == true {
                localPlayer.pause()
                updateLocalNowPlayingPlaybackState()
            } else {
                player.pause()
            }
        } else {
            player.pause()
        }
        persistPlaybackState(force: true)
    }

    func resume() {
        guard currentSong != nil else { return }
        if isAtEndOfPlayback {
            replayCurrentTrack()
            return
        }
        playbackCommandToken += 1
        let token = playbackCommandToken
        playbackIntent = true
        playbackIntentAt = Date()
        // Update the button immediately; audio-session activation and player.play()
        // continue asynchronously so the tap never waits on system audio setup.
        isPlaying = true
        if isCustomQueueActive {
            if currentSong?.usesAVPlayer == true {
                audioSessionQueue.async { [weak self] in
                    guard let self else { return }
                    self.activateAudioSession()
                    DispatchQueue.main.async {
                        guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                        self.localPlayer.play()
                        self.updateLocalNowPlayingPlaybackState()
                    }
                }
            } else {
                audioSessionQueue.async { [weak self] in
                    guard let self else { return }
                    self.activateAudioSession()
                    DispatchQueue.main.async {
                        guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                        self.player.play()
                    }
                }
            }
            return
        }
        audioSessionQueue.async { [weak self] in
            guard let self else { return }
            self.activateAudioSession()
            DispatchQueue.main.async {
                guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                self.player.play()
            }
        }
    }

    func next() {
        guard currentSong != nil, !queue.isEmpty else { return }

        if isCustomQueueActive {
            if currentIndex + 1 < queue.count {
                startCustomQueue(songs: queue, startAt: currentIndex + 1, autoplay: true)
            } else if repeatMode == .all || isShuffled {
                startCustomQueue(songs: queue, startAt: 0, autoplay: true)
            }
            return
        }

        if isShuffled {
            // The system player owns the shuffled order and repeat handling.
            player.skipToNextItem()
        } else if currentIndex + 1 < queue.count {
            player.skipToNextItem()
        } else if repeatMode == .all {
            startQueue(songs: queue, startAt: 0, autoplay: true)
        }
    }

    func previous() {
        guard currentSong != nil else { return }

        if isCustomQueueActive {
            if currentTime > 3.0 {
                seek(to: 0)
            } else if currentIndex > 0 {
                startCustomQueue(songs: queue, startAt: currentIndex - 1, autoplay: true)
            } else {
                seek(to: 0)
            }
            return
        }

        if currentTime > 3.0 {
            seek(to: 0)
        } else if isShuffled || currentIndex > 0 {
            player.skipToPreviousItem()
        } else {
            seek(to: 0)
        }
    }

    func seek(to seconds: TimeInterval) {
        guard currentSong != nil else { return }
        let upperBound = duration > 0 ? duration : max(0, seconds)
        let clamped = min(max(seconds, 0), upperBound)
        seekPreviewTarget = nil
        currentTime = clamped
        lyricElapsed = clamped
        seekRevision &+= 1
        seekSettleUntil = Date().addingTimeInterval(0.5)
        if isCustomQueueActive {
            if currentSong?.usesAVPlayer == true {
                seekLocalPlayer(to: clamped)
                updateLocalNowPlayingPlaybackState()
            } else {
                player.currentPlaybackTime = clamped
            }
        } else {
            player.currentPlaybackTime = clamped
        }
        if clamped < max(duration - 0.2, 0) {
            didFinishQueue = false
        }
        persistPlaybackState(force: true)
    }

    private func seekLocalPlayer(to seconds: TimeInterval) {
        localSeekToken += 1
        let token = localSeekToken
        localSeekTarget = seconds
        localSeekStartedAt = Date()
        seekSettleUntil = Date().addingTimeInterval(0.5)
        lyricElapsed = clampedPlaybackTime(seconds)
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        localPlayer.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] finished in
            DispatchQueue.main.async {
                guard let self, self.localSeekToken == token else { return }
                self.localSeekTarget = nil
                let actual = self.localPlayer.currentItem?.currentTime().seconds ?? .nan
                let resolved: TimeInterval
                if finished, actual.isFinite {
                    resolved = self.clampedPlaybackTime(actual)
                } else if actual.isFinite {
                    resolved = self.clampedPlaybackTime(actual)
                } else {
                    resolved = self.clampedPlaybackTime(seconds)
                }
                self.lyricElapsed = resolved
                if abs(resolved - self.currentTime) > 0.02 {
                    self.currentTime = resolved
                }
            }
        }
    }

    /// Jumps directly to an index in the active playback queue.
    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        startQueue(songs: queue, startAt: index, autoplay: true)
    }

    func toggleShuffle() {
        isShuffled.toggle()
        persistPlaybackModes()

        guard let current = currentSong else { return }
        if isShuffled {
            let rest = originalQueue.filter { $0.id != current.id }.shuffled()
            queue = [current] + rest
        } else {
            queue = originalQueue
        }
        currentIndex = queue.firstIndex(where: { $0.id == current.id }) ?? 0

        if !isCustomQueueActive {
            // Toggle the system player's own shuffle mode. Unlike rebuilding the queue,
            // this never stops or reloads the current track, so playback is seamless.
            player.shuffleMode = isShuffled ? .songs : .off
        }
    }

    func cycleRepeatMode() {
        let wasAtEnd = isAtEndOfPlayback
        repeatMode = repeatMode.next
        persistPlaybackModes()
        player.repeatMode = isCustomQueueActive ? .none : repeatMode.nativeMode

        // If playback already stopped at the end of the queue, enabling repeat all
        // should wrap back to the first track and start playing immediately.
        if wasAtEnd, repeatMode == .all, currentSong != nil, !queue.isEmpty {
            restartQueueFromStart()
        }
    }

    private var isAtEndOfPlayback: Bool {
        if didFinishQueue { return true }
        guard currentSong != nil, !isCustomQueueActive else { return false }
        guard !isShuffled, repeatMode == .off, playbackIntent == nil else { return false }
        guard currentIndex + 1 >= queue.count else { return false }
        let nearEnd = currentTime >= max(duration - 0.35, 0)
        return nearEnd && player.playbackState != .playing
    }

    private func replayCurrentTrack() {
        guard let song = currentSong else { return }
        didFinishQueue = false
        appleQueueStarted = false
        let songs = queue.isEmpty ? [song] : queue
        let index = songs.indices.contains(currentIndex) && songs[currentIndex].id == song.id
            ? currentIndex
            : (songs.firstIndex(where: { $0.id == song.id }) ?? 0)
        startQueue(songs: songs, startAt: index, autoplay: true)
    }

    private func restartQueueFromStart() {
        guard !queue.isEmpty else { return }
        didFinishQueue = false
        appleQueueStarted = false
        startQueue(songs: queue, startAt: 0, autoplay: true)
    }

    // MARK: Queue editing

    func playNext(_ song: Song) {
        guard currentSong != nil, !queue.isEmpty else {
            playAll([song])
            return
        }

        let insertionIndex = min(currentIndex + 1, queue.count)
        queue.insert(song, at: insertionIndex)
        if isShuffled {
            originalQueue.append(song)
        } else {
            originalQueue.insert(song, at: min(insertionIndex, originalQueue.count))
        }

        if isCustomQueueActive {
            return
        }

        if song.usesAVPlayer {
            promoteCurrentQueueToCustom()
            return
        }

        guard let mediaItem = song.mediaItem else { return }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(
            itemCollection: MPMediaItemCollection(items: [mediaItem])
        )
        player.prepend(descriptor)
    }

    func addToQueue(_ song: Song) {
        guard currentSong != nil, !queue.isEmpty else {
            playAll([song])
            return
        }

        queue.append(song)
        originalQueue.append(song)

        if isCustomQueueActive {
            return
        }

        if song.usesAVPlayer {
            promoteCurrentQueueToCustom()
            return
        }

        guard let mediaItem = song.mediaItem else { return }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(
            itemCollection: MPMediaItemCollection(items: [mediaItem])
        )
        player.append(descriptor)
    }

    /// Drops permanently deleted songs from the active queue. If the current
    /// song was deleted, playback is stopped and stale last-played state is cleared.
    func removeDeletedSongs(_ ids: Set<MPMediaEntityPersistentID>) {
        guard !ids.isEmpty else { return }
        originalQueue.removeAll { ids.contains($0.id) }
        queue.removeAll { ids.contains($0.id) }

        guard let current = currentSong else { return }
        if ids.contains(current.id) {
            stopForDeletedCurrentSong()
            return
        }
        if let index = queue.firstIndex(where: { $0.id == current.id }) {
            currentIndex = index
        } else {
            stopForDeletedCurrentSong()
        }
    }

    private func stopForDeletedCurrentSong() {
        playbackCommandToken += 1
        playbackIntent = nil
        isCustomQueueActive = false
        customAppleStarted = false
        appleQueueStarted = false
        didFinishQueue = false
        staleItemID = nil
        player.stop()
        localPlayer.pause()
        localPlayer.replaceCurrentItem(with: nil)
        removeLocalRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        queue = []
        originalQueue = []
        currentIndex = 0
        currentSong = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        localSeekToken += 1
        localSeekTarget = nil
        localSeekStartedAt = .distantPast
        localItemStatusObservation?.invalidate()
        localItemStatusObservation = nil
        seekPreviewTarget = nil
        lyricElapsed = 0
        errorMessage = nil
        clearPersistedPlaybackState()
    }

    /// Moves an Apple-only queue into the manual mixed-source engine after a folder
    /// song is added, keeping the current Apple Music item playing from its position.
    private func promoteCurrentQueueToCustom() {
        let resumeTime = currentTime
        let wasPlaying = isPlaying
        let index = queue.firstIndex(where: { $0.id == currentSong?.id }) ?? currentIndex
        currentIndex = index
        startCustomQueue(songs: queue, startAt: index, autoplay: wasPlaying, startTime: resumeTime)
    }

    // MARK: Core queue setup

    private func startQueue(songs: [Song], startAt index: Int, autoplay: Bool, startTime: TimeInterval = 0) {
        didFinishQueue = false
        appleQueueStarted = false
        seekSettleUntil = .distantPast
        seekPreviewTarget = nil
        localSeekToken += 1
        localSeekTarget = nil
        localSeekStartedAt = .distantPast
        localItemStatusObservation?.invalidate()
        localItemStatusObservation = nil
        lyricElapsed = clampedPlaybackTime(startTime)
        if songs.contains(where: { $0.usesAVPlayer }) {
            startCustomQueue(songs: songs, startAt: index, autoplay: autoplay, startTime: startTime)
            return
        }

        // Returning to an Apple-only queue: leave the manual mixed-source engine.
        isCustomQueueActive = false
        customAppleStarted = false
        localPlayer.pause()
        localPlayer.replaceCurrentItem(with: nil)
        removeLocalRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil

        let items = songs.compactMap(\.mediaItem)
        guard items.count == songs.count, items.indices.contains(index) else { return }

        let collection = MPMediaItemCollection(items: items)
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: collection)
        descriptor.startItem = items[index]

        player.stop()
        player.setQueue(with: descriptor)
        player.shuffleMode = isShuffled ? .songs : .off
        player.repeatMode = repeatMode.nativeMode

        let songDuration = songs[index].duration
        let upperBound = songDuration > 0.5 ? songDuration - 0.5 : max(0, startTime)
        let resumePosition = min(max(0, startTime), upperBound)

        let previousID = currentSong?.id
        queue = songs
        currentIndex = index
        currentSong = songs[index]
        duration = songDuration
        currentTime = resumePosition
        ignorePlaybackTimeUntil = Date().addingTimeInterval(0.6)
        errorMessage = nil
        persistPlaybackState(force: true)
        if let previousID, previousID != songs[index].id {
            staleItemID = previousID
            staleItemDeadline = Date().addingTimeInterval(2.0)
        } else {
            staleItemID = nil
        }
        preloadArtwork(for: songs[index])

        if resumePosition > 0 {
            player.currentPlaybackTime = resumePosition
        }

        if autoplay {
            playbackCommandToken += 1
            let token = playbackCommandToken
            playbackIntent = true
            playbackIntentAt = Date()
            isPlaying = true
            audioSessionQueue.async { [weak self] in
                guard let self else { return }
                self.activateAudioSession()
                DispatchQueue.main.async {
                    guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                    self.player.play()
                    if resumePosition > 0 {
                        self.player.currentPlaybackTime = resumePosition
                    }
                }
            }
        } else {
            playbackCommandToken += 1
            playbackIntent = nil
            isPlaying = false
            player.prepareToPlay { [weak self] _ in
                guard let self, resumePosition > 0 else { return }
                self.player.currentPlaybackTime = resumePosition
            }
        }
    }

    // MARK: Mixed-source / app-folder playback

    /// Manual queue engine used whenever the queue contains app-folder files. Local
    /// files play through AVPlayer; Apple Music items play one at a time through the
    /// app-scoped MediaPlayer so both sources can be interleaved in one queue.
    private func startCustomQueue(
        songs: [Song],
        startAt index: Int,
        autoplay: Bool,
        startTime: TimeInterval = 0
    ) {
        guard songs.indices.contains(index) else { return }

        isCustomQueueActive = true
        customAppleStarted = false
        didFinishQueue = false
        appleQueueStarted = false
        seekSettleUntil = .distantPast
        localSeekToken += 1
        localSeekTarget = nil
        localSeekStartedAt = .distantPast
        localItemStatusObservation?.invalidate()
        localItemStatusObservation = nil

        let song = songs[index]
        let songDuration = song.duration
        let upperBound = songDuration > 0.5 ? songDuration - 0.5 : max(0, startTime)
        let resumePosition = min(max(0, startTime), upperBound)

        queue = songs
        currentIndex = index
        currentSong = song
        duration = songDuration
        currentTime = resumePosition
        lyricElapsed = resumePosition
        seekPreviewTarget = nil
        errorMessage = nil
        staleItemID = nil
        persistPlaybackState(force: true)
        preloadArtwork(for: song)

        playbackCommandToken += 1
        let token = playbackCommandToken
        playbackIntent = autoplay ? true : nil
        playbackIntentAt = Date()
        isPlaying = autoplay

        player.stop()
        player.shuffleMode = .off
        player.repeatMode = .none
        localPlayer.pause()
        localPlayer.replaceCurrentItem(with: nil)

        if song.usesAVPlayer {
            startLocalSong(song, resumePosition: resumePosition, autoplay: autoplay, token: token)
        } else {
            startCustomAppleSong(song, resumePosition: resumePosition, autoplay: autoplay, token: token)
        }
    }

    private func startLocalSong(
        _ song: Song,
        resumePosition: TimeInterval,
        autoplay: Bool,
        token: Int
    ) {
        removeLocalRemoteCommands()
        if song.source == .folder {
            guard let url = song.fileURL, FileManager.default.fileExists(atPath: url.path) else {
                errorMessage = "Couldn't find this file in your Stash folder."
                isPlaying = false
                playbackIntent = nil
                return
            }
        }
        guard let url = song.fileURL else {
            errorMessage = "Couldn't load this song."
            isPlaying = false
            playbackIntent = nil
            return
        }

        localItemStatusObservation?.invalidate()
        localItemStatusObservation = nil
        let item = AVPlayerItem(url: url)
        localPlayer.replaceCurrentItem(with: item)
        lyricElapsed = clampedPlaybackTime(resumePosition)
        localSeekTarget = nil
        localSeekStartedAt = .distantPast
        installLocalRemoteCommandsIfNeeded()
        updateLocalNowPlayingInfo(for: song, elapsed: resumePosition, playing: autoplay)

        guard resumePosition > 0 else {
            beginLocalPlayback(autoplay: autoplay, token: token)
            return
        }

        // Seeking an AVPlayerItem before its asset is ready can fail silently and
        // leave the lyrics clock at the start of the track. Wait for readiness,
        // then seek to the restored position before starting playback.
        localSeekTarget = clampedPlaybackTime(resumePosition)
        localSeekStartedAt = Date()
        let preparedSeekToken = localSeekToken
        localItemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak item] observed, _ in
            guard let self, let item, observed === item else { return }
            guard item.status == .readyToPlay || item.status == .failed else { return }
            DispatchQueue.main.async {
                guard self.localSeekToken == preparedSeekToken,
                      self.localPlayer.currentItem === item else { return }
                self.localItemStatusObservation?.invalidate()
                self.localItemStatusObservation = nil
                guard item.status == .readyToPlay else {
                    self.localSeekTarget = nil
                    self.beginLocalPlayback(autoplay: autoplay, token: token)
                    return
                }
                self.seekLocalPlayer(to: resumePosition)
                self.beginLocalPlayback(autoplay: autoplay, token: token)
            }
        }
    }

    private func beginLocalPlayback(autoplay: Bool, token: Int) {
        guard autoplay else { return }
        audioSessionQueue.async { [weak self] in
            guard let self else { return }
            self.activateAudioSession()
            DispatchQueue.main.async {
                guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                self.localPlayer.play()
                self.updateLocalNowPlayingPlaybackState()
            }
        }
    }

    private func startCustomAppleSong(
        _ song: Song,
        resumePosition: TimeInterval,
        autoplay: Bool,
        token: Int
    ) {
        removeLocalRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        customAppleStarted = false

        guard let mediaItem = song.mediaItem else { return }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(
            itemCollection: MPMediaItemCollection(items: [mediaItem])
        )
        player.stop()
        player.setQueue(with: descriptor)
        player.shuffleMode = .off
        player.repeatMode = .none
        ignorePlaybackTimeUntil = Date().addingTimeInterval(0.6)

        if resumePosition > 0 {
            player.currentPlaybackTime = resumePosition
        }

        if autoplay {
            audioSessionQueue.async { [weak self] in
                guard let self else { return }
                self.activateAudioSession()
                DispatchQueue.main.async {
                    guard self.playbackCommandToken == token, self.playbackIntent == true else { return }
                    self.player.play()
                    if resumePosition > 0 {
                        self.player.currentPlaybackTime = resumePosition
                    }
                }
            }
        } else {
            isPlaying = false
            player.prepareToPlay { [weak self] _ in
                guard let self, resumePosition > 0 else { return }
                self.player.currentPlaybackTime = resumePosition
            }
        }
    }

    private func handleTrackFinished() {
        guard isCustomQueueActive, currentSong != nil, queue.indices.contains(currentIndex) else { return }

        if repeatMode == .one {
            startCustomQueue(songs: queue, startAt: currentIndex, autoplay: true)
            return
        }

        var nextIndex = currentIndex + 1
        if nextIndex >= queue.count {
            if repeatMode == .all || isShuffled {
                nextIndex = 0
            } else {
                isPlaying = false
                playbackIntent = nil
                didFinishQueue = true
                localPlayer.pause()
                player.pause()
                updateLocalNowPlayingPlaybackState()
                return
            }
        }
        startCustomQueue(songs: queue, startAt: nextIndex, autoplay: true)
    }

    // MARK: Local Now Playing / remote commands

    private func installLocalRemoteCommandsIfNeeded() {
        guard remoteCommandTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()

        func register(
            _ command: MPRemoteCommand,
            handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
        ) {
            let token = command.addTarget(handler: handler)
            remoteCommandTargets.append((command: command, token: token))
        }

        register(center.playCommand) { [weak self] _ in
            DispatchQueue.main.async { self?.resume() }
            return .success
        }
        register(center.pauseCommand) { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        register(center.togglePlayPauseCommand) { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlayPause() }
            return .success
        }
        register(center.nextTrackCommand) { [weak self] _ in
            DispatchQueue.main.async { self?.next() }
            return .success
        }
        register(center.previousTrackCommand) { [weak self] _ in
            DispatchQueue.main.async { self?.previous() }
            return .success
        }
        register(center.changePlaybackPositionCommand) { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            DispatchQueue.main.async { self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func removeLocalRemoteCommands() {
        for entry in remoteCommandTargets {
            entry.command.removeTarget(entry.token)
        }
        remoteCommandTargets.removeAll()
    }

    private func updateLocalNowPlayingInfo(for song: Song, elapsed: TimeInterval, playing: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artistName,
            MPMediaItemPropertyAlbumTitle: song.albumTitle,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        if let image = localArtworkImage(for: song) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func localArtworkImage(for song: Song) -> UIImage? {
        if let data = song.localArtworkData, let image = UIImage(data: data) {
            return image
        }
        if let url = song.localArtworkFileURL {
            if let image = ArtworkLoader.shared.cachedImage(
                localFileURL: url,
                id: song.id,
                pixelSize: 2200
            ) {
                return image
            }
            if url.isFileURL, let image = UIImage(contentsOfFile: url.path) {
                return image
            }
        }
        return nil
    }

    private func updateLocalNowPlayingPlaybackState() {
        guard isCustomQueueActive, currentSong?.usesAVPlayer == true else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        info[MPMediaItemPropertyPlaybackDuration] = duration
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Playback persistence

    private func persistPlaybackModes() {
        let defaults = UserDefaults.standard
        defaults.set(isShuffled, forKey: Self.shuffleModeKey)
        defaults.set(repeatMode.rawValue, forKey: Self.repeatModeKey)
    }

    private func persistPlaybackState(force: Bool = false) {
        guard let song = currentSong else { return }
        let now = Date()
        if !force, now.timeIntervalSince(lastPersistDate) < 0.8 { return }
        lastPersistDate = now

        let defaults = UserDefaults.standard
        defaults.set(String(song.id), forKey: Self.lastSongIDKey)
        defaults.set(song.source.rawValue, forKey: Self.lastSongSourceKey)
        let safeTime = livePlaybackPosition()
        defaults.set(safeTime, forKey: Self.lastPositionKey)
    }

    private func livePlaybackPosition() -> TimeInterval {
        if isCustomQueueActive {
            if currentSong?.usesAVPlayer == true {
                if let item = localPlayer.currentItem, item.status == .readyToPlay {
                    let seconds = item.currentTime().seconds
                    if seconds.isFinite {
                        return clampedPlaybackTime(seconds)
                    }
                }
            } else {
                let seconds = player.currentPlaybackTime
                if seconds.isFinite,
                   player.nowPlayingItem?.persistentID == currentSong?.id {
                    return clampedPlaybackTime(seconds)
                }
            }
        } else {
            let seconds = player.currentPlaybackTime
            if seconds.isFinite,
               Date() >= ignorePlaybackTimeUntil,
               player.nowPlayingItem?.persistentID == currentSong?.id {
                return clampedPlaybackTime(seconds)
            }
        }
        return currentTime.isFinite ? max(0, currentTime) : 0
    }

    private func clearPersistedPlaybackState() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.lastSongIDKey)
        defaults.removeObject(forKey: Self.lastSongSourceKey)
        defaults.removeObject(forKey: Self.lastPositionKey)
        lastPersistDate = .distantPast
    }

    private func loadPersistedPlaybackState() -> (
        id: MPMediaEntityPersistentID,
        source: SongSource,
        position: TimeInterval
    )? {
        let defaults = UserDefaults.standard
        guard let idString = defaults.string(forKey: Self.lastSongIDKey),
              let id = UInt64(idString),
              let sourceString = defaults.string(forKey: Self.lastSongSourceKey),
              let source = SongSource(rawValue: sourceString) else {
            return nil
        }
        let position = defaults.double(forKey: Self.lastPositionKey)
        return (id: id, source: source, position: position.isFinite ? max(0, position) : 0)
    }

    /// Restores the last played song and position once the library has loaded.
    /// Missing or deleted songs are ignored safely and their stale state is cleared.
    func restoreLastPlaybackIfNeeded(from library: LibraryStore) {
        guard !didAttemptRestore else { return }
        guard currentSong == nil else {
            didAttemptRestore = true
            return
        }
        guard library.hasLoaded else { return }
        guard let saved = loadPersistedPlaybackState() else {
            didAttemptRestore = true
            return
        }

        guard let song = library.song(withID: saved.id), song.source == saved.source else {
            // If the source is disabled or Apple Music hasn't loaded yet, keep the
            // saved state so a later load/source enable can still restore it.
            let sourceUnavailable: Bool
            switch saved.source {
            case .appleMusic:
                sourceUnavailable = !library.isAppleMusicSourceEnabled || library.accessState != .authorized
            case .folder:
                sourceUnavailable = !library.isFolderSourceEnabled
            case .navidrome:
                sourceUnavailable = !library.isNavidromeSourceEnabled
            case .jellyfin:
                sourceUnavailable = !library.isJellyfinSourceEnabled
            }
            if sourceUnavailable { return }

            // The source is enabled and loaded, so the song was removed.
            clearPersistedPlaybackState()
            didAttemptRestore = true
            return
        }

        guard song.duration > 0.1 else {
            clearPersistedPlaybackState()
            didAttemptRestore = true
            return
        }

        if song.source == .folder {
            guard let url = song.fileURL, FileManager.default.fileExists(atPath: url.path) else {
                clearPersistedPlaybackState()
                didAttemptRestore = true
                return
            }
        } else if song.source.isRemoteServer, song.fileURL == nil {
            clearPersistedPlaybackState()
            didAttemptRestore = true
            return
        }

        let upperBound = max(song.duration - 0.25, 0)
        let restoredPosition = min(max(0, saved.position), upperBound)
        didAttemptRestore = true

        if song.usesAVPlayer {
            startCustomQueue(songs: [song], startAt: 0, autoplay: false, startTime: restoredPosition)
        } else {
            startQueue(songs: [song], startAt: 0, autoplay: false, startTime: restoredPosition)
        }
    }

    // MARK: Synchronization

    private func configureAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
    }

    private func activateAudioSession() {
        configureAudioSession()
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Keeps the optimistic play/pause button state while the system player is still
    /// reporting the old state, then adopts the real state once it matches or times out.
    private func reconcilePlaybackState(_ actual: Bool) {
        if let intent = playbackIntent {
            if actual == intent || Date().timeIntervalSince(playbackIntentAt) > 2.0 {
                playbackIntent = nil
                if isPlaying != actual {
                    isPlaying = actual
                }
            }
        } else if isPlaying != actual {
            isPlaying = actual
        }
    }

    private func tick() {
        guard currentSong != nil else { return }

        if isCustomQueueActive {
            if currentSong?.usesAVPlayer == true {
                if Date() >= seekSettleUntil {
                    let actual = localPlayer.currentItem?.currentTime().seconds ?? .nan
                    let resolved = resolveLocalLyricTime(actual)
                    if resolved.isFinite, abs(resolved - currentTime) > 0.02 {
                        currentTime = resolved
                    }
                }
            } else {
                if Date() >= ignorePlaybackTimeUntil, Date() >= seekSettleUntil,
                   let item = player.nowPlayingItem,
                   item.persistentID == currentSong?.id {
                    let playbackTime = player.currentPlaybackTime
                    if playbackTime.isFinite {
                        currentTime = min(max(0, playbackTime), max(duration, 0))
                    }
                }

                if player.playbackState == .playing {
                    customAppleStarted = true
                } else if customAppleStarted, Date() >= ignorePlaybackTimeUntil {
                    let reachedEnd = player.playbackState == .stopped
                        || (player.playbackState == .paused && isPlaying && currentTime >= max(duration - 0.25, 0))
                    if reachedEnd {
                        customAppleStarted = false
                        handleTrackFinished()
                        return
                    }
                }
            }
            persistPlaybackState()
            return
        }

        if let item = player.nowPlayingItem, item.persistentID != currentSong?.id {
            syncNowPlayingItem()
        }

        if Date() >= ignorePlaybackTimeUntil, Date() >= seekSettleUntil,
           let item = player.nowPlayingItem,
           item.persistentID == currentSong?.id {
            let playbackTime = player.currentPlaybackTime
            if playbackTime.isFinite {
                currentTime = min(max(0, playbackTime), max(duration, 0))
            }
        }

        reconcilePlaybackState(player.playbackState == .playing)
        if player.playbackState == .playing {
            appleQueueStarted = true
            didFinishQueue = false
        } else if appleQueueStarted, player.playbackState == .stopped {
            appleQueueStarted = false
            didFinishQueue = true
        }
        persistPlaybackState()
    }

    /// Decodes the high-resolution Now Playing artwork ahead of time so presenting the
    /// player never waits on artwork rendering, keeping the zoom transition smooth.
    private func preloadArtwork(for song: Song) {
        if song.source == .appleMusic, let item = song.mediaItem {
            Task(priority: .userInitiated) {
                await ArtworkLoader.shared.prewarm(items: [item], sizes: [110, 2200])
            }
            return
        }
        if let url = song.localArtworkFileURL {
            Task(priority: .userInitiated) {
                await ArtworkLoader.shared.prewarmLocalFiles([(url: url, id: song.id)], sizes: [110, 2200])
            }
        } else if let data = song.localArtworkData {
            Task(priority: .userInitiated) {
                _ = await ArtworkLoader.shared.image(localData: data, id: song.id, pixelSize: 110)
                _ = await ArtworkLoader.shared.image(localData: data, id: song.id, pixelSize: 2200)
            }
        }
    }

    private func syncNowPlayingItem() {
        guard !isCustomQueueActive else { return }
        guard let item = player.nowPlayingItem else { return }

        // Ignore stale callbacks from the track that was playing before a queue
        // rebuild (e.g. pressing Next on the last track with Repeat All).
        if let staleItemID {
            if Date() < staleItemDeadline {
                if item.persistentID == staleItemID {
                    return
                }
            }
            self.staleItemID = nil
        }
        if let currentID = currentSong?.id,
           item.persistentID != currentID,
           Date() < ignorePlaybackTimeUntil {
            return
        }

        let song = Song(mediaItem: item)
        let isNewSong = currentSong?.id != song.id
        currentSong = song
        duration = max(song.duration, 0.01)
        if isNewSong {
            currentTime = 0
            ignorePlaybackTimeUntil = max(ignorePlaybackTimeUntil, Date().addingTimeInterval(0.3))
            preloadArtwork(for: song)
        } else if Date() >= ignorePlaybackTimeUntil {
            let playbackTime = player.currentPlaybackTime
            if playbackTime.isFinite {
                currentTime = min(max(0, playbackTime), max(duration, 0))
            }
        }

        if let index = queue.firstIndex(where: { $0.id == song.id }) {
            currentIndex = index
        } else {
            queue.append(song)
            originalQueue.append(song)
            currentIndex = queue.count - 1
        }
        persistPlaybackState(force: true)
    }

    private func syncPlaybackState() {
        guard !isCustomQueueActive else { return }
        if let item = player.nowPlayingItem, item.persistentID != currentSong?.id {
            syncNowPlayingItem()
        }
        reconcilePlaybackState(player.playbackState == .playing)
        if Date() >= ignorePlaybackTimeUntil,
           let item = player.nowPlayingItem,
           item.persistentID == currentSong?.id {
            let playbackTime = player.currentPlaybackTime
            if playbackTime.isFinite {
                currentTime = min(max(0, playbackTime), max(duration, 0))
            }
        }
    }
}
