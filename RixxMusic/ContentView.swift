import SwiftUI
import UniformTypeIdentifiers

enum RootTab: String, CaseIterable, Identifiable {
    case playlists, favorites, library, albums, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playlists: return "Listas"
        case .favorites: return "Favoritos"
        case .library: return "Biblioteca"
        case .albums: return "Álbumes"
        case .settings: return "Ajustes"
        }
    }
    var icon: String {
        switch self {
        case .playlists: return "music.note.list"
        case .favorites: return "heart.fill"
        case .library: return "music.note"
        case .albums: return "square.stack.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @State private var selectedTab: RootTab = .library

    var body: some View {
        ZStack(alignment: .bottom) {
            currentScreen
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: player.currentSong == nil ? 104 : 168) }

            VStack(spacing: 10) {
                if player.currentSong != nil {
                    MiniPlayer()
                        .padding(.horizontal, 10)
                }
                LiquidTabBar(selectedTab: $selectedTab)
                    .padding(.horizontal, 10)
            }
            .padding(.bottom, 8)
        }
        .fullScreenCover(isPresented: $player.showFullPlayer) { FullPlayerView() }
        .preferredColorScheme(colorScheme)
        .background(Color.clear)
    }

    @ViewBuilder
    private var currentScreen: some View {
        switch selectedTab {
        case .playlists:
            RootScreen(title: "Listas") { PlaylistListView() }
        case .favorites:
            RootScreen(title: L("favorites")) { FavoritesView() }
        case .library:
            LibraryHomeView()
        case .albums:
            RootScreen(title: L("albums")) { GroupedListView(title: L("albums"), groups: albumGroups) }
        case .settings:
            RootScreen(title: L("settings")) { SettingsView() }
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.settings.theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    private var albumGroups: [(String, [Song])] {
        grouped { $0.displayAlbum }
    }

    private func grouped(_ key: (Song) -> String) -> [(String, [Song])] {
        let dict = Dictionary(grouping: store.library.songs, by: key)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, store.sortedSongs(dict[$0] ?? [])) }
    }
}

struct RootScreen<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationView {
            content
                .navigationTitle(title)
        }
        .navigationViewStyle(.stack)
    }
}

