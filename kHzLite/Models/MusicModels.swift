import Foundation
import MediaPlayer

// MARK: - Model helpers

/// Returns a trimmed non-empty string, or the supplied fallback.
func displayString(_ value: String?, fallback: String) -> String {
    guard let value else { return fallback }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
}

/// Deterministic 64-bit identifier for library items that lack a persistent ID.
/// The top bit is always set so synthetic IDs cannot collide with Apple's IDs.
func syntheticMediaID(_ text: String) -> UInt64 {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    return hash | 0x8000000000000000
}

// MARK: - Library models (Apple Music library + app folder)

enum SongSource: String, Hashable {
    case appleMusic
    case folder
    case navidrome
    case jellyfin

    var isRemoteServer: Bool {
        self == .navidrome || self == .jellyfin
    }

    var usesAVPlayer: Bool {
        self != .appleMusic
    }

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .folder: return "Stash"
        case .navidrome: return "Navidrome"
        case .jellyfin: return "Jellyfin"
        }
    }
}

/// Embedded production credit such as record label or recording studio.
struct AudioCredit: Codable, Hashable, Identifiable {
    let role: String
    let value: String

    var id: String { "\(role)|\(value)" }
}

enum LibrarySourceFilter: String, CaseIterable, Identifiable {
    case all
    case appleMusic
    case folder
    case navidrome
    case jellyfin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Sources"
        case .appleMusic: return "Apple Music"
        case .folder: return "Stash Folder"
        case .navidrome: return "Navidrome"
        case .jellyfin: return "Jellyfin"
        }
    }

    var source: SongSource? {
        switch self {
        case .all: return nil
        case .appleMusic: return .appleMusic
        case .folder: return .folder
        case .navidrome: return .navidrome
        case .jellyfin: return .jellyfin
        }
    }

    func matches(_ source: SongSource) -> Bool {
        self == .all || self.source == source
    }
}

/// A song from either the user's Apple Music / MediaPlayer library or the app folder.
struct Song: Identifiable, Hashable {
    let source: SongSource
    let id: MPMediaEntityPersistentID
    let mediaItem: MPMediaItem?
    let fileURL: URL?
    let localArtworkData: Data?
    let localArtworkFileURL: URL?
    let localLyrics: String?
    let remoteFilename: String?
    let title: String
    let artistName: String
    let albumArtistName: String
    let albumTitle: String
    let albumID: MPMediaEntityPersistentID
    let artistID: MPMediaEntityPersistentID
    let trackNumber: Int
    let discNumber: Int
    let duration: TimeInterval
    let isLossless: Bool
    let losslessQuality: String?
    let isExplicit: Bool
    let genre: String
    let dateAdded: Date
    let playCount: Int
    let year: Int?
    let credits: [AudioCredit]

    var isAppleMusic: Bool { source == .appleMusic }
    var usesAVPlayer: Bool { source.usesAVPlayer }

    init(mediaItem: MPMediaItem) {
        let resolvedTitle = displayString(mediaItem.title, fallback: "Unknown Song")
        let resolvedArtist = displayString(mediaItem.artist ?? mediaItem.albumArtist, fallback: "Unknown Artist")
        let resolvedAlbumArtist = displayString(mediaItem.albumArtist ?? mediaItem.artist, fallback: "Unknown Artist")
        let resolvedAlbumTitle = displayString(mediaItem.albumTitle, fallback: "Unknown Album")

        self.source = .appleMusic
        self.id = mediaItem.persistentID
        self.mediaItem = mediaItem
        self.fileURL = nil
        self.localArtworkData = nil
        self.localArtworkFileURL = nil
        self.localLyrics = nil
        self.remoteFilename = nil
        self.title = resolvedTitle
        self.artistName = resolvedArtist
        self.albumArtistName = resolvedAlbumArtist
        self.albumTitle = resolvedAlbumTitle
        self.albumID = mediaItem.albumPersistentID != 0
            ? mediaItem.albumPersistentID
            : syntheticMediaID("album|\(resolvedAlbumTitle.lowercased())|\(resolvedAlbumArtist.lowercased())")
        // Artist grouping is name-based so the same artist from Apple Music and the
        // app folder appears as one mutual artist with separate source albums.
        self.artistID = syntheticMediaID("artist|\(resolvedArtist.lowercased())")
        self.trackNumber = mediaItem.albumTrackNumber
        self.discNumber = mediaItem.discNumber
        self.duration = max(mediaItem.playbackDuration, 0)
        self.isLossless = false
        self.losslessQuality = nil
        self.isExplicit = mediaItem.isExplicitItem
        self.genre = displayString(mediaItem.genre, fallback: "Music")
        self.dateAdded = mediaItem.dateAdded
        self.playCount = mediaItem.playCount
        self.year = mediaItem.releaseDate.map { Calendar.current.component(.year, from: $0) }
        self.credits = []
    }

