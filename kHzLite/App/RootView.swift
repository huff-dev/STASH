import Combine
import SwiftUI

/// App shell: native Liquid Glass TabView with the system bottom accessory mini
/// player and the slide-up Now Playing overlay.
struct RootView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase

    @State private var isNowPlayingPresented = false
    @State private var didRunLaunchSetup = false

    var body: some View {
        @Bindable var router = router

        mainTabs
            .background(Theme.background.ignoresSafeArea())
        .task {
            // Full-screen modal presentation removes/re-adds the presenting view, so
            // this task can run again after Now Playing closes. Only reset navigation
            // and start the library once per launch so a route opened from Now Playing
            // (e.g. Go to Album) is not wiped out.
            guard !didRunLaunchSetup else { return }
            didRunLaunchSetup = true
            router.resetNavigationForLaunch()
            library.start()
        }
        .task(id: library.loadGeneration) {
            player.restoreLastPlaybackIfNeeded(from: library)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                library.handleBecomingActive()
                SourceConnectionMonitor.shared.refresh()
            }
            // Playback deliberately continues while the app is in the background
            // (switching to another app); it only stops when the app exits.
        }
        .onChange(of: router.selectedTab) { _, _ in
            router.persistSelectedTab()
        }
        .onChange(of: isNowPlayingPresented) { _, isPresented in
            Task { @MainActor in
                if isPresented {
                    SystemVolumeController.shared.installHiddenVolumeView()
                } else {
                    SystemVolumeController.shared.uninstallHiddenVolumeView()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .stashTransferFolderChanged)) { _ in
            library.requestFolderRefreshAfterTransfer()
        }
        .background {
            NowPlayingHost(isPresented: $isNowPlayingPresented) { dismissNowPlaying in
                AnyView(
                    NowPlayingView(onDismiss: dismissNowPlaying)
                        .environment(player)
                        .environment(library)
                        .environment(router)
                        .environmentObject(MotionParallaxController.shared)
                        .environmentObject(NowPlayingDragState.shared)
                )
            }
            .frame(width: 0, height: 0)
        }
    }

    private func openNowPlaying() {
        guard player.currentSong != nil else { return }
        isNowPlayingPresented = true
    }

    private func closeNowPlaying() {
        isNowPlayingPresented = false
    }

    private var mainTabs: some View {
        // Keep one persistent bottom accessory for the whole session. On iOS 26 the
        // tab bar widens when an accessory is present and narrows when it is removed,
        // so always showing the bar keeps the navigation bar width consistent.
        tabView
            .tabViewBottomAccessory {
                miniPlayerAccessory
            }
    }

    private var tabSelection: Binding<MainTab> {
        Binding(
            get: { router.selectedTab },
            set: { newTab in
                if newTab == .search {
                    router.focusSearch()
                } else {
                    router.selectedTab = newTab
                }
            }
        )
    }

    private var tabView: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "house.fill", value: MainTab.home) {
                HomeView()
            }

            Tab("Library", systemImage: "music.note.list", value: MainTab.library) {
                LibraryView()
            }

            Tab(MainTab.wireless.title, systemImage: MainTab.wireless.symbolName, value: MainTab.wireless) {
                TransferView()
            }

            Tab("Search", systemImage: "magnifyingglass", value: MainTab.search) {
                SearchView()
            }
        }
        .tint(Theme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private var miniPlayerAccessory: some View {
        MiniPlayerBar {
            openNowPlaying()
        }
        .background(MiniPlayerZoomSource())
    }
}