struct LibraryHomeView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @State private var showingImporter = false
    @State private var importMessage = ""

    private var importTypes: [UTType] {
        var types: [UTType] = [.audio, .folder]
        for ext in ["mp3", "m4a", "aac", "flac", "wav"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        if player.currentSong != nil { player.showFullPlayer = true }
                    } label: {
                        LibrarySectionRow(icon: "play.fill", title: "Continuar reproducción", trailingChevron: player.currentSong != nil)
                    }
                    .disabled(player.currentSong == nil)
                    .buttonStyle(.plain)

                    NavigationLink {
                        FavoritesView()
                    } label: {
                        LibrarySectionRow(icon: "heart.fill", title: "Favoritos")
                    }

                    NavigationLink {
                        SongListView(songs: recentSongs, title: "Añadidas recientemente")
                    } label: {
                        LibrarySectionRow(icon: "clock.fill", title: "Añadidas recientemente")
                    }

                    NavigationLink {
                        PlaylistListView()
                    } label: {
                        LibrarySectionRow(icon: "music.note.list", title: "Listas")
                    }

                    NavigationLink {
                        SongListView(songs: store.sortedSongs(), title: L("songs"))
                    } label: {
                        LibrarySectionRow(icon: "music.note", title: "Canciones")
                    }

                    NavigationLink {
                        GroupedListView(title: L("albums"), groups: albumGroups)
                    } label: {
                        LibrarySectionRow(icon: "square.stack.fill", title: "Álbumes")
                    }

                    NavigationLink {
                        GroupedListView(title: "Artistas del álbum", groups: albumArtistGroups)
                    } label: {
                        LibrarySectionRow(icon: "person.2.fill", title: "Artistas del álbum")
                    }

                    NavigationLink {
                        GroupedListView(title: L("artists"), groups: artistGroups)
                    } label: {
                        LibrarySectionRow(icon: "person.fill", title: "Artistas")
                    }

                    NavigationLink {
                        GroupedListView(title: L("folders"), groups: folderGroups)
                    } label: {
                        LibrarySectionRow(icon: "folder.fill", title: "Carpetas")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("RixxMusic")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    NavigationLink { SearchView() } label: { Image(systemName: "magnifyingglass") }
                    Button { showingImporter = true } label: { if store.isImporting { ProgressView() } else { Image(systemName: "plus.circle.fill") } }.disabled(store.isImporting)
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: importTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    store.importURLs(urls) { summary in
                        importMessage = "\(L("imported")): \(summary.imported) · \(L("duplicates")): \(summary.duplicates)"
                    }
                case .failure(let error):
                    importMessage = error.localizedDescription
                }
            }
            .alert(L("import_music"), isPresented: Binding(get: { !importMessage.isEmpty },
                                                           set: { if !$0 { importMessage = "" } })) {
                Button(L("done"), role: .cancel) { importMessage = "" }
            } message: { Text(importMessage) }
        }
        .navigationViewStyle(.stack)
    }

    private var recentSongs: [Song] {
        Array(store.library.songs.sorted { $0.dateAdded > $1.dateAdded }.prefix(30))
    }

    private var artistGroups: [(String, [Song])] {
        grouped { $0.displayArtist }
    }

    private var albumGroups: [(String, [Song])] {
        grouped { $0.displayAlbum }
    }

    private var albumArtistGroups: [(String, [Song])] {
        grouped { (song: Song) in
            song.extraMetadata?["albumArtist"] ?? song.displayArtist
        }
    }

    private var folderGroups: [(String, [Song])] {
        grouped { $0.folder.isEmpty ? L("import") : $0.folder }
    }

    private func grouped(_ key: (Song) -> String) -> [(String, [Song])] {
        let dict = Dictionary(grouping: store.library.songs, by: key)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, store.sortedSongs(dict[$0] ?? [])) }
    }
}

struct LibrarySectionRow: View {
    let icon: String
    let title: String
    var trailingChevron = false

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(.petalPink)
                .frame(width: 30)
            Text(title)
                .font(.title3.weight(.semibold))
            Spacer(minLength: 12)
            if trailingChevron {
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 8)
    }
}

struct LiquidTabBar: View {
    @Binding var selectedTab: RootTab
    @State private var dragPosition: CGFloat?
    @State private var barWidth: CGFloat = 0
    private let spacing: CGFloat = 8
    private var tabs: [RootTab] { RootTab.allCases }
    private var selectedIndex: Int { tabs.firstIndex(of: selectedTab) ?? 0 }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(tabs) { tab in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(tab.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(selectedTab == tab ? .petalPink : .primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background {
            GeometryReader { geometry in
                let width = geometry.size.width
                let itemWidth = max(1, (width - spacing * CGFloat(tabs.count - 1)) / CGFloat(tabs.count))
                let stride = itemWidth + spacing
                let center = dragPosition ?? (CGFloat(selectedIndex) * stride + itemWidth / 2)
                let clamped = min(width - itemWidth / 2, max(itemWidth / 2, center))
                selectionGlass
                    .frame(width: itemWidth, height: geometry.size.height)
                    .scaleEffect(x: dragPosition == nil ? 1 : 1.10, y: dragPosition == nil ? 1 : 1.08)
                    .position(x: clamped, y: geometry.size.height / 2)
                    .allowsHitTesting(false)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { barWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { barWidth = $0 }
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onChanged { value in
                guard barWidth > 0, abs(value.translation.width) >= abs(value.translation.height) || dragPosition != nil else { return }
                let itemWidth = max(1, (barWidth - spacing * CGFloat(tabs.count - 1)) / CGFloat(tabs.count))
                let x = min(barWidth - itemWidth / 2, max(itemWidth / 2, value.location.x))
                withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.82)) { dragPosition = x }
            }
            .onEnded { value in
                guard dragPosition != nil, barWidth > 0 else { return }
                let itemWidth = max(1, (barWidth - spacing * CGFloat(tabs.count - 1)) / CGFloat(tabs.count))
                let index = Int(((value.location.x - itemWidth / 2) / (itemWidth + spacing)).rounded())
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    selectedTab = tabs[min(tabs.count - 1, max(0, index))]
                    dragPosition = nil
                }
            })
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.ultraThinMaterial).opacity(0.72) }
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }

    @ViewBuilder
    private var selectionGlass: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            fallbackGlass
        }
        #else
        fallbackGlass
        #endif
    }

    private var fallbackGlass: some View {
        Capsule(style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(Capsule().fill(Color.white.opacity(dragPosition == nil ? 0.08 : 0.16)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(dragPosition == nil ? 0.12 : 0.28), lineWidth: 1))
    }
}

