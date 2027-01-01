import SwiftUI

@main
struct kHzLiteApp: App {
    @State private var player = PlayerEngine()
    @State private var library = LibraryStore()
    @State private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
                .environment(library)
                .environment(router)
                .tint(Theme.accent)
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    library.importExternalAudioFile(from: url)
                }
        }
    }
}