    init(
        localFileURL: URL,
        relativePath: String? = nil,
        title: String?,
        artistName: String?,
        albumTitle: String?,
        duration: TimeInterval,
        trackNumber: Int = 0,
        discNumber: Int = 0,
        genre: String? = nil,
        year: Int? = nil,
        isLossless: Bool = false,
        losslessQuality: String? = nil,
        isExplicit: Bool = false,
        dateAdded: Date = Date(),
        artworkData: Data? = nil,
        artworkFileURL: URL? = nil,
        lyrics: String? = nil,
        credits: [AudioCredit] = []
    ) {
        let standardizedPath = localFileURL.standardizedFileURL.path
        let identityPath = relativePath ?? standardizedPath
        let resolvedTitle = displayString(title, fallback: localFileURL.deletingPathExtension().lastPathComponent)
        let resolvedArtist = displayString(artistName, fallback: "Unknown Artist")
        let resolvedAlbumTitle = displayString(albumTitle, fallback: "Unknown Album")

        self.source = .folder
        // IDs are based on the Documents-relative path so they stay stable even if
        // the app sandbox container UUID changes between launches/updates.
        self.id = syntheticMediaID("folder|\(identityPath)")
        self.mediaItem = nil
        self.fileURL = localFileURL
        self.localArtworkData = artworkData
        self.localArtworkFileURL = artworkFileURL
        self.localLyrics = lyrics
        self.remoteFilename = nil
        self.title = resolvedTitle
        self.artistName = resolvedArtist
        self.albumArtistName = resolvedArtist
        self.albumTitle = resolvedAlbumTitle
        // Source-prefixed album IDs keep folder albums as separate entries from
        // Apple Music albums with the same title. Artist IDs stay name-based so both
        // albums live under the same mutual artist when the artist name matches.
        self.albumID = syntheticMediaID("folder-album|\(resolvedAlbumTitle.lowercased())|\(resolvedArtist.lowercased())")
        self.artistID = syntheticMediaID("artist|\(resolvedArtist.lowercased())")
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = max(duration, 0)
        self.isLossless = isLossless
        self.losslessQuality = losslessQuality
        self.isExplicit = isExplicit
        self.genre = displayString(genre, fallback: "Music")
        self.dateAdded = dateAdded
        self.playCount = 0
        self.year = year
        self.credits = credits
    }

    init(
        remoteSource: SongSource,
        remoteSongID: String,
        remoteAlbumID: String,
        title: String?,
        artistName: String?,
        albumTitle: String?,
        duration: TimeInterval,
        trackNumber: Int = 0,
        discNumber: Int = 0,
        genre: String? = nil,
        year: Int? = nil,
        isExplicit: Bool = false,
        dateAdded: Date = Date(),
        streamURL: URL?,
        artworkURL: URL?,
        remoteFilename: String? = nil
    ) {
        let resolvedTitle = displayString(title, fallback: "Unknown Song")
        let resolvedArtist = displayString(artistName, fallback: "Unknown Artist")
        let resolvedAlbumTitle = displayString(albumTitle, fallback: "Unknown Album")

        self.source = remoteSource
        self.id = syntheticMediaID("\(remoteSource.rawValue)|\(remoteSongID)")
        self.mediaItem = nil
        self.fileURL = streamURL
        self.localArtworkData = nil
        self.localArtworkFileURL = artworkURL
        self.localLyrics = nil
        self.remoteFilename = remoteFilename
        self.title = resolvedTitle
        self.artistName = resolvedArtist
        self.albumArtistName = resolvedArtist
        self.albumTitle = resolvedAlbumTitle
        self.albumID = syntheticMediaID("\(remoteSource.rawValue)-album|\(remoteAlbumID)")
        self.artistID = syntheticMediaID("artist|\(resolvedArtist.lowercased())")
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = max(duration, 0)
        self.isLossless = false
        self.losslessQuality = nil
        self.isExplicit = isExplicit
        self.genre = displayString(genre, fallback: "Music")
        self.dateAdded = dateAdded
        self.playCount = 0
        self.year = year
        self.credits = []
    }

