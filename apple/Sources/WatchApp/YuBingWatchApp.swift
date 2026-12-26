import SwiftUI

@main
struct YuBingWatchApp: App {
    @StateObject private var connectivity = WatchConnectivityStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(connectivity)
                .tint(.accentColor)
                .task { connectivity.activate() }
        }
    }
}
