import AVFoundation
import CoreMedia
import Foundation
import MediaPlayer
import Observation
import UIKit

private struct CustomPlaylistRecord: Codable {
    var id: String
    var title: String
    var songIDs: [String]
    var createdAt: Date
    var coverFileName: String?
}

/// Observable wrapper around the user's music sources: the Apple Music library
/// (MediaPlayer framework) and audio files stored in the app's Documents folder.
@Observable
final class LibraryStore {
    enum AccessState: Equatable {
        case notDetermined
        case denied
        case restricted
        case authorized
    }

    // MARK: State

    private(set) var accessState: AccessState
    private(set) var isAppleMusicSourceEnabled: Bool
    private(set) var isFolderSourceEnabled: Bool
    private(set) var isNavidromeSourceEnabled: Bool
    private(set) var isJellyfinSourceEnabled: Bool
    private var appleMusicSongs: [Song] = []
    private var appleMusicAlbums: [Album] = []
    private var appleMusicPlaylists: [Playlist] = []
    private var appleMusicRecentlyAddedSongs: [Song] = []
    private var appleMusicRecentlyAddedAlbums: [Album] = []
    private var folderSongs: [Song] = []
    private var folderAlbums: [Album] = []
    private var folderRecentlyAddedSongs: [Song] = []
    private var folderRecentlyAddedAlbums: [Album] = []
    @ObservationIgnored private var navidromeSongs: [Song] = []
    @ObservationIgnored private var navidromeAlbums: [Album] = []
    @ObservationIgnored private var navidromeRecentlyAddedSongs: [Song] = []
    @ObservationIgnored private var navidromeRecentlyAddedAlbums: [Album] = []
    @ObservationIgnored private var jellyfinSongs: [Song] = []
    @ObservationIgnored private var jellyfinAlbums: [Album] = []
    @ObservationIgnored private var jellyfinRecentlyAddedSongs: [Song] = []
    @ObservationIgnored private var jellyfinRecentlyAddedAlbums: [Album] = []
    @ObservationIgnored private var navidromeFetchTask: Task<Void, Never>?
    @ObservationIgnored private var jellyfinFetchTask: Task<Void, Never>?
    private(set) var songs: [Song] = []
    private(set) var albums: [Album] = []
    private(set) var artists: [Artist] = []
    private(set) var playlists: [Playlist] = []
    private(set) var recentlyAddedSongs: [Song] = []
    private(set) var recentlyAddedAlbums: [Album] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    private(set) var albumAnimationRevision = 0
    private(set) var loadGeneration = 0
    private(set) var errorMessage: String?

    var favoriteSongIDs: Set<MPMediaEntityPersistentID>
    private(set) var activeDownloadIDs: Set<MPMediaEntityPersistentID> = []
    private(set) var downloadedRemoteSongIDs: Set<MPMediaEntityPersistentID> = []

    // MARK: Derived

    /// True when the library is authorized, loaded, and contains at least one song.
    var isReady: Bool {
        accessState == .authorized && hasLoaded && !songs.isEmpty
    }

    var isEmpty: Bool { songs.isEmpty }

    var favoriteSongs: [Song] {
        songs
            .filter { favoriteSongIDs.contains($0.id) }
            .sorted { lhs, rhs in
                let byTitle = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                if byTitle == .orderedSame {
                    return lhs.artistName.localizedCaseInsensitiveCompare(rhs.artistName) == .orderedAscending
                }
                return byTitle == .orderedAscending
            }
    }

    var totalDuration: TimeInterval { songs.totalDuration }

    // MARK: Private

    private let defaults: UserDefaults
    private var customPlaylistRecords: [CustomPlaylistRecord] = []
    private static let favoritesKey = "khzLite.favoriteSongs.v2"
    private static let appleMusicSourceKey = "stash.library.appleMusicSourceEnabled.v1"
    private static let folderSourceKey = "stash.library.folderSourceEnabled.v1"
    private static let navidromeSourceKey = "stash.navidromeSourceEnabled.v1"
    private static let jellyfinSourceKey = "stash.jellyfinSourceEnabled.v1"
    private static let customPlaylistsKey = "stash.customPlaylists.v1"
    private static let remoteDownloadsKey = "stash.remoteDownloads.v1"
    @ObservationIgnored private var remoteDownloadRegistry: [String: String] = [:]
    private var libraryObserver: NSObjectProtocol?
    @ObservationIgnored private var reloadQueued = false
    @ObservationIgnored private var lastFolderRefresh = Date.distantPast
    @ObservationIgnored private var transferRefreshWorkItem: DispatchWorkItem?
    // O(1) lookup indexes rebuilt whenever the library loads.
    @ObservationIgnored private var albumsByID: [MPMediaEntityPersistentID: Album] = [:]
    @ObservationIgnored private var artistsByID: [MPMediaEntityPersistentID: Artist] = [:]
    @ObservationIgnored private var playlistsByID: [MPMediaEntityPersistentID: Playlist] = [:]

