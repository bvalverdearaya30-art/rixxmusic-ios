import SwiftUI

@main
struct PetalMusicApp: App {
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
                }
        }
    }
}

extension Color {
    static let petalPink = Color(red: 0.95, green: 0.35, blue: 0.58)
    static let petalDeep = Color(red: 0.72, green: 0.16, blue: 0.40)
    static let petalBackground = Color(red: 0.99, green: 0.96, blue: 0.98)
}
