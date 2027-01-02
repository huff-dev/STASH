import SwiftUI
import UIKit

/// Library tab container. Owns its own navigation path so tab switches preserve history.
struct LibraryView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.libraryPath) {
            LibraryHomeContent()
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
    }
}

private struct LibraryHomeContent: View {
    @Environment(AppRouter.self) private var router
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var showsCompactTitle = false
    @State private var showsSources = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Library")
                        .collapsingLargeTitle(showsCompactTitle)
                    categoryRows
                    recentlyAddedSection
                        .padding(.top, 22)
                    if !library.playlists.isEmpty {
                        playlistsSection
                            .padding(.top, 26)
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .floatingBarInset()
            .safeAreaInset(edge: .top, spacing: 0) {
                topBar
                    .frame(maxWidth: .infinity)
                    .collapsedHeaderBackground(showsCompactTitle)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let collapsed = offset > 44
                if collapsed != showsCompactTitle {
                    showsCompactTitle = collapsed
                }
            }

            LibrarySourcesMenuOverlay(isPresented: $showsSources)
        }
        .hideSystemNavigationBar()
    }

    // MARK: Top bar (no profile photo, no search bar)

    private var topBar: some View {
        LibraryHeaderBar(
            title: "Library",
            showsCompactTitle: showsCompactTitle,
            showsSources: $showsSources
        )
    }

    // MARK: Library category rows

    private var categoryRows: some View {
        VStack(spacing: 0) {
            LibraryCategoryRow(title: "Songs", systemName: "music.note") {
                router.push(.songs)
            }

            Divider().overlay(Theme.separator).padding(.leading, 35)

            LibraryCategoryRow(title: "Albums", systemName: "rectangle.stack") {
                router.push(.albums)
            }

            Divider().overlay(Theme.separator).padding(.leading, 35)

            LibraryCategoryRow(title: "Artists", systemName: "music.mic") {
                router.push(.artists)
            }

            Divider().overlay(Theme.separator).padding(.leading, 35)

            LibraryCategoryRow(title: "Playlists", systemName: "music.note.list") {
                router.push(.playlists)
            }

            Divider().overlay(Theme.separator).padding(.leading, 35)

            LibraryCategoryRow(title: "Favorites", systemName: "star") {
                router.push(.favorites)
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.top, 2)
    }

    // MARK: Recently added albums

    private var recentlyAddedSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Recently Added", actionTitle: "See All") {
                router.push(.albums)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(library.recentlyAddedAlbums.prefix(10)) { album in
                        Button {
                            router.push(.album(album.id))
                        } label: {
                            AlbumCard(album: album, showsAppleMusicBadge: true)
                                .frame(width: 152, alignment: .leading)
                        }
                        .buttonStyle(PressableButtonStyle())
                        .contextMenu {
                            Button {
                                player.playAll(album.songs)
                            } label: {
                                Label("Play Album", systemImage: "play.fill")
                            }
                            Button {
                                player.playAll(album.songs, shuffled: true)
                            } label: {
                                Label("Shuffle Album", systemImage: "shuffle")
                            }
                            Button {
                                router.push(.album(album.id))
                            } label: {
                                Label("View Album", systemImage: "square.stack")
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
            }
        }
    }

    // MARK: Playlists

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your Playlists", actionTitle: "See All") {
                router.push(.playlists)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(library.playlists.prefix(10)) { playlist in
                        Button {
                            router.push(.playlist(playlist.id))
                        } label: {
                            MediaCard(
                                artworkItem: playlist.artworkItem,
                                title: playlist.title,
                                subtitle: nil,
                                showsAppleMusicBadge: !playlist.isCustom,
                                showsStashBadge: playlist.isCustom,
                                localID: playlist.id,
                                localArtworkURL: playlist.artworkFileURL
                            )
                            .frame(width: 164, alignment: .leading)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
            }
        }
    }

}

// MARK: - Shared library header controls

