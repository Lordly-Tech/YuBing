import SwiftUI

@main
struct YuBingWatchApp: App {
    @StateObject private var connectivity = WatchConnectivityStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(connectivity)
                .tint(Color("AccentColor"))
                .task { connectivity.activate() }
        }
    }
}
