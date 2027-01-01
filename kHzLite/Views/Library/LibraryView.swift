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
    @State private var showsAddServer = false
    @State private var savedServers: [StashServer] = StashServer.loadAll()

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
                    savedServers: savedServers,
                    onOpenAppleMusic: {
                        closeSources()
                        openMusicApp()
                    },
                    onOpenStashFolder: {
                        closeSources()
                        openStashFolder()
                    },
                    onAddServer: {
                        closeSources()
                        showsAddServer = true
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
        .sheet(isPresented: $showsAddServer) {
            AddServerSheet { name, address in
                savedServers.append(StashServer(name: name, address: address))
                StashServer.saveAll(savedServers)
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

    private func openStashFolder() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        let path = documents.standardizedFileURL.path
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let filesRootURL = URL(string: "shareddocuments://")
        if let folderURL = URL(string: "shareddocuments://\(encoded)") {
            UIApplication.shared.open(folderURL, options: [:]) { success in
                if !success, let filesRootURL {
                    DispatchQueue.main.async {
                        UIApplication.shared.open(filesRootURL)
                    }
                }
            }
        } else if let filesRootURL {
            UIApplication.shared.open(filesRootURL)
        }
    }
}

// MARK: - Music sources dropdown

private struct SourcesDropdown: View {
    @Binding var appleMusicEnabled: Bool
    @Binding var folderEnabled: Bool
    let savedServers: [StashServer]
    let onOpenAppleMusic: () -> Void
    let onOpenStashFolder: () -> Void
    let onAddServer: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onOpenAppleMusic) {
                    HStack(spacing: 12) {
                        AppleMusicSourceIcon()

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apple Music")
                                .font(Theme.font(16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("Library")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Open Apple Music")

                Toggle("Apple Music", isOn: $appleMusicEnabled)
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            Divider()
                .overlay(Theme.separator)
                .padding(.horizontal, 14)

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
                                .font(Theme.font(16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("On My iPhone")
                                .font(Theme.font(12, weight: .regular))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Open Stash Folder in Files")

                Toggle("Stash Folder", isOn: $folderEnabled)
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            Divider()
                .overlay(Theme.separator)
                .padding(.horizontal, 14)

            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Servers")
                        .font(Theme.font(16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(savedServers.isEmpty ? "No servers" : "\(savedServers.count) added")
                        .font(Theme.font(12, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button(action: onAddServer) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TapOnlyButtonStyle())
                .accessibilityLabel("Add Server")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            ForEach(savedServers) { server in
                Divider()
                    .overlay(Theme.separator)
                    .padding(.horizontal, 14)

                HStack(spacing: 12) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(server.name)
                            .font(Theme.font(14, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(server.address)
                            .font(Theme.font(11, weight: .regular))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    Toggle(server.name, isOn: .constant(false))
                        .labelsHidden()
                        .disabled(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .opacity(0.55)
            }
        }
        .frame(width: 276)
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

private struct StashServer: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let address: String

    init(id: UUID = UUID(), name: String, address: String) {
        self.id = id
        self.name = name
        self.address = address
    }

    private static let storageKey = "stash.savedServers.v1"

    static func loadAll() -> [StashServer] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([StashServer].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveAll(_ servers: [StashServer]) {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

private struct AddServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (String, String) -> Void

    @State private var name = ""
    @State private var address = ""

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    TextField("Home Server", text: $name)
                        .font(Theme.font(16, weight: .regular))
                        .foregroundStyle(.primary)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) {
                            Divider().overlay(Theme.separator)
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Address")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    TextField("https://example.com", text: $address)
                        .font(Theme.font(16, weight: .regular))
                        .foregroundStyle(.primary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) {
                            Divider().overlay(Theme.separator)
                        }
                }

                Text("Server support is coming soon. Added servers will stay disabled for now.")
                    .font(Theme.font(12, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Add Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(trimmedName, trimmedAddress)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty || trimmedAddress.isEmpty)
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium])
        .presentationBackground(Theme.background)
    }
}