struct LibraryHeaderBar: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerEngine.self) private var player
    @Environment(\.openURL) private var openURL

    let title: String
    let showsCompactTitle: Bool
    @Binding var showsSources: Bool

    var body: some View {
        ScreenTopBar(
            leadingSystemName: "plus",
            leadingAccessibilityLabel: showsSources ? "Close Sources" : "Music Sources",
            leadingRotation: .degrees(showsSources ? 45 : 0),
            onLeading: {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                    showsSources.toggle()
                }
            },
            title: title,
            showsCompactTitle: showsCompactTitle
        ) {
            Menu {
                Button {
                    library.loadLibrary()
                } label: {
                    Label("Refresh Library", systemImage: "arrow.clockwise")
                }
                Button {
                    openMusicApp()
                } label: {
                    Label("Open Apple Music", systemImage: "music.note")
                }
                Divider()
                Button {
                    player.playAll(library.songs)
                } label: {
                    Label("Play All Songs", systemImage: "play.fill")
                }
                Button {
                    player.playAll(library.songs, shuffled: true)
                } label: {
                    Label("Shuffle All Songs", systemImage: "shuffle")
                }
            } label: {
                CircleIconLabel(systemName: "ellipsis")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Library options")
        }
    }

    private func openMusicApp() {
        if let url = URL(string: "music://") {
            openURL(url)
        }
    }
}

struct LibrarySourcesMenuOverlay: View {
    @Environment(AppRouter.self) private var router
    @Environment(LibraryStore.self) private var library
    @Environment(\.openURL) private var openURL
    @Binding var isPresented: Bool
    @State private var showsNavidromeSettings = false
    @State private var showsJellyfinSettings = false
    @State private var showsStashFolderBrowser = false

    private var appleMusicSourceEnabled: Binding<Bool> {
        Binding(
            get: { library.isAppleMusicSourceEnabled && library.accessState == .authorized },
            set: { newValue in
                if newValue {
                    library.requestEnableAppleMusicSource()
                } else {
                    library.setAppleMusicSourceEnabled(false)
                }
            }
        )
    }

    private var folderSourceEnabled: Binding<Bool> {
        Binding(
            get: { library.isFolderSourceEnabled },
            set: { library.setFolderSourceEnabled($0) }
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isPresented {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeSources()
                    }

                SourcesDropdown(
                    appleMusicEnabled: appleMusicSourceEnabled,
                    folderEnabled: folderSourceEnabled,
                    onOpenAppleMusic: {
                        closeSources()
                        openMusicApp()
                    },
                    onOpenStashFolder: {
                        closeSources()
                        showsStashFolderBrowser = true
                    },
                    onOpenNavidrome: {
                        closeSources()
                        showsNavidromeSettings = true
                    },
                    onOpenJellyfin: {
                        closeSources()
                        showsJellyfinSettings = true
                    }
                )
                .padding(.leading, Theme.horizontalPadding)
                .padding(.top, 66)
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topLeading)))
                .zIndex(1)
            }
        }
        .onChange(of: router.selectedTab) { _, _ in
            closeSources()
        }
        .sheet(isPresented: $showsNavidromeSettings) {
            NavidromeSettingsSheet()
        }
        .sheet(isPresented: $showsJellyfinSettings) {
            JellyfinSettingsSheet()
        }
        .sheet(isPresented: $showsStashFolderBrowser) {
            if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                DocumentFolderBrowser(directoryURL: documents) {
                    showsStashFolderBrowser = false
                }
                .ignoresSafeArea()
            }
        }
    }

    private func closeSources() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
            isPresented = false
        }
    }

    private func openMusicApp() {
        if let url = URL(string: "music://") {
            openURL(url)
        }
    }

}

// MARK: - Music sources dropdown

private struct SourcesDropdown: View {
    @Environment(LibraryStore.self) private var library
    @Binding var appleMusicEnabled: Bool
    @Binding var folderEnabled: Bool
    let onOpenAppleMusic: () -> Void
    let onOpenStashFolder: () -> Void
    let onOpenNavidrome: () -> Void
    let onOpenJellyfin: () -> Void

    private var navidromeEnabled: Binding<Bool> {
        Binding(
            get: { library.isNavidromeSourceEnabled },
            set: { library.setNavidromeSourceEnabled($0) }
        )
    }