    static func == (lhs: Song, rhs: Song) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// An album grouped from the user's library songs. Albums are grouped per source so
/// an album present in both Apple Music and the app folder yields two entries.
struct Album: Identifiable, Hashable {
    let id: MPMediaEntityPersistentID
    let source: SongSource
    let title: String
    let artistName: String
    let artistID: MPMediaEntityPersistentID?
    let genre: String
    let year: Int?
    let artworkItem: MPMediaItem?
    let artworkData: Data?
    let artworkFileURL: URL?
    let songs: [Song]

    var totalDuration: TimeInterval { songs.totalDuration }
    var dateAdded: Date { songs.map(\.dateAdded).max() ?? .distantPast }
    var isExplicit: Bool { songs.contains(where: \.isExplicit) }

    static func == (lhs: Album, rhs: Album) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// An artist grouped from the user's library songs, kept separate per source.
struct Artist: Identifiable, Hashable {
    let id: MPMediaEntityPersistentID
    let source: SongSource
    let name: String
    let artworkItem: MPMediaItem?
    let artworkData: Data?
    let artworkFileURL: URL?
    let songs: [Song]
    let albums: [Album]

    var dateAdded: Date { songs.map(\.dateAdded).max() ?? .distantPast }

    var topSongs: [Song] {
        songs.sorted { lhs, rhs in
            if lhs.playCount == rhs.playCount {
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            return lhs.playCount > rhs.playCount
        }
    }

    static func == (lhs: Artist, rhs: Artist) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A playlist that already exists in the user's Apple Music library.
struct Playlist: Identifiable, Hashable {
    let id: MPMediaEntityPersistentID
    let title: String
    let artworkItem: MPMediaItem?
    let songs: [Song]
    var artworkFileURL: URL? = nil
    var isCustom: Bool = false
    var dateAddedOverride: Date? = nil

    var totalDuration: TimeInterval { songs.totalDuration }
    var dateAdded: Date { dateAddedOverride ?? songs.map(\.dateAdded).max() ?? .distantPast }

    static func == (lhs: Playlist, rhs: Playlist) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension String {
    /// Formats semicolon-separated genre metadata for display with a bullet between
    /// genres (for example "Pop; Rock" becomes "Pop • Rock").
    var formattedGenreList: String {
        let parts = split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var unique: [String] = []
        for part in parts where !unique.contains(where: {
            $0.caseInsensitiveCompare(part) == .orderedSame
        }) {
            unique.append(part)
        }
        return unique.isEmpty ? self : unique.joined(separator: " • ")
    }
}

// MARK: - Formatting helpers

extension TimeInterval {
    /// `m:ss` representation, e.g. `3:07`.
    var playbackTime: String {
        let total = max(0, Int(self.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// `-m:ss` countdown representation used by the Now Playing scrubber.
    var remainingPlaybackTime: String {
        "-" + max(0, self).playbackTime
    }

    /// Compact description such as `2 min` or `1 hr 4 min`.
    var compactDuration: String {
        let minutes = Int((self / 60.0).rounded())
        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            return remainder == 0 ? "\(hours) hr" : "\(hours) hr \(remainder) min"
        }
        return "\(max(1, minutes)) min"
    }
}

extension Array where Element == Song {
    var totalDuration: TimeInterval {
        reduce(0) { $0 + $1.duration }
    }
}
