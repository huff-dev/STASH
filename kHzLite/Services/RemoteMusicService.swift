import CryptoKit
import Foundation

enum RemoteMusicService {
    private struct NavidromeAlbumStub: Sendable {
        let id: String
        let name: String
        let artist: String
        let coverArt: String?
        let created: String?
    }

    static func fetchNavidrome(
        serverURL: String,
        username: String,
        password: String
    ) async -> [Song] {
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty, !password.isEmpty else { return [] }

        let salt = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10))
        let token = md5Hex(password + salt)
        let authItems = [
            URLQueryItem(name: "u", value: user),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "Stash")
        ]
        var metadataItems = authItems
        metadataItems.append(URLQueryItem(name: "f", value: "json"))

        let pageSize = 500
        var albums: [NavidromeAlbumStub] = []
        var offset = 0
        while albums.count < 50000 {
            let query = [
                URLQueryItem(name: "type", value: "alphabeticalByName"),
                URLQueryItem(name: "size", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(offset))
            ] + metadataItems
            guard let url = endpointURL(base: base, pathComponents: ["rest", "getAlbumList2.view"], queryItems: query),
                  let root = await getJSON(url),
                  let body = root["subsonic-response"] as? [String: Any],
                  (body["status"] as? String)?.lowercased() == "ok" else {
                break
            }
            let listBody = (body["albumList2"] as? [String: Any])
                ?? (body["albumList"] as? [String: Any])
            let list = listBody?["album"] as? [[String: Any]] ?? []
            for album in list {
                guard let id = stringValue(album["id"]) else { continue }
                albums.append(NavidromeAlbumStub(
                    id: id,
                    name: stringValue(album["name"]) ?? "Unknown Album",
                    artist: stringValue(album["artist"]) ?? "Unknown Artist",
                    coverArt: stringValue(album["coverArt"]),
                    created: stringValue(album["created"])
                ))
            }
            if list.count < pageSize { break }
            offset += pageSize
        }

        let results = await withTaskGroup(of: (Int, [Song]).self) { group in
            var collected: [(Int, [Song])] = []
            var nextIndex = 0
            let concurrency = 6
            while nextIndex < min(concurrency, albums.count) {
                let index = nextIndex
                let album = albums[index]
                group.addTask {
                    let songs = await fetchNavidromeAlbum(
                        album,
                        base: base,
                        authItems: authItems
                    )
                    return (index, songs)
                }
                nextIndex += 1
            }
            while let result = await group.next() {
                collected.append(result)
                if nextIndex < albums.count {
                    let index = nextIndex
                    let album = albums[index]
                    group.addTask {
                        let songs = await fetchNavidromeAlbum(
                            album,
                            base: base,
                            authItems: authItems
                        )
                        return (index, songs)
                    }
                    nextIndex += 1
                }
            }
            return collected.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
        return results
    }

    private static func fetchNavidromeAlbum(
        _ album: NavidromeAlbumStub,
        base: String,
        authItems: [URLQueryItem]
    ) async -> [Song] {
        var metadataItems = authItems
        metadataItems.append(URLQueryItem(name: "f", value: "json"))
        var query = [URLQueryItem(name: "id", value: album.id)] + metadataItems
        guard let url = endpointURL(base: base, pathComponents: ["rest", "getAlbum.view"], queryItems: query),
              let root = await getJSON(url),
              let body = root["subsonic-response"] as? [String: Any],
              (body["status"] as? String)?.lowercased() == "ok",
              let albumData = body["album"] as? [String: Any] else {
            return []
        }
        let rawSongs = albumData["song"] as? [[String: Any]] ?? []
        let albumName = stringValue(albumData["name"]) ?? album.name
        let albumArtist = stringValue(albumData["artist"]) ?? album.artist
        let albumCover = stringValue(albumData["coverArt"]) ?? album.coverArt
        let fallbackDate = parseDate(albumData["created"]) ?? parseDate(album.created) ?? Date()

        var songs: [Song] = []
        for raw in rawSongs {
            guard let songID = stringValue(raw["id"]) else { continue }
            let title = stringValue(raw["title"]) ?? "Unknown Song"
            let artist = stringValue(raw["artist"]) ?? albumArtist
            let songAlbum = stringValue(raw["album"]) ?? albumName
            let track = intValue(raw["track"])
            let disc = intValue(raw["discNumber"])
            let duration = doubleValue(raw["duration"]) ?? 0
            let year = intValue(raw["year"])
            let genre = stringValue(raw["genre"])
            let coverArt = stringValue(raw["coverArt"]) ?? albumCover
            let streamURL: URL?
            if let streamURLValue = endpointURL(
                base: base,
                pathComponents: ["rest", "stream.view"],
                queryItems: [URLQueryItem(name: "id", value: songID)] + authItems
            ) {
                streamURL = streamURLValue
            } else {
                streamURL = nil
            }
            let artworkURL: URL?
            if let coverArt {
                artworkURL = endpointURL(
                    base: base,
                    pathComponents: ["rest", "getCoverArt.view"],
                    queryItems: [
                        URLQueryItem(name: "id", value: coverArt),
                        URLQueryItem(name: "size", value: "1600")
                    ] + authItems
                )
            } else {
                artworkURL = nil
            }
            let dateAdded = Date()
            let rawPath = stringValue(raw["path"])
            let pathFilename = rawPath.map { URL(fileURLWithPath: $0).lastPathComponent }
            let suffix = stringValue(raw["suffix"])?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let remoteFilename: String?
            if let pathFilename, !pathFilename.isEmpty {
                remoteFilename = pathFilename
            } else if let suffix, !suffix.isEmpty {
                remoteFilename = "\(artist) - \(title).\(suffix)"
            } else {
                remoteFilename = nil
            }
            let rawFormat = suffix
                ?? pathFilename.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0).pathExtension }
                ?? stringValue(raw["contentType"])
            let audioInfo = audioMetadata(
                rawFormat: rawFormat,
                contentType: stringValue(raw["contentType"]),
                bitDepth: intValue(raw["bitDepth"]) ?? intValue(raw["bitsPerSample"]),
                sampleRate: doubleValue(raw["samplingRate"]).map { Int($0.rounded()) }
                    ?? doubleValue(raw["sampleRate"]).map { Int($0.rounded()) },
                bitRateKbps: intValue(raw["bitRate"])
            )
            songs.append(Song(
                remoteSource: .navidrome,
                remoteSongID: songID,
                remoteAlbumID: album.id,
                title: title,
                artistName: artist,
                albumTitle: songAlbum,
                duration: duration,
                trackNumber: track ?? 0,
                discNumber: disc ?? 0,
                genre: genre,
                year: year,
                isLossless: audioInfo.isLossless,
                losslessQuality: audioInfo.quality,
                audioFormat: audioInfo.format,
                audioBitrateKbps: audioInfo.bitrateKbps,
                dateAdded: dateAdded,
                streamURL: streamURL,
                artworkURL: artworkURL,
                remoteFilename: remoteFilename
            ))
        }
        return songs
    }

    static func fetchJellyfin(
        serverURL: String,
        username: String,
        password: String
    ) async -> [Song] {
        let base = normalizedJellyfinBase(serverURL)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty else { return [] }

        guard let authURL = endpointURL(base: base, pathComponents: ["Users", "AuthenticateByName"], queryItems: []) else {
            return []
        }
        var authRequest = URLRequest(url: authURL)
        authRequest.httpMethod = "POST"
        authRequest.timeoutInterval = 15
        authRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        authRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        authRequest.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        authRequest.setValue(
            "MediaBrowser Client=\"Stash\", Device=\"iPhone\", DeviceId=\"stash-ios\", Version=\"1.0\"",
            forHTTPHeaderField: "Authorization"
        )
        authRequest.httpBody = try? JSONSerialization.data(withJSONObject: [
            "Username": user,
            "Pw": password
        ])
        guard let authRoot = await getJSON(authRequest),
              let accessToken = stringValue(authRoot["AccessToken"]),
              let userID = (authRoot["User"] as? [String: Any]).flatMap({ stringValue($0["Id"]) }) else {
            return []
        }

        var rawItems: [[String: Any]] = []
        let pageSize = 400
        var startIndex = 0
        while rawItems.count < 200000 {
            let query = [
                URLQueryItem(name: "UserId", value: userID),
                URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
                URLQueryItem(name: "Recursive", value: "true"),
                URLQueryItem(name: "Fields", value: "AudioInfo,MediaSources,MediaStreams,Genres,DateCreated,AlbumId,Album,AlbumArtist,Artists,IndexNumber,ParentIndexNumber,ProductionYear"),
                URLQueryItem(name: "SortBy", value: "SortName"),
                URLQueryItem(name: "SortOrder", value: "Ascending"),
                URLQueryItem(name: "StartIndex", value: String(startIndex)),
                URLQueryItem(name: "Limit", value: String(pageSize))
            ]
            guard let url = endpointURL(base: base, pathComponents: ["Items"], queryItems: query),
                  let root = await getJSON(jellyfinRequest(url, token: accessToken)) else {
                break
            }
            let items = root["Items"] as? [[String: Any]] ?? []
            rawItems.append(contentsOf: items)
            let total = intValue(root["TotalRecordCount"]) ?? 0
            if items.count < pageSize || (total > 0 && rawItems.count >= total) {
                break
            }
            startIndex += pageSize
        }

        var songs: [Song] = []
        for raw in rawItems {
            guard let songID = stringValue(raw["Id"]) else { continue }
            let title = stringValue(raw["Name"]) ?? "Unknown Song"
            let albumName = stringValue(raw["Album"]) ?? "Unknown Album"
            let albumID = stringValue(raw["AlbumId"])
            let artists = raw["Artists"] as? [String] ?? []
            let artist = stringValue(raw["AlbumArtist"])
                ?? artists.first
                ?? "Unknown Artist"
            let durationTicks = int64Value(raw["RunTimeTicks"]) ?? 0
            let duration = Double(durationTicks) / 10_000_000.0
            let track = intValue(raw["IndexNumber"])
            let disc = intValue(raw["ParentIndexNumber"])
            let year = intValue(raw["ProductionYear"])
            let genre: String?
            if let genres = raw["Genres"] as? [String], !genres.isEmpty {
                genre = genres.joined(separator: "; ")
            } else {
                genre = stringValue(raw["Genres"])
            }
            let artID = (albumID?.isEmpty == false ? albumID! : songID)
            let artworkURL = endpointURL(
                base: base,
                pathComponents: ["Items", artID, "Images", "Primary"],
                queryItems: [
                    URLQueryItem(name: "fillWidth", value: "1600"),
                    URLQueryItem(name: "quality", value: "95"),
                    URLQueryItem(name: "api_key", value: accessToken)
                ]
            )
            let streamURL = endpointURL(
                base: base,
                pathComponents: ["Audio", songID, "stream"],
                queryItems: [
                    URLQueryItem(name: "static", value: "true"),
                    URLQueryItem(name: "api_key", value: accessToken)
                ]
            )
            let dateAdded = Date()
            let remoteAlbumID = albumID?.isEmpty == false
                ? albumID!
                : "\(albumName)|\(artist)"
            let mediaSources = raw["MediaSources"] as? [[String: Any]] ?? []
            let mediaSource = mediaSources.first
            let mediaStreams = (mediaSource?["MediaStreams"] as? [[String: Any]])
                ?? (raw["MediaStreams"] as? [[String: Any]])
                ?? []
            let audioStream = mediaStreams.first {
                stringValue($0["Type"])?.lowercased() == "audio"
            } ?? mediaStreams.first
            let rawContainer = stringValue(raw["Container"]) ?? stringValue(mediaSource?["Container"])
            let container = rawContainer?
                .split(separator: ",")
                .first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let remoteFilename = (container?.isEmpty == false)
                ? "\(artist) - \(title).\(container!)"
                : nil
            let sampleRate = intValue(audioStream?["SampleRate"])
                ?? intValue(mediaSource?["SampleRate"])
            let bitDepth = intValue(audioStream?["BitDepth"])
                ?? intValue(mediaSource?["BitDepth"])
            let bitRate = intValue(audioStream?["BitRate"])
                ?? intValue(mediaSource?["Bitrate"])
                ?? intValue(raw["Bitrate"])
            let audioInfo = audioMetadata(
                rawFormat: stringValue(audioStream?["Codec"]) ?? container,
                contentType: stringValue(mediaSource?["ContentType"]),
                bitDepth: bitDepth,
                sampleRate: sampleRate,
                bitRateKbps: bitRate
            )
            songs.append(Song(
                remoteSource: .jellyfin,
                remoteSongID: songID,
                remoteAlbumID: remoteAlbumID,
                title: title,
                artistName: artist,
                albumTitle: albumName,
                duration: duration,
                trackNumber: track ?? 0,
                discNumber: disc ?? 0,
                genre: genre,
                year: year,
                isLossless: audioInfo.isLossless,
                losslessQuality: audioInfo.quality,
                audioFormat: audioInfo.format,
                audioBitrateKbps: audioInfo.bitrateKbps,
                dateAdded: dateAdded,
                streamURL: streamURL,
                artworkURL: artworkURL,
                remoteFilename: remoteFilename
            ))
        }
        return songs
    }

    // MARK: Audio metadata

    private struct AudioMetadata {
        let isLossless: Bool
        let quality: String?
        let format: String?
        let bitrateKbps: Int?
    }

    private static let losslessFormats: Set<String> = [
        "FLAC", "ALAC", "WAV", "AIFF", "PCM", "DSD", "DSF", "DFF",
        "APE", "WV", "TTA", "MLP", "TRUEHD", "WMALOSSLESS"
    ]

    private static func audioMetadata(
        rawFormat: String?,
        contentType: String?,
        bitDepth: Int?,
        sampleRate: Int?,
        bitRateKbps: Int?
    ) -> AudioMetadata {
        let format = normalizedAudioFormat(rawFormat) ?? normalizedAudioFormat(contentType)
        let normalizedBitDepth = bitDepth.flatMap { $0 > 0 ? $0 : nil }
        let rawSampleRate = sampleRate.flatMap { $0 > 0 ? $0 : nil }
        let normalizedSampleRate = rawSampleRate.map { $0 < 1000 ? $0 * 1000 : $0 }
        let isLossless = format.map(losslessFormats.contains) ?? false
        let normalizedBitrate = bitRateKbps.flatMap { value -> Int? in
            guard value > 0 else { return nil }
            return value > 10_000 ? Int((Double(value) / 1000.0).rounded()) : value
        }

        let quality: String?
        if isLossless {
            var parts: [String] = []
            if let format {
                parts.append(format)
            }
            if let normalizedBitDepth, let normalizedSampleRate {
                let khz = Double(normalizedSampleRate) / 1000.0
                let rateText = abs(khz - khz.rounded()) < 0.05
                    ? String(format: "%.0f kHz", khz)
                    : String(format: "%.1f kHz", khz)
                parts.append("\(normalizedBitDepth)-bit/\(rateText)")
            }
            quality = parts.isEmpty ? nil : parts.joined(separator: " · ")
        } else {
            quality = nil
        }

        return AudioMetadata(
            isLossless: isLossless,
            quality: quality,
            format: format,
            bitrateKbps: normalizedBitrate
        )
    }

    private static func normalizedAudioFormat(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        value = value.lowercased()
        if let slash = value.lastIndex(of: "/") {
            value = String(value[value.index(after: slash)...])
        }
        if value.hasPrefix("x-") {
            value.removeFirst(2)
        }
        if value.hasPrefix("pcm") { return "PCM" }
        switch value {
        case "mp3", "mpeg": return "MP3"
        case "m4a", "mp4": return "M4A"
        case "ogg", "vorbis": return "OGG"
        case "wav", "wave": return "WAV"
        case "aif", "aiff", "aifc": return "AIFF"
        case "flac": return "FLAC"
        case "alac": return "ALAC"
        case "aac": return "AAC"
        case "opus": return "OPUS"
        case "dsf": return "DSF"
        case "dff": return "DFF"
        case "wma": return "WMA"
        case "wv": return "WV"
        case "tta": return "TTA"
        default: return value.uppercased()
        }
    }

    // MARK: Helpers

    static func normalizedJellyfinBase(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = base.firstIndex(of: "#") {
            base = String(base[..<hash])
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        for suffix in ["/web/index.html", "/web"] where base.lowercased().hasSuffix(suffix) {
            base.removeLast(suffix.count)
            break
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        return base
    }

    private static func endpointURL(base: String, pathComponents: [String], queryItems: [URLQueryItem]) -> URL? {
        var raw = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.contains("://") {
            raw = "http://" + raw
        }
        guard var components = URLComponents(string: raw) else { return nil }
        let baseSegments = components.path
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        components.path = "/" + (baseSegments + pathComponents).joined(separator: "/")
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        return components.url
    }

    private static func jellyfinRequest(_ url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("MediaBrowser Token=\"\(token)\"", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func getJSON(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        return await getJSON(request)
    }

    private static func getJSON(_ request: URLRequest) async -> [String: Any]? {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            return nil
        }
    }

    private static func md5Hex(_ value: String) -> String {
        Insecure.MD5.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func parseDate(_ value: Any?) -> Date? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}
