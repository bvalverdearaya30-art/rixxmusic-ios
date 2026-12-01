import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @State private var shareURL: URL?
    @State private var showingRestore = false
    @State private var status = ""

    private var storageText: String {
        let files = (try? FileManager.default.contentsOfDirectory(at: store.musicDirectory,
                                                                 includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var total: Int64 = 0
        for url in files {
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            total += Int64(size ?? 0)
        }
        return String(format: "%.1f MB · %d", Double(total) / 1_048_576, store.library.songs.count)
    }

    var body: some View {
        Form {
            Section(L("playback")) {
                NavigationLink { EqualizerView() } label: { Label("Ecualizador", systemImage: "slider.vertical.3") }
                Toggle(L("crossfade"), isOn: binding(\.crossfadeEnabled, default: false))
                if store.settings.crossfadeEnabled {
                    Slider(value: binding(\.crossfadeSeconds, default: 4), in: 0...30, step: 0.5) { Text(L("crossfade_seconds")) }
                    Text("\(L("crossfade_seconds")): \(store.settings.crossfadeSeconds, specifier: "%.1f") \(L("seconds"))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Toggle(L("fade_in"), isOn: binding(\.fadeInEnabled, default: false))
                if store.settings.fadeInEnabled {
                    Slider(value: binding(\.fadeInSeconds, default: 2), in: 0...12, step: 0.5)
                    Text("\(L("fade_in")): \(store.settings.fadeInSeconds, specifier: "%.1f") \(L("seconds"))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Toggle(L("fade_out"), isOn: binding(\.fadeOutEnabled, default: false))
                if store.settings.fadeOutEnabled {
                    Slider(value: binding(\.fadeOutSeconds, default: 2), in: 0...12, step: 0.5)
                    Text("\(L("fade_out")): \(store.settings.fadeOutSeconds, specifier: "%.1f") \(L("seconds"))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Toggle(L("shuffle"), isOn: Binding(get: { player.shuffle }, set: { value in
                    player.setShuffle(value)
                    store.updateSettings { $0.shuffle = value }
                }))
                Picker(L("repeat"), selection: Binding(get: { player.repeatMode }, set: { value in
                    player.repeatMode = value
                    store.updateSettings { $0.repeatMode = value }
                })) {
                    Text(L("off")).tag(RepeatMode.off)
                    Text(L("all")).tag(RepeatMode.all)
                    Text(L("one")).tag(RepeatMode.one)
                }
            }

            Section(L("appearance")) {
                Picker(L("theme"), selection: enumBinding(\.theme, default: .system)) {
                    ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Color de acento")
                        .font(.body)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 14)], spacing: 14) {
                        ForEach(AccentColorOption.allCases) { option in
                            Button {
                                store.updateSettings { $0.accentColorID = option.rawValue }
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(option.color)
                                        .frame(width: 40, height: 40)
                                    if store.settings.accentColorID == option.rawValue {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(.white)
                                    }
                                }
                                .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(option.name))
                        }
                    }
                    .padding(.vertical, 4)

                    Text(store.settings.accentColor.name)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if store.settings.accentColorID != AccentColorOption.original.rawValue {
                        Button("Restaurar color original") {
                            store.updateSettings { $0.accentColorID = AccentColorOption.original.rawValue }
                        }
                        .font(.caption)
                    }
                }
                .padding(.vertical, 4)

                Picker(L("language"), selection: enumBinding(\.language, default: .system)) {
                    ForEach(LanguageMode.allCases) { Text($0.label).tag($0) }
                }
                Picker(L("sort_by"), selection: Binding(get: { store.settings.sortMode }, set: { mode in
                    store.updateSettings {
                        $0.sortMode = mode
                        $0.sortDirection = [.title, .artist, .album].contains(mode) ? .ascending : .descending
                    }
                })) {
                    ForEach(SortMode.libraryOptions) { Text($0.label).tag($0) }
                }
                Picker(L("sort_direction"), selection: enumBinding(\.sortDirection, default: .descending)) {
                    ForEach(SortDirection.allCases) { Text($0.label).tag($0) }
                }
                Picker(L("sort_playlists_by"), selection: Binding(get: { store.settings.playlistSortMode }, set: { mode in
                    store.updateSettings {
                        $0.playlistSortMode = mode
                        $0.playlistSortDirection = mode == .name ? .ascending : .descending
                    }
                })) {
                    ForEach(PlaylistListSortMode.allCases) { Text($0.label).tag($0) }
                }
                Picker(L("sort_direction"), selection: enumBinding(\.playlistSortDirection, default: .descending)) {
                    ForEach(SortDirection.allCases) { Text($0.label).tag($0) }
                }
            }

            Section(L("accent_color")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 6), spacing: 14) {
                    ForEach(AccentColorOption.allCases) { option in
                        let isSelected = store.settings.accentColor == option
                        Button {
                            store.updateSettings { $0.accentColor = option }
                        } label: {
                            Circle()
                                .fill(option.color)
                                .frame(width: 32, height: 32)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
                                .overlay {
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(option.contrastingForeground)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.label)
                        .accessibilityValue(isSelected ? L("selected") : "")
                    }
                }
                .padding(.vertical, 4)
            }

            Section(L("backup")) {
                Text(L("backup_note")).font(.caption).foregroundColor(.secondary)
                Button(L("create_backup")) {
                    shareURL = store.createBackup()
                }
                Button(L("restore_backup")) { showingRestore = true }
                if !status.isEmpty { Text(status).font(.caption).foregroundColor(.petalDeep) }
            }

            Section(L("storage")) {
                Text(storageText).font(.caption)
                Text("\(L("version")) 1.0.9").font(.caption).foregroundColor(.secondary)
            }
        }
        .navigationTitle(L("settings"))
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let url = shareURL { ShareSheet(items: [url]) }
        }
        .fileImporter(isPresented: $showingRestore, allowedContentTypes: importTypes, allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                let scoped = url.startAccessingSecurityScopedResource()
                store.restoreBackup(at: url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                player.refreshSettings()
                status = "\(L("restore")): OK"
            }
        }
    }

    private var importTypes: [UTType] {
        [.data, UTType(filenameExtension: "zip")].compactMap { $0 }
    }

    private func binding(_ key: WritableKeyPath<AppSettings, Bool>, default defaultValue: Bool) -> Binding<Bool> {
        Binding(get: { store.settings[keyPath: key] },
                set: { value in store.updateSettings { $0[keyPath: key] = value } })
    }

    private func binding(_ key: WritableKeyPath<AppSettings, Double>, default defaultValue: Double) -> Binding<Double> {
        Binding(get: { store.settings[keyPath: key] },
                set: { value in store.updateSettings { $0[keyPath: key] = value } })
    }

    private func enumBinding<T: RawRepresentable & Hashable>(_ key: WritableKeyPath<AppSettings, T>,
                                                             default defaultValue: T) -> Binding<T> {
        Binding(get: { store.settings[keyPath: key] },
                set: { value in store.updateSettings { $0[keyPath: key] = value } })
    }
}
