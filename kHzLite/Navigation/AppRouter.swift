import Foundation
import Observation

enum AppSettingKeys {
    static let classicLayout = "stash.settings.classicLayout.v1"
    static let showStatusBar = "stash.settings.showStatusBar.v1"
}

enum MainTab: String, CaseIterable, Identifiable {
    case home
    case library
    case wireless
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .library: return "Library"
        case .wireless: return "Transfer"
        case .search: return "Search"
        }
    }

    var symbolName: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "music.note.list"
        case .wireless: return "antenna.radiowaves.left.and.right"
        case .search: return "magnifyingglass"
        }
    }
}

enum AppRoute: Hashable {
    case albums
    case songs
    case artists
    case playlists
    case favorites
    case album(UInt64)
    case artist(UInt64)
    case playlist(UInt64)
}

/// Owns tab selection and one navigation stack per tab so each tab keeps its history.
@Observable
final class AppRouter {
    var selectedTab: MainTab = .library
    var homePath: [AppRoute] = []
    var libraryPath: [AppRoute] = []
    var searchPath: [AppRoute] = []
    /// Incremented whenever the Search destination should auto-focus its input.
    var searchFocusRequest = 0

    @ObservationIgnored private var lastPopDate = Date.distantPast
    @ObservationIgnored private let defaults: UserDefaults
    private static let lastTabKey = "khzLite.lastSelectedTab.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.lastTabKey),
           let saved = MainTab(rawValue: raw) {
            self.selectedTab = saved
        }
    }

    /// Persists the active tab so Home/Library/Search is restored on next launch.
    func persistSelectedTab() {
        defaults.set(selectedTab.rawValue, forKey: Self.lastTabKey)
    }

    /// Always start a fresh launch at the root of every tab (never a previously
    /// pushed screen such as Albums).
    func resetNavigationForLaunch() {
        homePath.removeAll()
        libraryPath.removeAll()
        searchPath.removeAll()
    }

    /// Switches to the Search tab (if needed) and asks its text field to take focus.
    func focusSearch() {
        if selectedTab != .search {
            selectedTab = .search
        }
        searchFocusRequest += 1
    }

    func select(_ tab: MainTab) {
        if selectedTab == tab {
            popToRoot(in: tab)
        } else {
            selectedTab = tab
        }
    }

    func push(_ route: AppRoute) {
        switch selectedTab {
        case .home: homePath.append(route)
        case .library: libraryPath.append(route)
        case .wireless: break
        case .search: searchPath.append(route)
        }
    }

    func pop() {
        // Ignore duplicate pop triggers fired by a single gesture / transition.
        let now = Date()
        guard now.timeIntervalSince(lastPopDate) > 0.25 else { return }
        lastPopDate = now

        switch selectedTab {
        case .home:
            if !homePath.isEmpty { homePath.removeLast() }
        case .library:
            if !libraryPath.isEmpty { libraryPath.removeLast() }
        case .wireless:
            break
        case .search:
            if !searchPath.isEmpty { searchPath.removeLast() }
        }
    }

    func popToRoot() {
        popToRoot(in: selectedTab)
    }

    func popToRoot(in tab: MainTab) {
        switch tab {
        case .home: homePath.removeAll()
        case .library: libraryPath.removeAll()
        case .wireless: break
        case .search: searchPath.removeAll()
        }
    }

    /// Jumps to the Library tab with an album pushed on top. Used by "Go to Album".
    func showAlbum(_ albumID: UInt64) {
        libraryPath = [.album(albumID)]
        selectedTab = .library
    }

    func showArtist(_ artistID: UInt64) {
        libraryPath = [.artist(artistID)]
        selectedTab = .library
    }

    func showPlaylist(_ playlistID: UInt64) {
        libraryPath = [.playlist(playlistID)]
        selectedTab = .library
    }
}
