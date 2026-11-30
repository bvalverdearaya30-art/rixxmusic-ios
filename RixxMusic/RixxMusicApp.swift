import SwiftUI

@main
struct RixxMusicApp: App {
    @StateObject private var store = LibraryStore.shared
    @StateObject private var player = AudioEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UITableView.appearance().tableFooterView = UIView()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(player)
                .accentColor(.petalPink)
                .onAppear { player.refreshSettings() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { player.refreshSettings() }
                    else { store.flushFavoriteSave() }
                }
        }
    }
}

extension Color {
    static let petalPink = Color(red: 250 / 255, green: 36 / 255, blue: 60 / 255)
    static let petalDeep = Color(red: 186 / 255, green: 18 / 255, blue: 48 / 255)
    static let petalBackground = Color(red: 0.99, green: 0.96, blue: 0.98)
}
