import SwiftUI
import UIKit

@main
struct kHzLiteApp: App {
    @State private var player = PlayerEngine()
    @State private var library = LibraryStore()
    @State private var router = AppRouter()

    init() {
        UIScrollView.limitPullDownOverscrollGlobally()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
                .environment(library)
                .environment(router)
                .tint(Theme.accent)
        }
    }
}
