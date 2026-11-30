import SwiftUI

@main
struct MusicHubApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}

// iOS 26 上 TabView 底栏自动获得 Liquid Glass 材质，无需显式 API
struct RootTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("主页", systemImage: "house.fill") }
            LibraryView()
                .tabItem { Label("我的", systemImage: "heart.text.square.fill") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
        }
    }
}