struct SongListView: View {
    let songs: [Song]
    let title: String
    @State private var query = ""
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var playlistRequest: PlaylistAddRequest?

    private var filteredSongs: [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return songs }
        return songs.filter { song in
            [song.displayTitle, song.displayArtist, song.displayAlbum].contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        let visibleSongs = filteredSongs
        List {
            if showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.petalPink)
                    TextField(L("search_songs"), text: $query).focused($searchFocused)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
                }
            }
            if selecting {
                Section {
                    Button(L("select_all_songs")) { selectedIDs = Set(songs.map(\.id)) }
                        .disabled(songs.isEmpty || selectedIDs.count == songs.count)
                    Button(L("deselect_all_songs")) { selectedIDs.removeAll() }
                        .disabled(selectedIDs.isEmpty)
                    Button {
                        openPlaylistPicker(songs.filter { selectedIDs.contains($0.id) }.map(\.id))
                    } label: {
                        Label("\(L("add_to_playlist")) (\(selectedIDs.count))", systemImage: "music.note.list")
                    }.disabled(selectedIDs.isEmpty)
                }.buttonStyle(.borderless).foregroundColor(.petalPink)
            }
            if visibleSongs.isEmpty {
                Text(L(songs.isEmpty ? "no_songs" : "no_results")).foregroundColor(.secondary)
            } else {
                ForEach(visibleSongs) { song in
                    if selecting {
                        Button { toggleSelection(song.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selectedIDs.contains(song.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(.petalPink).font(.title2)
                                ArtworkView(song.artworkData).frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.displayTitle).font(.body.weight(.medium)).lineLimit(1)
                                    Text("\(song.displayArtist) · \(song.displayAlbum)").font(.caption).foregroundColor(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }.foregroundColor(.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(selectedIDs.contains(song.id) ? [.isSelected] : [])
                    } else {
                        SongRow(song: song, context: visibleSongs)
                            .contextMenu {
                                Button { openPlaylistPicker([song.id]) } label: {
                                    Label(L("add_to_playlist"), systemImage: "music.note.list")
                                }
                                Button { selecting = true; selectedIDs = [song.id] } label: {
                                    Label(L("select_multiple_songs"), systemImage: "checkmark.circle")
                                }
                                Button { selecting = true; selectedIDs = Set(songs.map(\.id)) } label: {
                                    Label(L("select_all_songs"), systemImage: "checkmark.circle.fill")
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    if selecting { endSelection() } else { selecting = true }
                } label: { Text(L(selecting ? "cancel" : "select_multiple_songs")) }
                    .foregroundColor(.petalPink).disabled(songs.isEmpty && !selecting)
                Button {
                    showingSearch.toggle()
                    if showingSearch { searchFocused = true } else { query = ""; searchFocused = false }
                } label: { Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.petalPink) }
                .accessibilityLabel(Text(L("search_songs")))
            }
        }
        .sheet(item: $playlistRequest) { request in
            PlaylistPickerView(songIDs: request.songIDs, onAdded: { endSelection() })
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func endSelection() {
        selecting = false
        selectedIDs.removeAll()
    }

    private func openPlaylistPicker(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        playlistRequest = PlaylistAddRequest(songIDs: ids)
    }
}

struct GroupedListView: View {
    let title: String
    let groups: [(String, [Song])]
    @State private var query = ""
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool

    private var isAlbums: Bool { title == L("albums") }
    private var filteredGroups: [(String, [Song])] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? groups : groups.filter { $0.0.localizedStandardContains(q) }
    }

    var body: some View {
        List {
            if showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.petalPink)
                    TextField(L(isAlbums ? "search_albums" : "search"), text: $query).focused($searchFocused)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
                }
            }
            if filteredGroups.isEmpty { Text(L("no_results")).foregroundColor(.secondary) }
            ForEach(filteredGroups, id: \.0) { group in
                Section(header: Text(group.0).font(.headline)) {
                    ForEach(group.1) { song in SongRow(song: song, context: group.1) }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showingSearch.toggle()
                    if showingSearch { searchFocused = true } else { query = ""; searchFocused = false }
                } label: { Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.petalPink) }
                .accessibilityLabel(Text(L(isAlbums ? "search_albums" : "search")))
            }
        }
    }
}

