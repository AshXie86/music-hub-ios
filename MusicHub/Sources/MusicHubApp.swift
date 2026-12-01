import SwiftUI

@main
struct MusicHubApp: App {
    @ObservedObject var player = PlayerManager.shared

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("主页", systemImage: "house.fill") }
                LibraryView()
                    .tabItem { Label("我的", systemImage: "heart.text.square.fill") }
                SearchView()
                    .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            }
            // iOS 26 原生 API：Apple Music 式迷你条，与 Liquid Glass 底栏融为一体
            .tabViewBottomAccessory {
                MiniPlayerBar()
            }
            .environmentObject(player)
            .sheet(isPresented: $player.showFullPlayer) {
                FullPlayerView()
            }
        }
    }
}
