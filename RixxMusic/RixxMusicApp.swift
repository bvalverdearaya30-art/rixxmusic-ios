import Foundation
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
                .tint(store.settings.accentColor.color)
                .overlay(alignment: .top) {
                    if store.isImporting {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(store.importPreparing ? "Analizando canciones…" : (store.importReplacing ? "Reemplazando canciones…" : "Importando canciones…"))
                                .font(.headline)
                            if store.importPreparing {
                                ProgressView().frame(maxWidth: .infinity)
                            } else {
                                ProgressView(value: Double(store.importProcessed), total: Double(max(1, store.importTotal)))
                                    .tint(store.settings.accentColor.color)
                                HStack {
                                    Text("\(store.importProcessed) de \(store.importTotal)")
                                    Spacer()
                                    Text("\(store.importProcessed * 100 / max(1, store.importTotal)) %")
                                }
                                .font(.subheadline.monospacedDigit())
                                Text("Reemplazadas: \(store.importReplaced) · Nuevas: \(store.importAdded)")
                                    .font(.caption)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: 420)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .combine)
                    }
                }
                .onAppear { player.refreshSettings(); player.restorePlaybackOnce() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { player.refreshSettings() }
                    else { player.savePlayback(); store.flushFavoriteSave() }
                }
        }
    }
}

extension Color {
    static var petalPink: Color { AccentColorOption.current.color }
    static let petalDeep = Color(red: 186 / 255, green: 18 / 255, blue: 48 / 255)
    static let petalBackground = Color(red: 0.99, green: 0.96, blue: 0.98)

    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

extension AccentColorOption {
    static var current: AccentColorOption {
        let raw = UserDefaults.standard.string(forKey: "petal.accentColorID") ?? AccentColorOption.original.rawValue
        return AccentColorOption(rawValue: raw) ?? .original
    }

    var color: Color {
        Color(
            red: Double((hexValue >> 16) & 0xFF) / 255,
            green: Double((hexValue >> 8) & 0xFF) / 255,
            blue: Double(hexValue & 0xFF) / 255
        )
    }

    var contrastingForeground: Color {
        func linearComponent(_ value: UInt32) -> Double {
            let component = Double(value) / 255
            return component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }

        let red = linearComponent((hexValue >> 16) & 0xFF)
        let green = linearComponent((hexValue >> 8) & 0xFF)
        let blue = linearComponent(hexValue & 0xFF)
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return luminance > 0.179 ? .black : .white
    }
}
