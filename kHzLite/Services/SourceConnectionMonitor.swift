import CryptoKit
import Foundation
import Observation

enum SourceConnectionStatus {
    case unconfigured
    case offline
    case online

    var title: String {
        switch self {
        case .unconfigured: return "Unconfigured"
        case .offline: return "Offline"
        case .online: return "Online"
        }
    }
}

@Observable
final class SourceConnectionMonitor {
    static let shared = SourceConnectionMonitor()

    private(set) var navidromeStatus: SourceConnectionStatus
    private(set) var jellyfinStatus: SourceConnectionStatus

    @ObservationIgnored private var navidromeTask: Task<Void, Never>?
    @ObservationIgnored private var jellyfinTask: Task<Void, Never>?

    private init() {
        let navidrome = NavidromeSettingsStore.load()
        navidromeStatus = Self.isConfigured(
            serverURL: navidrome.serverURL,
            username: navidrome.username,
            password: navidrome.password
        ) ? .offline : .unconfigured

        let jellyfin = JellyfinSettingsStore.load()
        jellyfinStatus = Self.isConfigured(
            serverURL: jellyfin.serverURL,
            username: jellyfin.username
        ) ? .offline : .unconfigured
    }

    func refresh() {
        refreshNavidrome()
        refreshJellyfin()
    }

    func refreshNavidrome() {
        navidromeTask?.cancel()
        let settings = NavidromeSettingsStore.load()
        guard Self.isConfigured(
            serverURL: settings.serverURL,
            username: settings.username,
            password: settings.password
        ) else {
            navidromeStatus = .unconfigured
            return
        }
        navidromeStatus = .offline
        navidromeTask = Task { [weak self] in
            let status = await Self.checkNavidrome(settings)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.navidromeStatus = status
            }
        }
    }

    func refreshJellyfin() {
        jellyfinTask?.cancel()
        let settings = JellyfinSettingsStore.load()
        guard Self.isConfigured(
            serverURL: settings.serverURL,
            username: settings.username
        ) else {
            jellyfinStatus = .unconfigured
            return
        }
        jellyfinStatus = .offline
        jellyfinTask = Task { [weak self] in
            let status = await Self.checkJellyfin(settings)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.jellyfinStatus = status
            }
        }
    }

    static func testNavidrome(
        serverURL: String,
        username: String,
        password: String
    ) async -> SourceConnectionStatus {
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty, !password.isEmpty else { return .unconfigured }
        return await checkNavidrome((serverURL: base, username: user, password: password))
    }

    static func testJellyfin(
        serverURL: String,
        username: String,
        password: String
    ) async -> SourceConnectionStatus {
        let base = RemoteMusicService.normalizedJellyfinBase(serverURL)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !user.isEmpty else { return .unconfigured }
        return await checkJellyfin((serverURL: base, username: user, password: password))
    }

    private static func isConfigured(serverURL: String, username: String, password: String) -> Bool {
        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return !url.isEmpty && !user.isEmpty && !password.isEmpty
    }

    private static func isConfigured(serverURL: String, username: String) -> Bool {
        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return !url.isEmpty && !user.isEmpty
    }

    private static func endpointURL(base: String, pathComponents: [String]) -> URL? {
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
        return components.url
    }

    private static func md5Hex(_ value: String) -> String {
        Insecure.MD5.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func checkNavidrome(
        _ settings: (serverURL: String, username: String, password: String)
    ) async -> SourceConnectionStatus {
        guard let endpoint = endpointURL(base: settings.serverURL, pathComponents: ["rest", "ping.view"]) else {
            return .offline
        }
        let salt = String(UUID().uuidString.prefix(10))
        let token = md5Hex(settings.password + salt)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return .offline
        }
        components.queryItems = [
            URLQueryItem(name: "u", value: settings.username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "Stash"),
            URLQueryItem(name: "f", value: "json")
        ]
        guard let url = components.url else { return .offline }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .offline
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let body = root["subsonic-response"] as? [String: Any],
                  let status = body["status"] as? String else {
                return .offline
            }
            return status.lowercased() == "ok" ? .online : .offline
        } catch {
            return .offline
        }
    }

    private static func checkJellyfin(
        _ settings: (serverURL: String, username: String, password: String)
    ) async -> SourceConnectionStatus {
        let base = RemoteMusicService.normalizedJellyfinBase(settings.serverURL)
        guard let infoURL = endpointURL(base: base, pathComponents: ["System", "Info", "Public"]) else {
            return .offline
        }
        var infoRequest = URLRequest(url: infoURL)
        infoRequest.timeoutInterval = 6
        infoRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        infoRequest.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: infoRequest)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let info = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  info["Version"] != nil else {
                return .offline
            }
        } catch {
            return .offline
        }

        guard let authURL = endpointURL(base: base, pathComponents: ["Users", "AuthenticateByName"]) else {
            return .offline
        }
        var authRequest = URLRequest(url: authURL)
        authRequest.httpMethod = "POST"
        authRequest.timeoutInterval = 6
        authRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        authRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        authRequest.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        authRequest.setValue(
            "MediaBrowser Client=\"Stash\", Device=\"iPhone\", DeviceId=\"stash-ios\", Version=\"1.0\"",
            forHTTPHeaderField: "Authorization"
        )
        authRequest.httpBody = try? JSONSerialization.data(withJSONObject: [
            "Username": settings.username,
            "Pw": settings.password
        ])
        do {
            let (data, response) = try await URLSession.shared.data(for: authRequest)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let auth = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = auth["AccessToken"] as? String,
                  !token.isEmpty else {
                return .offline
            }
            return .online
        } catch {
            return .offline
        }
    }
}