struct FavoritesView: View {
    @EnvironmentObject var store: LibraryStore
    private var songs: [Song] {
        let ids = Set(store.library.favoriteIDs)
        return store.sortedSongs(store.library.songs.filter { ids.contains($0.id) })
    }
    var body: some View {
        SongListView(songs: songs, title: L("favorites"))
    }
}

struct SearchView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var query = ""

    private var matchedSongs: [Song] {
        let q = query.lowercased()
        guard !q.isEmpty else { return [] }
        return store.sortedSongs(store.library.songs.filter {
            $0.displayTitle.lowercased().contains(q) || $0.displayArtist.lowercased().contains(q) ||
            $0.displayAlbum.lowercased().contains(q) || $0.genre.lowercased().contains(q)
        })
    }

    private var matchedArtists: [String] {
        let q = query.lowercased()
        return Array(Set(store.library.songs.filter { $0.displayArtist.lowercased().contains(q) }.map { $0.displayArtist })).sorted()
    }

    private var matchedAlbums: [String] {
        let q = query.lowercased()
        return Array(Set(store.library.songs.filter { $0.displayAlbum.lowercased().contains(q) }.map { $0.displayAlbum })).sorted()
    }

    private var matchedPlaylists: [Playlist] {
        let q = query.lowercased()
        return store.library.playlists.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        List {
            Section {
                TextField(L("search"), text: $query)
                    .textFieldStyle(.roundedBorder)
            }
            if !matchedSongs.isEmpty {
                Section(L("songs")) {
                    ForEach(matchedSongs) { SongRow(song: $0, context: matchedSongs) }
                }
            }
            if !matchedArtists.isEmpty {
                Section(L("artists")) {
                    ForEach(matchedArtists, id: \.self) { name in
                        NavigationLink(name) {
                            SongListView(songs: store.library.songs.filter { $0.displayArtist == name }, title: name)
                        }
                    }
                }
            }
            if !matchedAlbums.isEmpty {
                Section(L("albums")) {
                    ForEach(matchedAlbums, id: \.self) { name in
                        NavigationLink(name) {
                            SongListView(songs: store.library.songs.filter { $0.displayAlbum == name }, title: name)
                        }
                    }
                }
            }
            if !matchedPlaylists.isEmpty {
                Section(L("playlists")) {
                    ForEach(matchedPlaylists) { playlist in
                        NavigationLink(playlist.name) { PlaylistDetailView(playlistID: playlist.id) }
                    }
                }
            }
            if !query.isEmpty && matchedSongs.isEmpty && matchedArtists.isEmpty && matchedAlbums.isEmpty && matchedPlaylists.isEmpty {
                Text(L("no_results")).foregroundColor(.secondary)
            }
        }
        .navigationTitle(L("search"))
    }
}
