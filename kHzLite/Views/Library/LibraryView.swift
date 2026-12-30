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
    @Environment(\.openURL) private var openURL
    @State private var showsCompactTitle = false
    @State private var showsSources = false
    @State private var showsSettings = false
    @AppStorage(AppSettingKeys.classicLayout) private var classicLayout = false
    @AppStorage(AppSettingKeys.showStatusBar) private var showStatusBar = true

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

            if showsSources || showsSettings {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
                            showsSources = false
                            showsSettings = false
                        }
                    }

                if showsSources {
                    SourcesDropdown(
                        appleMusicEnabled: appleMusicSourceEnabled,
                        folderEnabled: folderSourceEnabled
                    )
                    .padding(.leading, Theme.horizontalPadding)
                    .padding(.top, 66)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topLeading)))
                    .zIndex(1)
                }

                if showsSettings {
                    SettingsDropdown(
                        classicLayout: $classicLayout,
                        showStatusBar: $showStatusBar
                    )
                    .padding(.leading, Theme.horizontalPadding)
                    .padding(.top, 66)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topLeading)))
                    .zIndex(1)
                }
            }
        }
        .onChange(of: router.selectedTab) { _, _ in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                showsSources = false
                showsSettings = false
            }
        }
        .hideSystemNavigationBar()
    }

    // MARK: Top bar (no profile photo, no search bar)

    private var topBar: some View {
        ScreenTopBar(
            leadingSystemName: "plus",
            leadingAccessibilityLabel: showsSources ? "Close Sources" : "Music Sources",
            leadingRotation: .degrees(showsSources ? 45 : 0),
            onLeading: {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                    showsSettings = false
                    showsSources.toggle()
                }
            },
            secondaryLeadingSystemName: "gearshape",
            secondaryLeadingAccessibilityLabel: showsSettings ? "Close Settings" : "Settings",
            secondaryLeadingRotation: .degrees(showsSettings ? 90 : 0),
            onSecondaryLeading: {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                    showsSources = false
                    showsSettings.toggle()
                }
            },
            title: "Library",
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

    private func openMusicApp() {
        if let url = URL(string: "music://") {
            openURL(url)
        }
    }
}

// MARK: - Music sources dropdown

private struct SourcesDropdown: View {
    @Binding var appleMusicEnabled: Bool
    @Binding var folderEnabled: Bool

    var body: some View {
        VStack(spacing: 0) {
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

                Toggle("Stash Folder", isOn: $folderEnabled)
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
        .frame(width: 276)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

private struct SettingsDropdown: View {
    @Binding var classicLayout: Bool
    @Binding var showStatusBar: Bool

    var body: some View {
        VStack(spacing: 0) {
            settingRow(
                title: "Classic Layout",
                subtitle: "Use the classic library interface",
                systemName: "list.bullet.rectangle",
                isOn: $classicLayout
            )

            Divider()
                .overlay(Theme.separator)
                .padding(.horizontal, 14)

            settingRow(
                title: "Show Status Bar",
                subtitle: "Display the iOS status bar",
                systemName: "rectangle.topthird.inset.filled",
                isOn: $showStatusBar
            )
        }
        .frame(width: 276)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func settingRow(
        title: String,
        subtitle: String,
        systemName: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                Image(systemName: systemName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.font(16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.font(12, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(Color(hex: "58D477"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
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