    // MARK: Lifecycle

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.accessState = Self.map(MPMediaLibrary.authorizationStatus())
        if defaults.object(forKey: Self.appleMusicSourceKey) == nil {
            self.isAppleMusicSourceEnabled = true
        } else {
            self.isAppleMusicSourceEnabled = defaults.bool(forKey: Self.appleMusicSourceKey)
        }
        if defaults.object(forKey: Self.folderSourceKey) == nil {
            self.isFolderSourceEnabled = true
        } else {
            self.isFolderSourceEnabled = defaults.bool(forKey: Self.folderSourceKey)
        }
        self.isNavidromeSourceEnabled = defaults.bool(forKey: Self.navidromeSourceKey)
        self.isJellyfinSourceEnabled = defaults.bool(forKey: Self.jellyfinSourceKey)
        let storedFavorites = defaults.stringArray(forKey: Self.favoritesKey) ?? []
        self.favoriteSongIDs = Set(storedFavorites.compactMap { UInt64($0) })
        if accessState == .denied || accessState == .restricted {
            self.isAppleMusicSourceEnabled = false
            defaults.set(false, forKey: Self.appleMusicSourceKey)
        }
        if let data = defaults.data(forKey: Self.customPlaylistsKey),
           let saved = try? JSONDecoder().decode([CustomPlaylistRecord].self, from: data) {
            self.customPlaylistRecords = saved
        }
        if let data = defaults.data(forKey: Self.remoteDownloadsKey),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            self.remoteDownloadRegistry = saved
            self.downloadedRemoteSongIDs = Set(saved.keys.compactMap(UInt64.init))
        }

        libraryObserver = NotificationCenter.default.addObserver(
            forName: .MPMediaLibraryDidChange,
            object: MPMediaLibrary.default(),
            queue: .main
        ) { [weak self] _ in
            guard let self, self.accessState == .authorized else { return }
            if self.isLoading {
                // Coalesce bursts of library-change notifications into one follow-up reload.
                self.reloadQueued = true
            } else {
                self.loadLibrary()
            }
        }

        MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()

        // Always load: the app folder is scanned even without Apple Music access.
        loadLibrary()
    }

    deinit {
        if let libraryObserver {
            NotificationCenter.default.removeObserver(libraryObserver)
        }
        MPMediaLibrary.default().endGeneratingLibraryChangeNotifications()
    }

    // MARK: Authorization

    /// Checks the current permission state and starts loading if access is allowed.
    func start() {
        let status = Self.map(MPMediaLibrary.authorizationStatus())
        if status != accessState {
            accessState = status
        }
        disableAppleMusicSourceIfAccessDenied()
        switch accessState {
        case .authorized:
            if !hasLoaded, !isLoading {
                loadLibrary()
            }
        case .notDetermined:
            requestAccess()
        case .denied, .restricted:
            break
        }
    }

    /// Called when the app returns to the foreground (e.g. back from Settings, Music
    /// or the Files app). Rescans folder files and refreshes Apple Music as needed.
    func handleBecomingActive() {
        let previousState = accessState
        let status = Self.map(MPMediaLibrary.authorizationStatus())
        if status != accessState {
            accessState = status
        }
        disableAppleMusicSourceIfAccessDenied()

        // Only refetch Apple Music when authorization changed or it has never loaded.
        if accessState == .authorized, (!hasLoaded || previousState != accessState) {
            if !isLoading {
                loadLibrary()
            }
            return
        }

        // Foreground checks use the incremental folder index and are throttled.
        let now = Date()
        guard now.timeIntervalSince(lastFolderRefresh) > 1.5 else { return }
        lastFolderRefresh = now
        refreshFolderLibrary()
    }

    func setAppleMusicSourceEnabled(_ enabled: Bool) {
        guard enabled != isAppleMusicSourceEnabled else { return }
        isAppleMusicSourceEnabled = enabled
        defaults.set(enabled, forKey: Self.appleMusicSourceKey)
        rebuildDerivedLibrary()
        loadGeneration += 1
        if enabled, accessState == .authorized, (!hasLoaded || appleMusicSongs.isEmpty), !isLoading {
            loadLibrary()
        }
    }

    /// Handles a user request to enable the Apple Music source. When permission is
    /// denied, the source stays off and the app's Settings page is opened instead.
    func requestEnableAppleMusicSource() {
        switch accessState {
        case .authorized:
            setAppleMusicSourceEnabled(true)
        case .notDetermined:
            if !isAppleMusicSourceEnabled {
                isAppleMusicSourceEnabled = true
                defaults.set(true, forKey: Self.appleMusicSourceKey)
                rebuildDerivedLibrary()
                loadGeneration += 1
            }
            requestAccess()
        case .denied, .restricted:
            disableAppleMusicSourceIfAccessDenied()
            openAppSettings()
        }
    }

    private func disableAppleMusicSourceIfAccessDenied() {
        guard accessState == .denied || accessState == .restricted,
              isAppleMusicSourceEnabled else { return }
        isAppleMusicSourceEnabled = false
        defaults.set(false, forKey: Self.appleMusicSourceKey)
        rebuildDerivedLibrary()
        loadGeneration += 1
    }

    private func openAppSettings() {
        Task { @MainActor in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }

    func setFolderSourceEnabled(_ enabled: Bool) {
        guard enabled != isFolderSourceEnabled else { return }
        isFolderSourceEnabled = enabled
        defaults.set(enabled, forKey: Self.folderSourceKey)
        rebuildDerivedLibrary()
        loadGeneration += 1
        if enabled, !isLoading {
            loadLibrary()
        }
    }

    func setNavidromeSourceEnabled(_ enabled: Bool) {
        guard enabled != isNavidromeSourceEnabled else { return }
        isNavidromeSourceEnabled = enabled
        defaults.set(enabled, forKey: Self.navidromeSourceKey)
        if enabled {
            rebuildDerivedLibrary()
            loadGeneration += 1
            refreshNavidromeSource()
        } else {
            navidromeFetchTask?.cancel()
            navidromeSongs = []
            navidromeAlbums = []
            navidromeRecentlyAddedSongs = []
            navidromeRecentlyAddedAlbums = []
            rebuildDerivedLibrary()
            loadGeneration += 1
        }
    }

    func setJellyfinSourceEnabled(_ enabled: Bool) {
        guard enabled != isJellyfinSourceEnabled else { return }
        isJellyfinSourceEnabled = enabled
        defaults.set(enabled, forKey: Self.jellyfinSourceKey)
        if enabled {
            rebuildDerivedLibrary()
            loadGeneration += 1
            refreshJellyfinSource()
        } else {
            jellyfinFetchTask?.cancel()
            jellyfinSongs = []
            jellyfinAlbums = []
            jellyfinRecentlyAddedSongs = []
            jellyfinRecentlyAddedAlbums = []
            rebuildDerivedLibrary()
            loadGeneration += 1
        }
    }

    func refreshRemoteSources() {
        refreshNavidromeSource()
        refreshJellyfinSource()
    }

    func refreshNavidromeSource() {
        navidromeFetchTask?.cancel()
        guard isNavidromeSourceEnabled else {
            if !navidromeSongs.isEmpty || !navidromeAlbums.isEmpty {
                navidromeSongs = []
                navidromeAlbums = []
                navidromeRecentlyAddedSongs = []
                navidromeRecentlyAddedAlbums = []
                rebuildDerivedLibrary()
                loadGeneration += 1
            }
            return
        }
        let settings = NavidromeSettingsStore.load()
        let base = settings.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = settings.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty, !settings.password.isEmpty else {
            if !navidromeSongs.isEmpty {
                navidromeSongs = []
                navidromeAlbums = []
                navidromeRecentlyAddedSongs = []
                navidromeRecentlyAddedAlbums = []
                rebuildDerivedLibrary()
                loadGeneration += 1
            }
            return
        }
        navidromeFetchTask = Task { [weak self] in
            let songs = await RemoteMusicService.fetchNavidrome(
                serverURL: base,
                username: user,
                password: settings.password
            )
            guard !Task.isCancelled else { return }
            let albums = Self.makeAlbums(from: songs)
            await MainActor.run {
                guard let self, self.isNavidromeSourceEnabled else { return }
                self.navidromeSongs = songs
                self.navidromeAlbums = albums
                self.navidromeRecentlyAddedSongs = songs.sorted { $0.dateAdded > $1.dateAdded }
                self.navidromeRecentlyAddedAlbums = albums.sorted { $0.dateAdded > $1.dateAdded }
                self.rebuildDerivedLibrary()
                self.loadGeneration += 1
            }
        }
    }

    func refreshJellyfinSource() {
        jellyfinFetchTask?.cancel()
        guard isJellyfinSourceEnabled else {
            if !jellyfinSongs.isEmpty || !jellyfinAlbums.isEmpty {
                jellyfinSongs = []
                jellyfinAlbums = []
                jellyfinRecentlyAddedSongs = []
                jellyfinRecentlyAddedAlbums = []
                rebuildDerivedLibrary()
                loadGeneration += 1
            }
            return
        }
        let settings = JellyfinSettingsStore.load()
        let base = settings.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = settings.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty else {
            if !jellyfinSongs.isEmpty {
                jellyfinSongs = []
                jellyfinAlbums = []
                jellyfinRecentlyAddedSongs = []
                jellyfinRecentlyAddedAlbums = []
                rebuildDerivedLibrary()
                loadGeneration += 1
            }
            return
        }
        jellyfinFetchTask = Task { [weak self] in
            let songs = await RemoteMusicService.fetchJellyfin(
                serverURL: base,
                username: user,
                password: settings.password
            )
            guard !Task.isCancelled else { return }
            let albums = Self.makeAlbums(from: songs)
            await MainActor.run {
                guard let self, self.isJellyfinSourceEnabled else { return }
                self.jellyfinSongs = songs
                self.jellyfinAlbums = albums
                self.jellyfinRecentlyAddedSongs = songs.sorted { $0.dateAdded > $1.dateAdded }
                self.jellyfinRecentlyAddedAlbums = albums.sorted { $0.dateAdded > $1.dateAdded }
                self.rebuildDerivedLibrary()
                self.loadGeneration += 1
            }
        }
    }

    /// Shows the system Media & Apple Music permission prompt.
    func requestAccess() {
        MPMediaLibrary.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                self.accessState = Self.map(status)
                if self.accessState == .authorized {
                    if self.isLoading {
                        self.reloadQueued = true
                    } else {
                        self.loadLibrary()
                    }
                } else {
                    self.disableAppleMusicSourceIfAccessDenied()
                }
            }
        }
    }

    // MARK: Loading

    /// Reads songs, albums, artists and playlists from the Apple Music library (if
    /// authorized) and rescans audio files in the app's Documents folder.
    func loadLibrary() {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let loadAppleMusic = accessState == .authorized

        DispatchQueue.global(qos: .userInitiated).async {
            let songs = loadAppleMusic ? Self.fetchSongs() : []
            let albums = Self.makeAlbums(from: songs)
            let playlists = loadAppleMusic ? Self.fetchPlaylists() : []
            let scannedFolderSongs = Self.fetchFolderSongs()
            let scannedFolderAlbums = Self.makeAlbums(from: scannedFolderSongs)

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.appleMusicSongs = songs
                self.appleMusicAlbums = albums
                self.appleMusicPlaylists = playlists
                self.appleMusicRecentlyAddedSongs = songs.sorted { $0.dateAdded > $1.dateAdded }
                self.appleMusicRecentlyAddedAlbums = albums.sorted { $0.dateAdded > $1.dateAdded }
                self.folderSongs = scannedFolderSongs
                self.folderAlbums = scannedFolderAlbums
                self.folderRecentlyAddedSongs = scannedFolderSongs.sorted { $0.dateAdded > $1.dateAdded }
                self.folderRecentlyAddedAlbums = scannedFolderAlbums.sorted { $0.dateAdded > $1.dateAdded }
                self.rebuildDerivedLibrary()
                self.isLoading = false
                self.hasLoaded = true
                self.loadGeneration += 1

                self.refreshRemoteSources()
                if self.reloadQueued {
                    self.reloadQueued = false
                    self.loadLibrary()
                } else {
                    self.prewarmVisibleArtwork()
                }
            }
        }
    }

    /// Debounced refresh triggered after external WebDAV file operations.
    func requestFolderRefreshAfterTransfer() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.transferRefreshWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.isLoading {
                    self.requestFolderRefreshAfterTransfer()
                } else {
                    self.refreshFolderLibrary()
                }
            }
            self.transferRefreshWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    /// Refreshes only the app-folder source using its incremental persistent index.
    private func refreshFolderLibrary() {
        guard !isLoading else { return }
        isLoading = true

        DispatchQueue.global(qos: .userInitiated).async {
            let scannedFolderSongs = Self.fetchFolderSongs()
            let scannedFolderAlbums = Self.makeAlbums(from: scannedFolderSongs)

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.folderSongs = scannedFolderSongs
                self.folderAlbums = scannedFolderAlbums
                self.folderRecentlyAddedSongs = scannedFolderSongs.sorted { $0.dateAdded > $1.dateAdded }
                self.folderRecentlyAddedAlbums = scannedFolderAlbums.sorted { $0.dateAdded > $1.dateAdded }
                self.rebuildDerivedLibrary()
                self.isLoading = false
                self.hasLoaded = true
                self.loadGeneration += 1

                if self.reloadQueued {
                    self.reloadQueued = false
                    self.loadLibrary()
                }
            }
        }
    }

    /// Rebuilds the exposed library from the enabled sources and refreshes lookups.
    private func rebuildDerivedLibrary() {
        pruneMissingRemoteDownloads()
        var combinedSongs: [Song] = []
        var combinedAlbums: [Album] = []
        var combinedRecentSongs: [Song] = []
        var combinedRecentAlbums: [Album] = []

        if isAppleMusicSourceEnabled {
            combinedSongs.append(contentsOf: appleMusicSongs)
            combinedAlbums.append(contentsOf: appleMusicAlbums)
            combinedRecentSongs.append(contentsOf: appleMusicRecentlyAddedSongs)
            combinedRecentAlbums.append(contentsOf: appleMusicRecentlyAddedAlbums)
        }
        if isFolderSourceEnabled {
            combinedSongs.append(contentsOf: folderSongs)
            combinedAlbums.append(contentsOf: folderAlbums)
            combinedRecentSongs.append(contentsOf: folderRecentlyAddedSongs)
            combinedRecentAlbums.append(contentsOf: folderRecentlyAddedAlbums)
        }
        if isNavidromeSourceEnabled {
            combinedSongs.append(contentsOf: navidromeSongs)
            combinedAlbums.append(contentsOf: navidromeAlbums)
            combinedRecentSongs.append(contentsOf: navidromeRecentlyAddedSongs)
            combinedRecentAlbums.append(contentsOf: navidromeRecentlyAddedAlbums)
        }
        if isJellyfinSourceEnabled {
            combinedSongs.append(contentsOf: jellyfinSongs)
            combinedAlbums.append(contentsOf: jellyfinAlbums)
            combinedRecentSongs.append(contentsOf: jellyfinRecentlyAddedSongs)
            combinedRecentAlbums.append(contentsOf: jellyfinRecentlyAddedAlbums)
        }

        songs = combinedSongs
        let sortedAlbums = combinedAlbums.sorted { lhs, rhs in
            if lhs.dateAdded != rhs.dateAdded {
                return lhs.dateAdded > rhs.dateAdded
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        albums = sortedAlbums
        // Build artists once from the combined songs/albums so a matching artist from
        // Apple Music and the app folder becomes one page containing both albums.
        artists = Self.makeArtists(from: combinedSongs, albums: sortedAlbums)

        let songsByID = Dictionary(combinedSongs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let resolvedCustomPlaylists: [Playlist] = customPlaylistRecords.map { record in
            let id = UInt64(record.id) ?? syntheticMediaID("stash-playlist|\(record.id)")
            let playlistSongs = record.songIDs
                .compactMap { UInt64($0) }
                .compactMap { songsByID[$0] }
            let coverURL = Self.customPlaylistCoverURL(for: id, fileName: record.coverFileName)
            let hasCustomCover = coverURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            let appleArtwork = playlistSongs.first(where: { $0.mediaItem?.artwork != nil })?.mediaItem
            let folderArtwork = playlistSongs.first(where: { $0.localArtworkFileURL != nil })?.localArtworkFileURL
            return Playlist(
                id: id,
                title: record.title,
                artworkItem: hasCustomCover ? nil : appleArtwork,
                songs: playlistSongs,
                artworkFileURL: hasCustomCover ? coverURL : (appleArtwork == nil ? folderArtwork : nil),
                isCustom: true,
                dateAddedOverride: record.createdAt
            )
        }
        let applePlaylists = isAppleMusicSourceEnabled ? appleMusicPlaylists : []
        playlists = (resolvedCustomPlaylists + applePlaylists).sorted { lhs, rhs in
            if lhs.dateAdded != rhs.dateAdded {
                return lhs.dateAdded > rhs.dateAdded
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        recentlyAddedSongs = combinedRecentSongs.sorted { lhs, rhs in
            if lhs.dateAdded != rhs.dateAdded {
                return lhs.dateAdded > rhs.dateAdded
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        recentlyAddedAlbums = combinedRecentAlbums.sorted { lhs, rhs in
            if lhs.dateAdded != rhs.dateAdded {
                return lhs.dateAdded > rhs.dateAdded
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        artistsByID = Dictionary(artists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        playlistsByID = Dictionary(playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Warms artwork thumbnails in the background so grids and rows render instantly.
    private func prewarmVisibleArtwork() {
        let albumItems = albums.prefix(12).map(\.artworkItem)
        let artistItems = artists.prefix(12).map(\.artworkItem)
        let playlistItems = playlists.prefix(10).map(\.artworkItem)
        let albumLocal = albums.prefix(12).compactMap { album -> (url: URL, id: UInt64)? in
            guard let url = album.artworkFileURL else { return nil }
            return (url, album.id)
        }
        let artistLocal = artists.prefix(12).compactMap { artist -> (url: URL, id: UInt64)? in
            guard let url = artist.artworkFileURL else { return nil }
            return (url, artist.id)
        }
        let playlistLocal = playlists.prefix(10).compactMap { playlist -> (url: URL, id: UInt64)? in
            guard let url = playlist.artworkFileURL else { return nil }
            return (url, playlist.id)
        }

        Task(priority: .utility) {
            await ArtworkLoader.shared.prewarm(items: albumItems, sizes: [420])
            await ArtworkLoader.shared.prewarm(items: artistItems, sizes: [220])
            await ArtworkLoader.shared.prewarm(items: playlistItems, sizes: [420])
            await ArtworkLoader.shared.prewarmLocalFiles(albumLocal, sizes: [420])
            await ArtworkLoader.shared.prewarmLocalFiles(artistLocal, sizes: [220])
            await ArtworkLoader.shared.prewarmLocalFiles(playlistLocal, sizes: [420])
        }
    }

    // MARK: Lookups

    func song(withID id: MPMediaEntityPersistentID) -> Song? {
        songs.first { $0.id == id }
    }

    func album(id: MPMediaEntityPersistentID?) -> Album? {
        guard let id else { return nil }
        return albumsByID[id] ?? albums.first { $0.id == id }
    }

    func artist(id: MPMediaEntityPersistentID?) -> Artist? {
        guard let id else { return nil }
        return artistsByID[id] ?? artists.first { $0.id == id }
    }

    func playlist(id: MPMediaEntityPersistentID?) -> Playlist? {
        guard let id else { return nil }
        return playlistsByID[id] ?? playlists.first { $0.id == id }
    }

    // MARK: Favorites

    func isFavorite(_ song: Song) -> Bool {
        favoriteSongIDs.contains(song.id)
    }

    func toggleFavorite(_ song: Song) {
        if favoriteSongIDs.contains(song.id) {
            favoriteSongIDs.remove(song.id)
        } else {
            favoriteSongIDs.insert(song.id)
        }
        persistFavorites()
    }

    func addSongsToFavorites(_ songs: [Song]) {
        var changed = false
        for song in songs where !favoriteSongIDs.contains(song.id) {
            favoriteSongIDs.insert(song.id)
            changed = true
        }
        if changed {
            persistFavorites()
        }
    }

    func removeSongsFromFavorites(_ songs: [Song]) {
        var changed = false
        for song in songs where favoriteSongIDs.contains(song.id) {
            favoriteSongIDs.remove(song.id)
            changed = true
        }
        if changed {
            persistFavorites()
        }
    }

    private func persistFavorites() {
        defaults.set(favoriteSongIDs.map { String($0) }, forKey: Self.favoritesKey)
    }

    // MARK: Custom Stash playlists

    private static func customPlaylistCoverDirectory() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("StashPlaylistCovers", isDirectory: true)
    }

    private static func ensureCustomPlaylistCoverDirectory() {
        guard let directory = customPlaylistCoverDirectory() else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private static func customPlaylistCoverURL(for id: UInt64, fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty else { return nil }
        return customPlaylistCoverDirectory()?.appendingPathComponent(fileName)
    }

    private func customPlaylistIndex(id: MPMediaEntityPersistentID) -> Int? {
        let key = String(id)
        return customPlaylistRecords.firstIndex { $0.id == key }
    }

    private func persistCustomPlaylists() {
        guard let data = try? JSONEncoder().encode(customPlaylistRecords) else { return }
        defaults.set(data, forKey: Self.customPlaylistsKey)
    }

    @discardableResult
    func createCustomPlaylist(named rawTitle: String) -> MPMediaEntityPersistentID? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let id = syntheticMediaID("stash-playlist|\(UUID().uuidString)")
        customPlaylistRecords.insert(
            CustomPlaylistRecord(
                id: String(id),
                title: title,
                songIDs: [],
                createdAt: Date(),
                coverFileName: nil
            ),
            at: 0
        )
        persistCustomPlaylists()
        rebuildDerivedLibrary()
        return id
    }

    func renameCustomPlaylist(id: MPMediaEntityPersistentID, to rawTitle: String) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = customPlaylistIndex(id: id) else { return }
        customPlaylistRecords[index].title = title
        persistCustomPlaylists()
        rebuildDerivedLibrary()
    }

    func addSong(_ song: Song, toPlaylistID id: MPMediaEntityPersistentID) {
        addSongsToPlaylist([song], playlistID: id)
    }

    func addSongsToPlaylist(_ songs: [Song], playlistID id: MPMediaEntityPersistentID) {
        guard let index = customPlaylistIndex(id: id) else { return }
        var changed = false
        for song in songs {
            let songID = String(song.id)
            guard !customPlaylistRecords[index].songIDs.contains(songID) else { continue }
            customPlaylistRecords[index].songIDs.append(songID)
            changed = true
        }
        guard changed else { return }
        persistCustomPlaylists()
        rebuildDerivedLibrary()
    }

    func removeSong(_ song: Song, fromPlaylistID id: MPMediaEntityPersistentID) {
        removeSongsFromPlaylist([song], playlistID: id)
    }

    func removeSongsFromPlaylist(_ songs: [Song], playlistID id: MPMediaEntityPersistentID) {
        guard let index = customPlaylistIndex(id: id) else { return }
        let songIDs = Set(songs.map { String($0.id) })
        guard !songIDs.isEmpty else { return }
        let originalCount = customPlaylistRecords[index].songIDs.count
        customPlaylistRecords[index].songIDs.removeAll { songIDs.contains($0) }
        guard customPlaylistRecords[index].songIDs.count != originalCount else { return }
        persistCustomPlaylists()
        rebuildDerivedLibrary()
    }

    @discardableResult
    func deleteCustomPlaylist(id: MPMediaEntityPersistentID) -> Bool {
        guard let index = customPlaylistIndex(id: id) else { return false }
        let record = customPlaylistRecords.remove(at: index)
        if let coverURL = Self.customPlaylistCoverURL(for: id, fileName: record.coverFileName) {
            try? FileManager.default.removeItem(at: coverURL)
        }
        persistCustomPlaylists()
        rebuildDerivedLibrary()
        return true
    }

    func setCustomPlaylistCover(id: MPMediaEntityPersistentID, imageData: Data?) {
        guard let index = customPlaylistIndex(id: id) else { return }
        let oldFileName = customPlaylistRecords[index].coverFileName
        let oldURL = Self.customPlaylistCoverURL(for: id, fileName: oldFileName)

        if let imageData, let compressed = Self.compressedArtworkData(imageData, maxDimension: 1024) {
            Self.ensureCustomPlaylistCoverDirectory()
            let fileName = "\(id)-\(UUID().uuidString).jpg"
            guard let newURL = Self.customPlaylistCoverURL(for: id, fileName: fileName),
                  (try? compressed.write(to: newURL, options: .atomic)) != nil else {
                return
            }
            customPlaylistRecords[index].coverFileName = fileName
            persistCustomPlaylists()
            if let oldURL { try? FileManager.default.removeItem(at: oldURL) }
        } else {
            customPlaylistRecords[index].coverFileName = nil
            persistCustomPlaylists()
            if let oldURL { try? FileManager.default.removeItem(at: oldURL) }
        }
        rebuildDerivedLibrary()
    }

    /// Moves or copies a song shared into Stash (for example via AirDrop or
    /// “Open in Stash”) into the root Stash folder and refreshes the library.
    @discardableResult
    func importExternalAudioFile(from sourceURL: URL) -> Bool {
        guard sourceURL.isFileURL else { return false }
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.standardizedFileURL else { return false }

        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let source = sourceURL.standardizedFileURL
        guard source.deletingLastPathComponent().path != documents.path else {
            requestFolderRefreshAfterTransfer()
            return false
        }
        let extensionName = source.pathExtension.lowercased()
        guard Self.folderAudioExtensions.contains(extensionName),
              (try? source.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            return false
        }

        let originalName = source.lastPathComponent
        let stem = source.deletingPathExtension().lastPathComponent
        var destination = documents.appendingPathComponent(originalName)
        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            let suffix = source.pathExtension.isEmpty ? "" : ".\(source.pathExtension)"
            destination = documents.appendingPathComponent("\(stem) (\(counter))\(suffix)")
            counter += 1
        }

        do {
            try fileManager.copyItem(at: source, to: destination)
        } catch {
            errorMessage = "Couldn't import \(originalName) into Stash."
            return false
        }

        let inboxPath = documents.appendingPathComponent("Inbox", isDirectory: true).path + "/"
        if source.path.hasPrefix(inboxPath) {
            try? fileManager.removeItem(at: source)
        }

        requestFolderRefreshAfterTransfer()
        return true
    }

    // MARK: Downloading remote server songs

    func isDownloading(_ song: Song) -> Bool {
        activeDownloadIDs.contains(song.id)
    }

    func isDownloadingAlbum(_ album: Album) -> Bool {
        album.songs.contains { activeDownloadIDs.contains($0.id) }
    }

    func isRemoteSongDownloaded(_ song: Song) -> Bool {
        guard downloadedRemoteSongIDs.contains(song.id),
              let filename = remoteDownloadRegistry[String(song.id)],
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return false
        }
        return FileManager.default.fileExists(atPath: documents.appendingPathComponent(filename).path)
    }

    func isRemoteAlbumDownloaded(_ album: Album) -> Bool {
        let remoteSongs = album.songs.filter { $0.source.isRemoteServer }
        return !remoteSongs.isEmpty && remoteSongs.allSatisfy { isRemoteSongDownloaded($0) }
    }

    func downloadRemoteSongToStash(_ song: Song) {
        guard song.source.isRemoteServer,
              let url = song.fileURL,
              !isRemoteSongDownloaded(song),
              !activeDownloadIDs.contains(song.id) else { return }
        activeDownloadIDs.insert(song.id)
        Task { [weak self] in
            let filename = await Self.downloadRemoteFile(
                from: url,
                filename: song.remoteFilename,
                fallbackTitle: song.title
            )
            await MainActor.run {
                self?.activeDownloadIDs.remove(song.id)
                if let filename {
                    self?.recordDownloadedRemoteSong(songID: song.id, filename: filename)
                    self?.requestFolderRefreshAfterTransfer()
                } else {
                    self?.errorMessage = "Couldn't download \(song.title)."
                }
            }
        }
    }

    func downloadRemoteAlbumToStash(_ songs: [Song]) {
        let remoteSongs = songs.filter {
            $0.source.isRemoteServer && $0.fileURL != nil && !isRemoteSongDownloaded($0)
        }
        guard !remoteSongs.isEmpty else { return }
        activeDownloadIDs.formUnion(remoteSongs.map(\.id))
        Task { [weak self] in
            var failures = 0
            for song in remoteSongs {
                guard let url = song.fileURL else { continue }
                let filename = await Self.downloadRemoteFile(
                    from: url,
                    filename: song.remoteFilename,
                    fallbackTitle: song.title
                )
                await MainActor.run {
                    self?.activeDownloadIDs.remove(song.id)
                    if let filename {
                        self?.recordDownloadedRemoteSong(songID: song.id, filename: filename)
                    }
                }
                if filename == nil {
                    failures += 1
                }
            }
            await MainActor.run {
                self?.activeDownloadIDs.subtract(remoteSongs.map(\.id))
                self?.requestFolderRefreshAfterTransfer()
                if failures > 0 {
                    self?.errorMessage = "Some album songs couldn't be downloaded."
                }
            }
        }
    }

    private func recordDownloadedRemoteSong(songID: MPMediaEntityPersistentID, filename: String) {
        remoteDownloadRegistry[String(songID)] = filename
        downloadedRemoteSongIDs.insert(songID)
        if let data = try? JSONEncoder().encode(remoteDownloadRegistry) {
            defaults.set(data, forKey: Self.remoteDownloadsKey)
        }
    }

    private func pruneMissingRemoteDownloads() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        var removed = false
        for (key, filename) in remoteDownloadRegistry {
            let url = documents.appendingPathComponent(filename)
            if !FileManager.default.fileExists(atPath: url.path) {
                remoteDownloadRegistry.removeValue(forKey: key)
                if let id = UInt64(key) {
                    downloadedRemoteSongIDs.remove(id)
                }
                removed = true
            }
        }
        if removed, let data = try? JSONEncoder().encode(remoteDownloadRegistry) {
            defaults.set(data, forKey: Self.remoteDownloadsKey)
        }
    }

    private static func downloadRemoteFile(
        from url: URL,
        filename: String?,
        fallbackTitle: String
    ) async -> String? {
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.standardizedFileURL else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 180
        request.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (temporaryURL, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let rawName = filename?.isEmpty == false ? filename! : "\(fallbackTitle).m4a"
            let cleanedName = RemoteDownloadNaming.sanitizedFilename(rawName)
            let destination = RemoteDownloadNaming.uniqueDestination(
                in: documents,
                filename: cleanedName
            )
            do {
                try fileManager.moveItem(at: temporaryURL, to: destination)
            } catch {
                do {
                    try fileManager.copyItem(at: temporaryURL, to: destination)
                } catch {
                    return nil
                }
            }
            return destination.lastPathComponent
        } catch {
            return nil
        }
    }

private enum RemoteDownloadNaming {
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "adts", "wav", "wave", "aif", "aiff", "aifc", "flac", "caf"
    ]

    static func sanitizedFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        var name = raw.components(separatedBy: invalid)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = "Downloaded Song.m4a"
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if !audioExtensions.contains(ext) {
            name += ".m4a"
        }
        if name.count > 200 {
            let extensionPart = (name as NSString).pathExtension
            let stem = (name as NSString).deletingPathExtension
            name = String(stem.prefix(180)) + (extensionPart.isEmpty ? "" : ".\(extensionPart)")
        }
        return name
    }

    static func uniqueDestination(in directory: URL, filename: String) -> URL {
        let fileManager = FileManager.default
        var destination = directory.appendingPathComponent(filename)
        if !fileManager.fileExists(atPath: destination.path) {
            return destination
        }
        let stem = (filename as NSString).deletingPathExtension
        let extensionPart = (filename as NSString).pathExtension
        var counter = 2
        repeat {
            let candidate = extensionPart.isEmpty
                ? "\(stem) (\(counter))"
                : "\(stem) (\(counter)).\(extensionPart)"
            destination = directory.appendingPathComponent(candidate)
            counter += 1
        } while fileManager.fileExists(atPath: destination.path)
        return destination
    }
}

// MARK: - Custom animated album artwork

    static let maxAnimatedArtworkBytes: Int64 = 50 * 1024 * 1024

    private static func albumAnimationDirectory() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Album Animations", isDirectory: true)
    }

    private static func albumAnimationFileURL(for albumID: MPMediaEntityPersistentID) -> URL? {
        albumAnimationDirectory()?.appendingPathComponent("\(albumID).mp4")
    }

    /// Returns the stored MP4 animated artwork for an album, if one exists.
    func albumAnimatedArtworkURL(for albumID: MPMediaEntityPersistentID) -> URL? {
        _ = albumAnimationRevision
        guard let url = Self.albumAnimationFileURL(for: albumID),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    @discardableResult
    func importAlbumAnimatedArtwork(albumID: MPMediaEntityPersistentID, from sourceURL: URL) -> Bool {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        if let fileSize = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
           Int64(fileSize) > Self.maxAnimatedArtworkBytes {
            errorMessage = "Animated album artwork must be 50 MB or smaller."
            return false
        }

        guard let directory = Self.albumAnimationDirectory(),
              let destination = Self.albumAnimationFileURL(for: albumID) else { return false }

        let fileManager = FileManager.default
        let temporary = directory.appendingPathComponent(".import-\(UUID().uuidString).mp4")
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try fileManager.copyItem(at: sourceURL, to: temporary)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: temporary, to: destination)
            albumAnimationRevision += 1
            return true
        } catch {
            try? fileManager.removeItem(at: temporary)
            errorMessage = "Couldn't import animated album artwork."
            return false
        }
    }

    func removeAlbumAnimatedArtwork(albumID: MPMediaEntityPersistentID) {
        guard let url = Self.albumAnimationFileURL(for: albumID) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        albumAnimationRevision += 1
    }

    // MARK: Permanently deleting Stash folder files

    /// Deletes the audio files for the supplied app-folder songs from Documents,
    /// removes their folder index entries and cached artwork, and prunes stale
    /// favorites and custom-playlist references. Returns the IDs actually deleted.
    @discardableResult
    func deleteFolderSongs(_ songs: [Song]) -> Set<MPMediaEntityPersistentID> {
        let targets = songs.filter { $0.source == .folder && $0.fileURL != nil }
        guard !targets.isEmpty else { return [] }

        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.standardizedFileURL else { return [] }
        let documentsPath = documents.path
        let musicFolderPath = documents.appendingPathComponent("Music", isDirectory: true).standardizedFileURL.path

        var deletedSongs: [Song] = []
        var affectedDirectories = Set<URL>()

        for song in targets {
            guard let rawURL = song.fileURL else { continue }
            let url = rawURL.standardizedFileURL
            // Only ever delete files inside Stash's own Documents folder.
            guard url.path.hasPrefix(documentsPath + "/") else { continue }

            if fileManager.fileExists(atPath: url.path) {
                do {
                    try fileManager.removeItem(at: url)
                } catch {
                    errorMessage = "Couldn't delete \(song.title) from your Stash folder."
                    continue
                }
            }

            if let artworkURL = Self.folderArtworkFileURL(for: song.id) {
                try? fileManager.removeItem(at: artworkURL)
            }
            if let artworkURL = song.localArtworkFileURL {
                try? fileManager.removeItem(at: artworkURL)
            }

            deletedSongs.append(song)
            affectedDirectories.insert(url.deletingLastPathComponent().standardizedFileURL)
        }

        guard !deletedSongs.isEmpty else { return [] }
        let deletedIDs = Set(deletedSongs.map(\.id))

        // Remove now-empty album folders, but never Documents itself or the
        // top-level visible Music folder.
        for directory in affectedDirectories {
            var current = directory.standardizedFileURL
            while current.path.hasPrefix(documentsPath + "/"),
                  current.path != documentsPath,
                  current.path != musicFolderPath {
                let contents = (try? fileManager.contentsOfDirectory(atPath: current.path)) ?? []
                if contents.contains(where: { !$0.hasPrefix(".") }) { break }
                do {
                    try fileManager.removeItem(at: current)
                } catch {
                    break
                }
                current = current.deletingLastPathComponent().standardizedFileURL
            }
        }

        var index = Self.loadFolderIndex()
        for path in Array(index.entries.keys)
        where deletedIDs.contains(Self.folderSongID(forPath: path)) {
            index.entries.removeValue(forKey: path)
        }
        Self.saveFolderIndex(index)

        favoriteSongIDs.subtract(deletedIDs)
        persistFavorites()

        var playlistsChanged = false
        for playlistIndex in customPlaylistRecords.indices {
            let originalCount = customPlaylistRecords[playlistIndex].songIDs.count
            customPlaylistRecords[playlistIndex].songIDs.removeAll { rawID in
                guard let songID = UInt64(rawID) else { return false }
                return deletedIDs.contains(songID)
            }
            if customPlaylistRecords[playlistIndex].songIDs.count != originalCount {
                playlistsChanged = true
            }
        }
        if playlistsChanged {
            persistCustomPlaylists()
        }

        folderSongs.removeAll { deletedIDs.contains($0.id) }
        folderAlbums = Self.makeAlbums(from: folderSongs)
        folderRecentlyAddedSongs = folderSongs.sorted { $0.dateAdded > $1.dateAdded }
        folderRecentlyAddedAlbums = folderAlbums.sorted { $0.dateAdded > $1.dateAdded }
        rebuildDerivedLibrary()
        loadGeneration += 1
        return deletedIDs
    }

    // MARK: Search

    func searchSongs(_ query: String) -> [Song] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return songs.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.artistName.localizedCaseInsensitiveContains(needle)
                || $0.albumTitle.localizedCaseInsensitiveContains(needle)
        }
    }

    func searchAlbums(_ query: String) -> [Album] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return albums.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.artistName.localizedCaseInsensitiveContains(needle)
                || $0.genre.localizedCaseInsensitiveContains(needle)
        }
    }

    func searchArtists(_ query: String) -> [Artist] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return artists.filter { $0.name.localizedCaseInsensitiveContains(needle) }
    }

    func searchPlaylists(_ query: String) -> [Playlist] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return playlists.filter { $0.title.localizedCaseInsensitiveContains(needle) }
    }

    // MARK: MediaPlayer queries

    private static func map(_ status: MPMediaLibraryAuthorizationStatus) -> AccessState {
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        case .authorized: return .authorized
        @unknown default: return .denied
        }
    }

    private static func fetchSongs() -> [Song] {
        let items = MPMediaQuery.songs().items ?? []
        var seen = Set<MPMediaEntityPersistentID>()
        var result: [Song] = []

        for item in items where item.playbackDuration > 0 {
            let song = Song(mediaItem: item)
            if seen.insert(song.id).inserted {
                result.append(song)
            }
        }

        return result.sorted { lhs, rhs in
            let byTitle = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if byTitle == .orderedSame {
                return lhs.artistName.localizedCaseInsensitiveCompare(rhs.artistName) == .orderedAscending
            }
            return byTitle == .orderedAscending
        }
    }

    private static func makeAlbums(from songs: [Song]) -> [Album] {
        let groups = Dictionary(grouping: songs, by: \.albumID)

        let albums: [Album] = groups.map { id, items in
            let sortedSongs = items.sorted { lhs, rhs in
                if lhs.discNumber != rhs.discNumber { return lhs.discNumber < rhs.discNumber }
                if lhs.trackNumber != rhs.trackNumber { return lhs.trackNumber < rhs.trackNumber }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            let first = sortedSongs[0]
            let albumGenre = sortedSongs.map(\.genre).first(where: { $0 != "Music" }) ?? "Music"
            return Album(
                id: id,
                source: first.source,
                title: first.albumTitle,
                artistName: first.albumArtistName,
                artistID: first.artistID,
                genre: albumGenre,
                year: first.year,
                artworkItem: sortedSongs.first(where: { $0.mediaItem?.artwork != nil })?.mediaItem,
                artworkData: sortedSongs.first(where: { $0.localArtworkData != nil })?.localArtworkData,
                artworkFileURL: sortedSongs.first(where: { $0.localArtworkFileURL != nil })?.localArtworkFileURL,
                songs: sortedSongs
            )
        }

        return albums.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    private static func makeArtists(from songs: [Song], albums: [Album]) -> [Artist] {
        let groups = Dictionary(grouping: songs, by: \.artistID)
        var albumsByArtistID: [MPMediaEntityPersistentID: [Album]] = [:]
        for album in albums {
            var seenArtists = Set<MPMediaEntityPersistentID>()
            for song in album.songs where seenArtists.insert(song.artistID).inserted {
                albumsByArtistID[song.artistID, default: []].append(album)
            }
        }

        let artists: [Artist] = groups.map { id, items in
            let sortedSongs = items.sorted { lhs, rhs in
                if lhs.playCount == rhs.playCount {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
                return lhs.playCount > rhs.playCount
            }
            let artistAlbums = albumsByArtistID[id] ?? []
            let artworkItem = sortedSongs.first(where: { $0.mediaItem?.artwork != nil })?.mediaItem
            return Artist(
                id: id,
                source: Self.representativeSource(for: sortedSongs),
                name: sortedSongs[0].artistName,
                artworkItem: artworkItem,
                artworkData: artworkItem == nil
                    ? sortedSongs.first(where: { $0.localArtworkData != nil })?.localArtworkData
                    : nil,
                artworkFileURL: artworkItem == nil
                    ? sortedSongs.first(where: { $0.localArtworkFileURL != nil })?.localArtworkFileURL
                    : nil,
                songs: sortedSongs,
                albums: artistAlbums
            )
        }

        return artists.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func representativeSource(for songs: [Song]) -> SongSource {
        if songs.contains(where: { $0.source == .appleMusic }) { return .appleMusic }
        if songs.contains(where: { $0.source == .folder }) { return .folder }
        if songs.contains(where: { $0.source == .navidrome }) { return .navidrome }
        if songs.contains(where: { $0.source == .jellyfin }) { return .jellyfin }
        return songs.first?.source ?? .folder
    }

    // MARK: App folder scanning

    private struct FolderTags {
        var title: String?
        var artist: String?
        var album: String?
        var genre: String?
        var trackNumber: Int?
        var artwork: Data?
        var sampleRate: Int?
        var bitsPerSample: Int?
        var lyrics: String?
        var syncedLyrics: String?
        var isExplicit: Bool?
        var credits: [AudioCredit] = []
    }

    // Formats natively decodable by AVFoundation on iOS. OGG/Opus/WMA/APE are not
    // supported by AVPlayer and would need a third-party decoder.
    private static let folderAudioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "adts", "wav", "wave", "aif", "aiff", "aifc", "flac", "caf"
    ]

    private struct CachedFolderSong: Codable {
        var path: String
        var fileSize: Int64
        var modificationDate: TimeInterval
        var addedDate: TimeInterval
        var title: String?
        var artist: String?
        var album: String?
        var genre: String?
        var trackNumber: Int
        var duration: TimeInterval
        var isLossless: Bool
        var losslessQuality: String?
        var isExplicit: Bool
        var lyrics: String?
        var hasArtwork: Bool
        var credits: [AudioCredit]?
    }

    private struct FolderIndex: Codable {
        var version: Int
        var entries: [String: CachedFolderSong]
    }

    private struct FolderCandidate: Sendable {
        let url: URL
        let path: String
        let fileSize: Int64
        let modificationDate: TimeInterval
        let addedDate: TimeInterval
        let fileExtension: String
        let albumFallback: String?
    }

    private final class FolderParseResults: @unchecked Sendable {
        private let lock = NSLock()
        private var records: [String: CachedFolderSong] = [:]

        func set(_ record: CachedFolderSong, for path: String) {
            lock.lock()
            records[path] = record
            lock.unlock()
        }

        func snapshot() -> [String: CachedFolderSong] {
            lock.lock()
            defer { lock.unlock() }
            return records
        }
    }

    private static func folderCacheDirectory() -> URL? {
        // Application Support (unlike Caches) is not purged by the system and
        // survives app updates, keeping the folder index/artwork durable.
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("StashFolderCache", isDirectory: true)
    }

    private static func ensureFolderCacheDirectories() {
        guard let base = folderCacheDirectory() else { return }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: base.appendingPathComponent("Artwork", isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    private static func folderIndexURL() -> URL? {
        folderCacheDirectory()?.appendingPathComponent("folder-index.json")
    }

    private static func folderArtworkDirectory() -> URL? {
        folderCacheDirectory()?.appendingPathComponent("Artwork", isDirectory: true)
    }

    private static func folderArtworkFileURL(for songID: UInt64) -> URL? {
        folderArtworkDirectory()?.appendingPathComponent("\(songID).jpg")
    }

    private static func folderSongID(forPath path: String) -> UInt64 {
        syntheticMediaID("folder|\(path)")
    }

    static func cachedFolderArtworkFileURL(forRelativePath path: String) -> URL? {
        guard let url = folderArtworkFileURL(for: folderSongID(forPath: path)),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Returns a small cached JPEG thumbnail for the browser transfer page.
    static func browserArtworkThumbnailData(for url: URL, relativePath: String) -> Data? {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = syntheticMediaID("browser-artwork|\(relativePath)|\(fileSize)|\(modified)")
        guard let directory = folderCacheDirectory()?.appendingPathComponent("BrowserArtwork", isDirectory: true) else {
            return nil
        }
        let cacheURL = directory.appendingPathComponent("\(key).jpg")
        if let cached = try? Data(contentsOf: cacheURL) {
            return cached
        }
        let sourceData = cachedFolderArtworkFileURL(forRelativePath: relativePath)
            .flatMap { try? Data(contentsOf: $0) }
        let thumbnail = sourceData.flatMap { compressedArtworkData($0, maxDimension: 360) }
            ?? folderArtworkData(for: url, maxDimension: 360)
        guard let thumbnail else { return nil }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try? thumbnail.write(to: cacheURL, options: .atomic)
        return thumbnail
    }

    /// Extracts embedded artwork for browser transfer listings without waiting
    /// for the folder library index to refresh.
    static func folderArtworkData(for url: URL, maxDimension: CGFloat = 360) -> Data? {
        let asset = AVURLAsset(url: url)
        let artworkInfo = AVMetadataItem.metadataItems(
            from: asset.commonMetadata,
            filteredByIdentifier: .commonIdentifierArtwork
        ).first
        let flacArtwork = url.pathExtension.lowercased() == "flac"
            ? readFLACTags(from: url)?.artwork
            : nil
        return compressedArtworkData(artworkInfo?.dataValue ?? flacArtwork, maxDimension: maxDimension)
    }

    private static func loadFolderIndex() -> FolderIndex {
        guard let url = folderIndexURL(),
              let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(FolderIndex.self, from: data),
              index.version == 9 else {
            return FolderIndex(version: 9, entries: [:])
        }
        return index
    }

    private static func saveFolderIndex(_ index: FolderIndex) {
        guard let url = folderIndexURL(),
              let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func parseFolderCandidate(_ candidate: FolderCandidate) -> CachedFolderSong? {
        let url = candidate.url
        let asset = AVURLAsset(url: url)
        let seconds = CMTimeGetSeconds(asset.duration)
        guard seconds.isFinite, seconds > 0.2 else { return nil }

        let metadata = asset.commonMetadata
        func value(for identifier: AVMetadataIdentifier) -> String? {
            let raw = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier)
                .first?
                .stringValue
            guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return raw
        }

        let ext = candidate.fileExtension
        let flacTags = ext == "flac" ? readFLACTags(from: url) : nil
        let losslessInfo = losslessAudioInfo(asset, fileExtension: ext, flacTags: flacTags)
        let embeddedLyrics = extractEmbeddedLyrics(from: asset, flacTags: flacTags)
        let explicit = explicitFlag(asset: asset, fileExtension: ext, flacTags: flacTags, url: url)
        let trackNumber = extractTrackNumber(from: asset, flacTags: flacTags)
        let title = value(for: .commonIdentifierTitle) ?? flacTags?.title
        let artist = value(for: .commonIdentifierArtist) ?? flacTags?.artist
        let album = value(for: .commonIdentifierAlbumName) ?? flacTags?.album ?? candidate.albumFallback
        let genre = extractGenre(from: asset, flacTags: flacTags)
        let credits = extractCredits(from: asset, flacTags: flacTags)

        let artworkInfo = AVMetadataItem.metadataItems(
            from: metadata,
            filteredByIdentifier: .commonIdentifierArtwork
        ).first
        let artworkData = compressedArtworkData(artworkInfo?.dataValue ?? flacTags?.artwork)
        let artworkURL = folderArtworkFileURL(for: folderSongID(forPath: candidate.path))
        var hasArtwork = false
        if let artworkData, let artworkURL,
           (try? artworkData.write(to: artworkURL, options: .atomic)) != nil {
            hasArtwork = true
        } else if let artworkURL {
            try? FileManager.default.removeItem(at: artworkURL)
        }

        return CachedFolderSong(
            path: candidate.path,
            fileSize: candidate.fileSize,
            modificationDate: candidate.modificationDate,
            addedDate: candidate.addedDate,
            title: title,
            artist: artist,
            album: album,
            genre: genre,
            trackNumber: trackNumber,
            duration: seconds,
            isLossless: losslessInfo.isLossless,
            losslessQuality: losslessInfo.quality,
            isExplicit: explicit,
            lyrics: embeddedLyrics,
            hasArtwork: hasArtwork,
            credits: credits
        )
    }

    private static func makeFolderSong(
        from candidate: FolderCandidate,
        record: CachedFolderSong
    ) -> Song {
        let songID = folderSongID(forPath: candidate.path)
        var artworkFileURL: URL? = nil
        if record.hasArtwork, let url = folderArtworkFileURL(for: songID),
           FileManager.default.fileExists(atPath: url.path) {
            artworkFileURL = url
        }
        return Song(
            localFileURL: candidate.url,
            relativePath: candidate.path,
            title: record.title,
            artistName: record.artist,
            albumTitle: record.album ?? candidate.albumFallback,
            duration: record.duration,
            trackNumber: record.trackNumber,
            genre: record.genre,
            isLossless: record.isLossless,
            losslessQuality: record.losslessQuality,
            isExplicit: record.isExplicit,
            dateAdded: Date(timeIntervalSince1970: record.addedDate),
            artworkData: nil,
            artworkFileURL: artworkFileURL,
            lyrics: record.lyrics,
            credits: record.credits ?? []
        )
    }

    /// Incrementally scans the app's Documents folder. Unchanged files reuse the
    /// persisted metadata index; only new/changed files are parsed and have their
    /// artwork cached to disk. Metadata and artwork are loaded lazily by views.
    private static func fetchFolderSongs() -> [Song] {
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return []
        }

        ensureFolderCacheDirectories()

        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .fileSizeKey,
            .addedToDirectoryDateKey,
            .contentModificationDateKey,
            .creationDateKey
        ]
        guard let enumerator = fileManager.enumerator(
            at: documents,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let documentPath = documents.standardizedFileURL.path
        var candidates: [FolderCandidate] = []

        for case let rawURL as URL in enumerator {
            let url = rawURL.standardizedFileURL
            let ext = url.pathExtension.lowercased()
            guard folderAudioExtensions.contains(ext) else { continue }
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)),
                  values.isRegularFile == true else { continue }

            let absolutePath = url.path
            let relativePath: String
            if absolutePath.hasPrefix(documentPath + "/") {
                relativePath = String(absolutePath.dropFirst(documentPath.count + 1))
            } else {
                relativePath = url.lastPathComponent
            }
            let parentFolder = url.deletingLastPathComponent().standardizedFileURL.path
            let albumFallback = parentFolder != documentPath
                ? url.deletingLastPathComponent().lastPathComponent
                : nil
            let addedDate = values.addedToDirectoryDate
                ?? values.contentModificationDate
                ?? values.creationDate
                ?? Date()
            candidates.append(
                FolderCandidate(
                    url: url,
                    path: relativePath,
                    fileSize: Int64(values.fileSize ?? 0),
                    modificationDate: (values.contentModificationDate ?? .distantPast).timeIntervalSince1970,
                    addedDate: addedDate.timeIntervalSince1970,
                    fileExtension: ext,
                    albumFallback: albumFallback
                )
            )
        }

        var index = loadFolderIndex()
        let candidatePaths = Set(candidates.map(\.path))

        // Drop entries and artwork for files that were removed from the folder.
        for removedPath in index.entries.keys where !candidatePaths.contains(removedPath) {
            index.entries.removeValue(forKey: removedPath)
            if let artworkURL = folderArtworkFileURL(for: folderSongID(forPath: removedPath)) {
                try? fileManager.removeItem(at: artworkURL)
            }
        }

        var reused: [(FolderCandidate, CachedFolderSong)] = []
        var needsParsing: [FolderCandidate] = []

        for candidate in candidates {
            let artworkURL = folderArtworkFileURL(for: folderSongID(forPath: candidate.path))
            let hasArtworkFile = artworkURL.map { fileManager.fileExists(atPath: $0.path) } ?? false
            if let cached = index.entries[candidate.path],
               cached.fileSize == candidate.fileSize,
               abs(cached.modificationDate - candidate.modificationDate) < 0.001,
               !(cached.hasArtwork && !hasArtworkFile) {
                var record = cached
                if abs(record.addedDate - candidate.addedDate) > 0.5 {
                    record.addedDate = candidate.addedDate
                    index.entries[candidate.path] = record
                }
                reused.append((candidate, record))
            } else {
                needsParsing.append(candidate)
            }
        }

        var parsed: [String: CachedFolderSong] = [:]
        if !needsParsing.isEmpty {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 4
            queue.qualityOfService = .userInitiated
            let group = DispatchGroup()
            let results = FolderParseResults()

            for candidate in needsParsing {
                group.enter()
                queue.addOperation {
                    if let record = parseFolderCandidate(candidate) {
                        results.set(record, for: candidate.path)
                    }
                    group.leave()
                }
            }
            group.wait()
            parsed = results.snapshot()

            for candidate in needsParsing {
                if let record = parsed[candidate.path] {
                    index.entries[candidate.path] = record
                } else {
                    index.entries.removeValue(forKey: candidate.path)
                    if let artworkURL = folderArtworkFileURL(for: folderSongID(forPath: candidate.path)) {
                        try? fileManager.removeItem(at: artworkURL)
                    }
                }
            }
        }

        saveFolderIndex(index)

        var results: [Song] = []
        results.reserveCapacity(reused.count + parsed.count)
        for (candidate, record) in reused {
            results.append(makeFolderSong(from: candidate, record: record))
        }
        for candidate in needsParsing {
            if let record = parsed[candidate.path] {
                results.append(makeFolderSong(from: candidate, record: record))
            }
        }

        return results.sorted {
            let byTitle = $0.title.localizedCaseInsensitiveCompare($1.title)
            if byTitle == .orderedSame {
                return $0.artistName.localizedCaseInsensitiveCompare($1.artistName) == .orderedAscending
            }
            return byTitle == .orderedAscending
        }
    }

    private static let losslessAudioCodecs: Set<UInt32> = [
        0x6C70636D, // lpcm
        0x616C6163, // alac
        0x666C6163, // flac
        0x696E3234, // in24
        0x696E3332, // in32
        0x666C3332, // fl32
        0x666C3634  // fl64
    ]

    private static func losslessAudioInfo(
        _ asset: AVAsset,
        fileExtension: String,
        flacTags: FolderTags?
    ) -> (isLossless: Bool, quality: String?) {
        var sampleRate = flacTags?.sampleRate
        var bitsPerSample = flacTags?.bitsPerSample
        var codecName: String?
        var detectedLossless: Bool?

        if let track = asset.tracks(withMediaType: .audio).first,
           let description = track.formatDescriptions.first {
            let format = description as! CMFormatDescription
            let subType = CMFormatDescriptionGetMediaSubType(format)
            detectedLossless = losslessAudioCodecs.contains(subType)
            codecName = losslessCodecName(for: subType)

            if let asbdPointer = CMAudioFormatDescriptionGetStreamBasicDescription(format) {
                let asbd = asbdPointer.pointee
                if sampleRate == nil, asbd.mSampleRate > 0 {
                    sampleRate = Int(asbd.mSampleRate.rounded())
                }
                if bitsPerSample == nil, asbd.mBitsPerChannel > 0 {
                    bitsPerSample = Int(asbd.mBitsPerChannel)
                }
            }
        }

        let fallbackLosslessExtensions: Set<String> = ["flac", "wav", "wave", "aif", "aiff", "aifc"]
        let isLossless = detectedLossless ?? fallbackLosslessExtensions.contains(fileExtension)
        guard isLossless else { return (false, nil) }

        if let bitsPerSample, bitsPerSample > 0, let sampleRate, sampleRate > 0 {
            let khz = Double(sampleRate) / 1000.0
            let rateText = abs(khz - khz.rounded()) < 0.05
                ? String(format: "%.0f kHz", khz)
                : String(format: "%.1f kHz", khz)
            return (true, "\(bitsPerSample)-bit/\(rateText)")
        }
        return (true, codecName)
    }

    private static func losslessCodecName(for subType: UInt32) -> String? {
        switch subType {
        case 0x616C6163: return "ALAC"
        case 0x666C6163: return "FLAC"
        case 0x6C70636D, 0x696E3234, 0x696E3332, 0x666C3332, 0x666C3634: return "PCM"
        default: return nil
        }
    }

    private static func extractTrackNumber(from asset: AVAsset, flacTags: FolderTags?) -> Int {
        if let track = flacTags?.trackNumber, track > 0 {
            return track
        }

        let metadata = asset.metadata
        for identifier in [AVMetadataIdentifier.iTunesMetadataTrackNumber, .id3MetadataTrackNumber] {
            guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else {
                continue
            }
            if let number = item.numberValue?.intValue, number > 0 {
                return number
            }
            if let string = item.stringValue, let parsed = parseTrackNumberString(string) {
                return parsed
            }
            if let data = item.dataValue, let parsed = parseTrackNumberData(data) {
                return parsed
            }
        }
        return 0
    }

    private static func parseTrackNumberString(_ raw: String) -> Int? {
        let firstComponent = raw.split(separator: "/").first.map(String.init) ?? raw
        let digits = firstComponent.filter { $0.isNumber }
        guard !digits.isEmpty, let value = Int(digits), value > 0 else { return nil }
        return value
    }

    private static func parseTrackNumberData(_ data: Data) -> Int? {
        let bytes = [UInt8](data)
        if bytes.count >= 4 {
            let value = (Int(bytes[2]) << 8) | Int(bytes[3])
            if value > 0, value < 1000 { return value }
        }
        if let string = String(data: data, encoding: .utf8) {
            return parseTrackNumberString(string)
        }
        return nil
    }

    // MARK: Genre metadata

    private static func extractGenre(from asset: AVAsset, flacTags: FolderTags?) -> String? {
        if let flacGenre = flacTags?.genre, let parsed = normalizedGenreText(flacGenre) {
            return parsed
        }

        let metadata = asset.metadata
        let textIdentifiers: [AVMetadataIdentifier] = [
            .iTunesMetadataUserGenre,
            .id3MetadataContentType,
            .quickTimeMetadataGenre,
            .quickTimeUserDataGenre
        ]
        for identifier in textIdentifiers {
            guard let item = AVMetadataItem.metadataItems(
                from: metadata,
                filteredByIdentifier: identifier
            ).first else { continue }
            if let string = item.stringValue, let parsed = normalizedGenreText(string) {
                return parsed
            }
        }

        if let item = AVMetadataItem.metadataItems(
            from: metadata,
            filteredByIdentifier: .iTunesMetadataPredefinedGenre
        ).first {
            if let number = item.numberValue?.intValue, number > 0,
               let name = id3GenreName(for: number - 1) {
                return name
            }
            if let string = item.stringValue, let parsed = normalizedGenreText(string) {
                return parsed
            }
        }
        return nil
    }

    /// Handles plain text genres and ID3 TCON numeric references like "(17)" or "17".
    private static func normalizedGenreText(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("("), let close = trimmed.firstIndex(of: ")") {
            let numeric = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let trailing = String(trimmed[trimmed.index(after: close)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !trailing.isEmpty { return trailing }
            if let id = Int(numeric), let name = id3GenreName(for: id) { return name }
            if numeric.uppercased() == "RX" { return "Remix" }
            if numeric.uppercased() == "CR" { return "Cover" }
        }

        if let id = Int(trimmed), let name = id3GenreName(for: id) {
            return name
        }
        return trimmed
    }

    private static func id3GenreName(for index: Int) -> String? {
        guard id3Genres.indices.contains(index) else { return nil }
        return id3Genres[index]
    }

    private static let id3Genres: [String] = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge",
        "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies", "Other", "Pop", "R&B",
        "Rap", "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska",
        "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop",
        "Vocal", "Jazz+Funk", "Fusion", "Trance", "Classical", "Instrumental", "Acid",
        "House", "Game", "Sound Clip", "Gospel", "Noise", "AlternRock", "Bass", "Soul",
        "Punk", "Space", "Meditative", "Instrumental Pop", "Instrumental Rock", "Ethnic",
        "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance",
        "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40",
        "Christian Rap", "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave",
        "Psychedelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal", "Acid Punk",
        "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock", "Folk",
        "Folk-Rock", "National Folk", "Swing", "Fast Fusion", "Bebob", "Latin", "Revival",
        "Celtic", "Bluegrass", "Avantgarde", "Gothic Rock", "Progressive Rock",
        "Psychedelic Rock", "Symphonic Rock", "Slow Rock", "Big Band", "Chorus",
        "Easy Listening", "Acoustic", "Humour", "Speech", "Chanson", "Opera",
        "Chamber Music", "Sonata", "Symphony", "Booty Bass", "Primus", "Porn Groove",
        "Satire", "Slow Jam", "Club", "Tango", "Samba", "Folklore", "Ballad",
        "Power Ballad", "Rhythmic Soul", "Freestyle", "Duet", "Punk Rock", "Drum Solo",
        "A capella", "Euro-House", "Dance Hall", "Goa", "Drum & Bass", "Club-House",
        "Hardcore", "Terror", "Indie", "BritPop", "Other", "Polsk Punk", "Beat",
        "Christian Gangsta Rap", "Heavy Metal", "Black Metal", "Crossover",
        "Contemporary Christian", "Christian Rock", "Merengue", "Salsa",
        "Thrash Metal", "Anime", "JPop", "Synthpop"
    ]

    // MARK: Embedded production credits

    private static func appendCredit(role: String, value: String, to credits: inout [AudioCredit]) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let duplicate = credits.contains {
            $0.role == role && $0.value.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        if !duplicate {
            credits.append(AudioCredit(role: role, value: trimmed))
        }
    }

    private static func extractCredits(from asset: AVAsset, flacTags: FolderTags?) -> [AudioCredit] {
        var credits = flacTags?.credits ?? []

        let mappings: [(AVMetadataIdentifier, String)] = [
            (.iTunesMetadataRecordCompany, "Record Label"),
            (.iTunesMetadataPublisher, "Record Label"),
            (.id3MetadataPublisher, "Record Label"),
            (.quickTimeMetadataPublisher, "Record Label"),
            (.quickTimeUserDataPublisher, "Record Label"),
            (.commonIdentifierPublisher, "Record Label"),
            (.iTunesMetadataProducer, "Producer"),
            (.iTunesMetadataExecProducer, "Producer"),
            (.quickTimeMetadataProducer, "Producer"),
            (.quickTimeUserDataProducer, "Producer"),
            (.iTunesMetadataSoundEngineer, "Engineer"),
            (.iTunesMetadataCopyright, "Copyright"),
            (.id3MetadataCopyright, "Copyright"),
            (.id3MetadataCopyrightInformation, "Copyright"),
            (.commonIdentifierCopyrights, "Copyright"),
            (.quickTimeMetadataCopyright, "Copyright"),
            (.quickTimeUserDataCopyright, "Copyright")
        ]

        for (identifier, role) in mappings {
            let items = AVMetadataItem.metadataItems(from: asset.metadata, filteredByIdentifier: identifier)
            for item in items {
                if let text = item.stringValue {
                    appendCredit(role: role, value: text, to: &credits)
                }
            }
        }
        return credits
    }

    // MARK: Explicit metadata detection

    private static func explicitFlag(
        asset: AVAsset,
        fileExtension: String,
        flacTags: FolderTags?,
        url: URL
    ) -> Bool {
        if let explicit = flacTags?.isExplicit {
            return explicit
        }

        if let item = AVMetadataItem.metadataItems(
            from: asset.metadata,
            filteredByIdentifier: .iTunesMetadataContentRating
        ).first {
            if let number = item.numberValue?.intValue {
                if number == 1 || number == 4 { return true }
                if number == 0 || number == 2 { return false }
            }
            if let string = item.stringValue, let parsed = parseExplicitValue(string) {
                return parsed
            }
            if let data = item.dataValue {
                if let first = data.first {
                    if first == 1 || first == 4 { return true }
                    if first == 0 || first == 2 { return false }
                }
                if let string = String(data: data, encoding: .utf8),
                   let parsed = parseExplicitValue(string) {
                    return parsed
                }
            }
        }

        if fileExtension == "mp3", let parsed = parseID3Explicit(from: url) {
            return parsed
        }
        return false
    }

    private static func parseExplicitValue(_ raw: String) -> Bool? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "1", "4", "true", "yes", "explicit", "explicit content":
            return true
        case "0", "2", "false", "no", "clean", "none":
            return false
        default:
            return nil
        }
    }

    private static func parseID3Explicit(from url: URL) -> Bool? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let headerData = try? handle.read(upToCount: 10), headerData.count == 10 else {
            return nil
        }
        let header = [UInt8](headerData)
        guard header[0] == 0x49, header[1] == 0x44, header[2] == 0x33 else { return nil }

        let major = Int(header[3])
        let flags = header[5]
        let tagSize = synchsafeValue(header, 6)
        guard major >= 2, tagSize > 0, tagSize <= 8 * 1024 * 1024,
              let tagData = try? handle.read(upToCount: tagSize) else {
            return nil
        }
        let bytes = [UInt8](tagData)
        var offset = 0

        if flags & 0x40 != 0 {
            guard offset + 4 <= bytes.count else { return nil }
            if major == 4 {
                let extSize = synchsafeValue(bytes, offset)
                offset += max(extSize, 4)
            } else {
                let extSize = bigEndian32(bytes, offset)
                offset += 4 + extSize
            }
        }

        while offset + 6 <= bytes.count {
            let idLength = major == 2 ? 3 : 4
            let headerLength = major == 2 ? 6 : 10
            guard offset + headerLength <= bytes.count else { break }

            let idBytes = Array(bytes[offset..<(offset + idLength)])
            if idBytes.allSatisfy({ $0 == 0 }) { break }
            let id = String(bytes: idBytes, encoding: .ascii) ?? ""

            let frameSize: Int
            if major == 2 {
                frameSize = (Int(bytes[offset + 3]) << 16)
                    | (Int(bytes[offset + 4]) << 8)
                    | Int(bytes[offset + 5])
            } else if major == 4 {
                frameSize = synchsafeValue(bytes, offset + 4)
            } else {
                frameSize = bigEndian32(bytes, offset + 4)
            }
            guard frameSize > 0, offset + headerLength + frameSize <= bytes.count else { break }

            if id == "TXXX" || id == "TXX" {
                let start = offset + headerLength
                let payload = Array(bytes[start..<(start + frameSize)])
                if let (description, value) = parseID3UserText(payload) {
                    let key = description.uppercased()
                    if key.contains("ITUNESADVISORY") || key.contains("CONTENTADVISORY") || key.contains("EXPLICIT"),
                       let parsed = parseExplicitValue(value) {
                        return parsed
                    }
                }
            }
            offset += headerLength + frameSize
        }
        return nil
    }

    private static func synchsafeValue(_ bytes: [UInt8], _ offset: Int) -> Int {
        guard offset + 3 < bytes.count else { return 0 }
        return ((Int(bytes[offset]) & 0x7F) << 21)
            | ((Int(bytes[offset + 1]) & 0x7F) << 14)
            | ((Int(bytes[offset + 2]) & 0x7F) << 7)
            | (Int(bytes[offset + 3]) & 0x7F)
    }

    private static func bigEndian32(_ bytes: [UInt8], _ offset: Int) -> Int {
        guard offset + 3 < bytes.count else { return 0 }
        return (Int(bytes[offset]) << 24)
            | (Int(bytes[offset + 1]) << 16)
            | (Int(bytes[offset + 2]) << 8)
            | Int(bytes[offset + 3])
    }

    private static func parseID3UserText(_ bytes: [UInt8]) -> (String, String)? {
        guard let encoding = bytes.first, bytes.count > 1 else { return nil }
        let unit = (encoding == 1 || encoding == 2) ? 2 : 1
        let start = 1
        var position = start

        while position + unit <= bytes.count {
            if unit == 1 {
                if bytes[position] == 0 { break }
            } else if bytes[position] == 0 && bytes[position + 1] == 0 {
                break
            }
            position += unit
        }
        guard position + unit <= bytes.count else { return nil }

        let descriptionBytes = Array(bytes[start..<position])
        position += unit
        let valueBytes = position < bytes.count ? Array(bytes[position...]) : []

        let description = decodeID3Text(descriptionBytes, encoding: encoding) ?? ""
        let value = decodeID3Text(valueBytes, encoding: encoding) ?? ""
        return (description, value)
    }

    private static func decodeID3Text(_ bytes: [UInt8], encoding: UInt8) -> String? {
        let data = Data(bytes)
        switch encoding {
        case 0:
            return String(data: data, encoding: .isoLatin1)
        case 1:
            return String(data: data, encoding: .utf16)
        case 2:
            return String(data: data, encoding: .utf16BigEndian)
        case 3:
            return String(data: data, encoding: .utf8)
        default:
            return String(data: data, encoding: .utf8)
        }
    }

    // MARK: FLAC metadata fallback

    /// AVFoundation's common metadata does not always expose FLAC Vorbis comments or
    /// embedded pictures, so read the FLAC metadata blocks directly as a fallback.
    private static func readFLACTags(from url: URL) -> FolderTags? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let magic = try? handle.read(upToCount: 4), magic == Data("fLaC".utf8) else {
            return nil
        }

        var tags = FolderTags()
        var foundFrontCover = false

        while true {
            guard let header = try? handle.read(upToCount: 4), header.count == 4 else { break }
            let bytes = [UInt8](header)
            let isLast = (bytes[0] & 0x80) != 0
            let type = bytes[0] & 0x7F
            let length = (Int(bytes[1]) << 16) | (Int(bytes[2]) << 8) | Int(bytes[3])

            if type == 0, let block = try? handle.read(upToCount: length), block.count == length {
                parseFLACStreamInfo(block, into: &tags)
            } else if type == 4, let block = try? handle.read(upToCount: length), block.count == length {
                parseVorbisComments(block, into: &tags)
            } else if type == 6, let block = try? handle.read(upToCount: length), block.count == length {
                if let picture = parseFLACPicture(block, isFrontCover: &foundFrontCover) {
                    tags.artwork = picture
                }
            } else {
                let nextOffset = handle.offsetInFile + UInt64(length)
                guard (try? handle.seek(toOffset: nextOffset)) != nil else { break }
            }

            if isLast { break }
        }
        return tags
    }

    private static func parseFLACStreamInfo(_ block: Data, into tags: inout FolderTags) {
        guard block.count >= 14 else { return }
        let base = block.startIndex
        let b10 = Int(block[base + 10])
        let b11 = Int(block[base + 11])
        let b12 = Int(block[base + 12])
        let b13 = Int(block[base + 13])
        let sampleRate = (b10 << 12) | (b11 << 4) | (b12 >> 4)
        let bitsPerSample = (((b12 & 0x01) << 4) | (b13 >> 4)) + 1
        if sampleRate > 0 { tags.sampleRate = sampleRate }
        if bitsPerSample > 0 { tags.bitsPerSample = bitsPerSample }
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let base = data.startIndex + offset
        let b0 = Int(data[base])
        let b1 = Int(data[base + 1])
        let b2 = Int(data[base + 2])
        let b3 = Int(data[base + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let base = data.startIndex + offset
        let b0 = Int(data[base])
        let b1 = Int(data[base + 1])
        let b2 = Int(data[base + 2])
        let b3 = Int(data[base + 3])
        return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
    }

    private static func parseVorbisComments(_ block: Data, into tags: inout FolderTags) {
        var offset = 0
        guard let vendorLength = readUInt32LE(block, at: offset) else { return }
        offset += 4
        guard offset + vendorLength <= block.count else { return }
        offset += vendorLength
        guard let commentCount = readUInt32LE(block, at: offset) else { return }
        offset += 4

        for _ in 0..<min(commentCount, 256) {
            guard let length = readUInt32LE(block, at: offset) else { return }
            offset += 4
            guard length >= 0, offset + length <= block.count else { return }
            let start = block.startIndex + offset
            let raw = block.subdata(in: start..<(start + length))
            offset += length

            guard let comment = String(data: raw, encoding: .utf8),
                  let equalsIndex = comment.firstIndex(of: "=") else { continue }
            let key = comment[..<equalsIndex].uppercased()
            let value = String(comment[comment.index(after: equalsIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }

            switch key {
            case "TITLE":
                if tags.title == nil { tags.title = value }
            case "ARTIST":
                if tags.artist == nil { tags.artist = value }
            case "ALBUM":
                if tags.album == nil { tags.album = value }
            case "GENRE":
                if let existing = tags.genre {
                    if existing.caseInsensitiveCompare(value) != .orderedSame {
                        tags.genre = "\(existing); \(value)"
                    }
                } else {
                    tags.genre = value
                }
            case "LABEL", "RECORDLABEL", "RECORD LABEL", "PUBLISHER", "ORGANIZATION":
                appendCredit(role: "Record Label", value: value, to: &tags.credits)
            case "STUDIO", "RECORDINGSTUDIO", "RECORDING STUDIO", "RECORDEDAT",
                 "RECORDED AT", "RECORDEDIN", "RECORDED IN", "RECORDINGLOCATION",
                 "RECORDING LOCATION":
                appendCredit(role: "Recording Studio", value: value, to: &tags.credits)
            case "PRODUCER", "PRODUCEDBY", "PRODUCED BY":
                appendCredit(role: "Producer", value: value, to: &tags.credits)
            case "ENGINEER", "RECORDINGENGINEER", "RECORDING ENGINEER":
                appendCredit(role: "Engineer", value: value, to: &tags.credits)
            case "MIXEDBY", "MIXED BY", "MIXENGINEER", "MIX ENGINEER":
                appendCredit(role: "Mixed By", value: value, to: &tags.credits)
            case "MASTEREDBY", "MASTERED BY", "MASTERINGENGINEER", "MASTERING ENGINEER":
                appendCredit(role: "Mastered By", value: value, to: &tags.credits)
            case "COPYRIGHT", "COPYRIGHTNOTICE", "COPYRIGHT NOTICE":
                appendCredit(role: "Copyright", value: value, to: &tags.credits)
            case "TRACKNUMBER":
                if tags.trackNumber == nil {
                    tags.trackNumber = Int(value.split(separator: "/").first ?? "")
                }
            case "SYNLYRICS", "SYNCEDLYRICS", "SYNCLYRICS":
                if tags.syncedLyrics == nil { tags.syncedLyrics = value }
            case "LYRICS", "UNSYNCEDLYRICS":
                if tags.lyrics == nil { tags.lyrics = value }
            case "ITUNESADVISORY", "CONTENTADVISORY", "EXPLICIT":
                if let explicit = parseExplicitValue(value) {
                    if explicit { tags.isExplicit = true }
                    else if tags.isExplicit == nil { tags.isExplicit = false }
                }
            default:
                break
            }
        }
    }

    private static func parseFLACPicture(_ block: Data, isFrontCover: inout Bool) -> Data? {
        var offset = 0
        guard let pictureType = readUInt32BE(block, at: offset) else { return nil }
        offset += 4
        if pictureType != 3 && isFrontCover { return nil }

        guard let mimeLength = readUInt32BE(block, at: offset) else { return nil }
        offset += 4
        guard mimeLength >= 0, offset + mimeLength <= block.count else { return nil }
        offset += mimeLength

        guard let descriptionLength = readUInt32BE(block, at: offset) else { return nil }
        offset += 4
        guard descriptionLength >= 0, offset + descriptionLength <= block.count else { return nil }
        offset += descriptionLength

        // Width, height, color depth, indexed colors.
        guard offset + 16 <= block.count else { return nil }
        offset += 16

        guard let dataLength = readUInt32BE(block, at: offset) else { return nil }
        offset += 4
        guard dataLength > 0, offset + dataLength <= block.count else { return nil }

        let start = block.startIndex + offset
        let picture = block.subdata(in: start..<(start + dataLength))
        if pictureType == 3 { isFrontCover = true }
        return picture
    }

    private static func extractEmbeddedLyrics(from asset: AVAsset, flacTags: FolderTags?) -> String? {
        // Prefer timed/synced lyrics when a file embeds both plain and synced fields.
        if let synced = normalizedLyrics(flacTags?.syncedLyrics) {
            return synced
        }
        if let flacLyrics = normalizedLyrics(flacTags?.lyrics) {
            return flacLyrics
        }

        let identifiers: [AVMetadataIdentifier] = [
            .iTunesMetadataLyrics,
            .id3MetadataUnsynchronizedLyric
        ]
        let metadata = asset.metadata

        for identifier in identifiers {
            guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else {
                continue
            }
            if let text = normalizedLyrics(item.stringValue) {
                return text
            }
            if let data = item.dataValue, let decoded = decodeID3LyricsData(data),
               let text = normalizedLyrics(decoded) {
                return text
            }
        }
        return nil
    }

    private static func normalizedLyrics(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    private static func decodeID3LyricsData(_ data: Data) -> String? {
        guard data.count > 4 else { return nil }
        let base = data.startIndex
        let encoding = data[base]
        var offset = 4 // encoding byte + 3-byte language code

        let terminator: [UInt8]
        let unit: Int
        switch encoding {
        case 1, 2:
            terminator = [0, 0]
            unit = 2
        default:
            terminator = [0]
            unit = 1
        }

        while offset + unit <= data.count {
            let slice = data[(base + offset)..<(base + offset + unit)]
            if Array(slice) == terminator {
                offset += unit
                break
            }
            offset += unit
        }
        guard base + offset < data.endIndex else { return nil }

        let payload = data.subdata(in: (base + offset)..<data.endIndex)
        switch encoding {
        case 0:
            return String(data: payload, encoding: .isoLatin1)
        case 1:
            return String(data: payload, encoding: .utf16)
        case 2:
            return String(data: payload, encoding: .utf16BigEndian)
        case 3:
            return String(data: payload, encoding: .utf8)
        default:
            return String(data: payload, encoding: .utf8)
        }
    }

    /// Downsamples embedded folder artwork once during scanning so song models do
    /// not retain full-resolution cover images in memory.
    private static func compressedArtworkData(_ data: Data?, maxDimension: CGFloat = 2200) -> Data? {
        guard let data, let image = UIImage(data: data) else { return nil }
        let width = max(image.size.width, 1)
        let height = max(image.size.height, 1)
        let scale = min(1, maxDimension / max(width, height))
        let target = CGSize(
            width: max(1, (width * scale).rounded()),
            height: max(1, (height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.86)
    }

    private static func fetchPlaylists() -> [Playlist] {
        let collections = MPMediaQuery.playlists().collections ?? []
        var seen = Set<MPMediaEntityPersistentID>()
        var result: [Playlist] = []

        for collection in collections {
            guard let mediaPlaylist = collection as? MPMediaPlaylist else { continue }
            let songs = collection.items
                .filter { $0.playbackDuration > 0 }
                .map { Song(mediaItem: $0) }
            guard !songs.isEmpty else { continue }

            let title = displayString(mediaPlaylist.name, fallback: "Playlist")
            let rawID = mediaPlaylist.persistentID
            let id = rawID != 0 ? rawID : syntheticMediaID("playlist|\(title.lowercased())")
            guard seen.insert(id).inserted else { continue }

            result.append(
                Playlist(
                    id: id,
                    title: title,
                    artworkItem: songs.first(where: { $0.mediaItem?.artwork != nil })?.mediaItem,
                    songs: songs,
                    artworkFileURL: nil,
                    isCustom: false,
                    dateAddedOverride: nil
                )
            )
        }

        return result.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }
}