    private var jellyfinEnabled: Binding<Bool> {
        Binding(
            get: { library.isJellyfinSourceEnabled },
            set: { library.setJellyfinSourceEnabled($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onOpenAppleMusic) {
                    HStack(spacing: 12) {
                        AppleMusicSourceIcon()

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apple Music")
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text("Library")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Open Apple Music")

                Toggle("Apple Music", isOn: $appleMusicEnabled)
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
                    .scaleEffect(0.82, anchor: .trailing)
                    .frame(width: 42, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            HStack(spacing: 12) {
                Button(action: onOpenStashFolder) {
                    HStack(spacing: 12) {
                        Image("LaunchIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stash Folder")
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text("On My iPhone")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Open Stash Folder in Files")

                Toggle("Stash Folder", isOn: $folderEnabled)
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
                    .scaleEffect(0.82, anchor: .trailing)
                    .frame(width: 42, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            HStack(spacing: 10) {
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
                Text("Servers")
                    .font(Theme.font(11, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            HStack(spacing: 12) {
                Button(action: onOpenNavidrome) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(hex: "FFFFFF"))
                            Image("NavidromeIcon")
                                .resizable()
                                .scaledToFit()
                                .padding(5)
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Navidrome")
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text("Your music server")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Navidrome server settings")

                HStack(spacing: 14) {
                    Button(action: onOpenNavidrome) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 26, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TapOnlyButtonStyle())
                    .accessibilityLabel("Configure Navidrome")

                    Toggle("Navidrome", isOn: navidromeEnabled)
                        .labelsHidden()
                        .tint(Color(hex: "58D477"))
                        .scaleEffect(0.82, anchor: .trailing)
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            HStack(spacing: 12) {
                Button(action: onOpenJellyfin) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(hex: "000B25"))
                            Image("JellyfinIcon")
                                .resizable()
                                .scaledToFit()
                                .padding(7)
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Jellyfin")
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text("Your media server")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Jellyfin server settings")

                HStack(spacing: 14) {
                    Button(action: onOpenJellyfin) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 26, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TapOnlyButtonStyle())
                    .accessibilityLabel("Configure Jellyfin")

                    Toggle("Jellyfin", isOn: jellyfinEnabled)
                        .labelsHidden()
                        .tint(Color(hex: "58D477"))
                        .scaleEffect(0.82, anchor: .trailing)
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
        .frame(width: 264)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

private struct AppleMusicSourceIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "FB5C74"), Color(hex: "FA233B")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            Image(systemName: "music.note")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
    }
}

// MARK: - Row-style library category button

private struct LibraryCategoryRow: View {
    let title: String
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: systemName)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 22, alignment: .center)

                Text(title)
                    .font(Theme.font(18, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(TapOnlyButtonStyle())
        .accessibilityLabel(title)
    }
}

enum NavidromeSettingsStore {
    private static let service = "com.khzlite.stash.navidrome"
    private static let serverAccount = "serverURL"
    private static let usernameAccount = "username"
    private static let passwordAccount = "password"

    static func load() -> (serverURL: String, username: String, password: String) {
        (
            serverURL: KeychainStore.string(service: service, account: serverAccount) ?? "",
            username: KeychainStore.string(service: service, account: usernameAccount) ?? "",
            password: KeychainStore.string(service: service, account: passwordAccount) ?? ""
        )
    }

    static func save(serverURL: String, username: String, password: String) {
        KeychainStore.setString(serverURL, service: service, account: serverAccount)
        KeychainStore.setString(username, service: service, account: usernameAccount)
        KeychainStore.setString(password, service: service, account: passwordAccount)
    }
}

private struct NavidromeSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @State private var serverURL: String
    @State private var username: String
    @State private var password: String
    @State private var isTestingConnection = false
    @State private var connectionTestResult: Bool?

    init() {
        let saved = NavidromeSettingsStore.load()
        _serverURL = State(initialValue: saved.serverURL)
        _username = State(initialValue: saved.username)
        _password = State(initialValue: saved.password)
    }

    private var trimmedServerURL: String {
        serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedServerURL.isEmpty && !trimmedUsername.isEmpty && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image("NavidromeIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .accessibilityHidden(true)

                    VStack(spacing: 4) {
                        Text("Navidrome")
                            .font(Theme.font(22, weight: .bold))
                            .foregroundStyle(.primary)
                        Text("Enter your server details.")
                            .font(Theme.font(13, weight: .regular))
                            .foregroundStyle(Theme.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Server URL")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            TextField("https://music.example.com", text: $serverURL)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                            if trimmedServerURL.lowercased().hasPrefix("http://") {
                                Text("HTTP sends credentials unencrypted. Use HTTPS when possible.")
                                    .font(Theme.font(11, weight: .regular))
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Username")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            TextField("Username", text: $username)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Password")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            SecureField("Password", text: $password)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                        }
                    }

                    ConnectionTestSection(
                        isTesting: isTestingConnection,
                        result: connectionTestResult,
                        isDisabled: !canSave,
                        action: testNavidromeConnection
                    )
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Navidrome")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        NavidromeSettingsStore.save(
                            serverURL: trimmedServerURL,
                            username: trimmedUsername,
                            password: password
                        )
                        SourceConnectionMonitor.shared.refreshNavidrome()
                        library.refreshNavidromeSource()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }

    private func testNavidromeConnection() {
        guard canSave else { return }
        isTestingConnection = true
        connectionTestResult = nil
        Task { @MainActor in
            let status = await SourceConnectionMonitor.testNavidrome(
                serverURL: trimmedServerURL,
                username: trimmedUsername,
                password: password
            )
            isTestingConnection = false
            connectionTestResult = status == .online
        }
    }
}

enum JellyfinSettingsStore {
    private static let service = "com.khzlite.stash.jellyfin"
    private static let serverAccount = "serverURL"
    private static let usernameAccount = "username"
    private static let passwordAccount = "password"

    static func load() -> (serverURL: String, username: String, password: String) {
        (
            serverURL: KeychainStore.string(service: service, account: serverAccount) ?? "",
            username: KeychainStore.string(service: service, account: usernameAccount) ?? "",
            password: KeychainStore.string(service: service, account: passwordAccount) ?? ""
        )
    }

    static func save(serverURL: String, username: String, password: String) {
        KeychainStore.setString(serverURL, service: service, account: serverAccount)
        KeychainStore.setString(username, service: service, account: usernameAccount)
        KeychainStore.setString(password, service: service, account: passwordAccount)
    }
}

private struct JellyfinSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @State private var serverURL: String
    @State private var username: String
    @State private var password: String
    @State private var isTestingConnection = false
    @State private var connectionTestResult: Bool?

    init() {
        let saved = JellyfinSettingsStore.load()
        _serverURL = State(initialValue: saved.serverURL)
        _username = State(initialValue: saved.username)
        _password = State(initialValue: saved.password)
    }

    private var trimmedServerURL: String {
        serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedServerURL.isEmpty && !trimmedUsername.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image("JellyfinIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .accessibilityHidden(true)

                    VStack(spacing: 4) {
                        Text("Jellyfin")
                            .font(Theme.font(22, weight: .bold))
                            .foregroundStyle(.primary)
                        Text("Enter your server details.")
                            .font(Theme.font(13, weight: .regular))
                            .foregroundStyle(Theme.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Server URL")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            TextField("https://media.example.com", text: $serverURL)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                            if trimmedServerURL.lowercased().hasPrefix("http://") {
                                Text("HTTP sends credentials unencrypted. Use HTTPS when possible.")
                                    .font(Theme.font(11, weight: .regular))
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Username")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            TextField("Username", text: $username)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Password")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                            SecureField("Password", text: $password)
                                .font(Theme.font(16, weight: .regular))
                                .foregroundStyle(.primary)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) {
                                    Divider().overlay(Theme.separator)
                                }
                        }
                    }

                    ConnectionTestSection(
                        isTesting: isTestingConnection,
                        result: connectionTestResult,
                        isDisabled: !canSave,
                        action: testJellyfinConnection
                    )
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Jellyfin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        JellyfinSettingsStore.save(
                            serverURL: trimmedServerURL,
                            username: trimmedUsername,
                            password: password
                        )
                        SourceConnectionMonitor.shared.refreshJellyfin()
                        library.refreshJellyfinSource()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }

    private func testJellyfinConnection() {
        guard canSave else { return }
        isTestingConnection = true
        connectionTestResult = nil
        Task { @MainActor in
            let status = await SourceConnectionMonitor.testJellyfin(
                serverURL: trimmedServerURL,
                username: trimmedUsername,
                password: password
            )
            isTestingConnection = false
            connectionTestResult = status == .online
        }
    }
}

private struct ConnectionTestSection: View {
    let isTesting: Bool
    let result: Bool?
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 8) {
                    if isTesting {
                        ProgressView()
                            .tint(.primary)
                    } else {
                        Image(systemName: "network")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(isTesting ? "Testing..." : "Test Connection")
                        .font(Theme.font(14, weight: .semibold))
                }
                .padding(.horizontal, 20)
                .frame(height: 40)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .disabled(isDisabled || isTesting)

            if let result {
                HStack(spacing: 6) {
                    Image(systemName: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                    Text(result ? "Online" : "Offline")
                }
                .font(Theme.font(13, weight: .semibold))
                .foregroundStyle(result ? Color(hex: "58D477") : Color.red)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isTesting)
        .animation(.easeInOut(duration: 0.18), value: result)
    }
}
