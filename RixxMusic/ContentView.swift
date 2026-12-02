import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum RootTab: String, CaseIterable, Identifiable, Hashable {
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
        case .library: return "play.square.stack.fill"
        case .albums: return "square.stack.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

private struct LibraryTabIcon: View {
    var body: some View {
        VStack(spacing: 1) {
            Capsule().frame(width: 11, height: 2)
            Capsule().frame(width: 16, height: 2)
            Capsule().frame(width: 21, height: 2)
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.accentColor)
                Image(systemName: "music.note")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.primary)
            }
            .frame(width: 23, height: 16)
        }
        .foregroundStyle(Color.accentColor)
        .frame(width: 24, height: 25)
        .accessibilityHidden(true)
    }
}

struct ContentView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @State private var selectedTab: RootTab = .library

    var body: some View {
        TabView(selection: $selectedTab) {
            tabContent(for: .playlists)
                .tabItem { Label(RootTab.playlists.title, systemImage: RootTab.playlists.icon) }
                .tag(RootTab.playlists)
            tabContent(for: .favorites)
                .tabItem { Label(RootTab.favorites.title, systemImage: RootTab.favorites.icon) }
                .tag(RootTab.favorites)
            tabContent(for: .library)
                .tabItem {
                    Label {
                        Text(RootTab.library.title)
                    } icon: {
                        LibraryTabIcon()
                    }
                }
                .tag(RootTab.library)
            tabContent(for: .albums)
                .tabItem { Label(RootTab.albums.title, systemImage: RootTab.albums.icon) }
                .tag(RootTab.albums)
            tabContent(for: .settings)
                .tabItem { Label(RootTab.settings.title, systemImage: RootTab.settings.icon) }
                .tag(RootTab.settings)
        }
        .fullScreenCover(isPresented: $player.showFullPlayer) { FullPlayerView() }
        .preferredColorScheme(colorScheme)
        .background(Color.clear)
    }

    @ViewBuilder
    private func tabContent(for tab: RootTab) -> some View {
        Group {
            switch tab {
            case .playlists:
                RootScreen(title: "Listas") { PlaylistListView() }
            case .favorites:
                RootScreen(title: L("favorites")) { FavoritesView() }
            case .library:
                LibraryHomeView()
            case .albums:
                RootScreen(title: L("albums")) { AlbumLibraryView() }
            case .settings:
                RootScreen(title: L("settings")) { SettingsView() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.currentSong != nil {
                MiniPlayer()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.settings.theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    private func grouped(_ key: (Song) -> String) -> [(String, [Song])] {
        let dict = Dictionary(grouping: store.sortedSongs(), by: key)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, dict[$0] ?? []) }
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

struct OpenInPlaceDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: false)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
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
                        AlbumLibraryView()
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
                    SongSortMenu(mode: store.settings.sortMode, direction: store.settings.sortDirection) { mode, direction in
                        store.updateSettings {
                            $0.sortMode = mode
                            $0.sortDirection = direction
                        }
                    }
                    NavigationLink { SearchView() } label: { Image(systemName: "magnifyingglass") }
                    Button { showingImporter = true } label: { if store.isImporting { ProgressView() } else { Image(systemName: "plus.circle.fill") } }.disabled(store.isImporting)
                }
            }
            .sheet(isPresented: $showingImporter) {
                OpenInPlaceDocumentPicker(
                    contentTypes: importTypes,
                    allowsMultipleSelection: true,
                    onPick: { urls in
                        showingImporter = false
                        store.importURLs(urls) { summary in
                            importMessage = "\(L("imported")): \(summary.imported) · \(L("duplicates")): \(summary.duplicates)"
                            if !summary.failures.isEmpty {
                                importMessage += "\n\n\(summary.failures.joined(separator: "\n"))"
                            }
                        }
                    },
                    onCancel: { showingImporter = false }
                )
                .ignoresSafeArea()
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

    private var albumArtistGroups: [(String, [Song])] {
        grouped { (song: Song) in
            song.extraMetadata?["albumArtist"] ?? song.displayArtist
        }
    }

    private var folderGroups: [(String, [Song])] {
        grouped { $0.folder.isEmpty ? L("import") : $0.folder }
    }

    private func grouped(_ key: (Song) -> String) -> [(String, [Song])] {
        let dict = Dictionary(grouping: store.sortedSongs(), by: key)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, dict[$0] ?? []) }
    }
}

struct AlbumLibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var query = ""
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool

    private var albums: [AlbumGroup] {
        let allAlbums = store.albumGroups()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return allAlbums }
        return allAlbums.filter {
            $0.title.localizedStandardContains(term) || $0.artist.localizedStandardContains(term)
        }
    }

    var body: some View {
        List {
            if albums.isEmpty {
                Text(L(query.isEmpty ? "no_songs" : "no_results")).foregroundColor(.secondary)
            }
            ForEach(albums) { album in
                NavigationLink {
                    AlbumDetailView(album: album)
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(store.albumArtwork(for: album)).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(album.title).font(.body.weight(.medium)).lineLimit(1)
                            Text(album.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            Text("\(album.songs.count) \(L("songs"))").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.accentColor)
                    TextField(L("search_albums"), text: $query).focused($searchFocused)
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
        .onChange(of: showingSearch) { value in
            if value {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { searchFocused = true }
            } else {
                query = ""
                searchFocused = false
            }
        }
        .navigationTitle(L("albums"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showingSearch.toggle()
                } label: {
                    Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.accentColor)
                }
                .accessibilityLabel(Text(L("search_albums")))
            }
        }
    }
}

struct AlbumDetailView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioEngine
    @State private var playlistRequest: PlaylistAddRequest?
    @State private var showingCoverEditor = false
    @State private var draftArtwork: Data?
    let album: AlbumGroup

    private var songs: [Song] { album.songs }

    var body: some View {
        List {
            CollectionDetailHeader(
                artworkData: store.albumArtwork(for: album),
                title: album.title,
                subtitle: AlbumOrganizer.primaryArtist(in: songs.first?.displayArtist ?? album.artist),
                isDisabled: songs.isEmpty,
                isAddDisabled: songs.isEmpty,
                onShuffle: shuffle,
                onPlay: { if let first = songs.first { play(first) } },
                onAdd: { playlistRequest = PlaylistAddRequest(songIDs: songs.map(\.id)) }
            )
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)

            ForEach(songs) { song in
                SongRow(song: song, context: songs, onPlay: { play($0) })
            }
        }
        .listStyle(.plain)
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    draftArtwork = store.albumArtwork(for: album)
                    showingCoverEditor = true
                } label: {
                    Image(systemName: "photo")
                }
                .accessibilityLabel(Text(L("edit_album_artwork")))
            }
        }
        .sheet(item: $playlistRequest) { request in
            PlaylistPickerView(songIDs: request.songIDs)
        }
        .sheet(isPresented: $showingCoverEditor) {
            CoverEditorView(data: $draftArtwork, title: L("edit_album_artwork")) {
                if let artwork = draftArtwork {
                    store.setAlbumArtwork(id: album.id, artwork: artwork)
                }
                showingCoverEditor = false
            }
        }
    }

    private func play(_ song: Song) {
        let order = AlbumOrganizer.playbackOrder(startingAt: song, in: songs, shuffled: player.shuffle)
        player.play(song: song, context: order, name: album.title)
    }

    private func shuffle() {
        guard let first = songs.randomElement() else { return }
        let order = AlbumOrganizer.playbackOrder(startingAt: first, in: songs, shuffled: true)
        player.play(song: first, context: order, name: album.title)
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
                .foregroundColor(.accentColor)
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

struct SongListView: View {
    @EnvironmentObject var store: LibraryStore
    let songs: [Song]
    let title: String
    @State private var query = ""
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var playlistRequest: PlaylistAddRequest?

    private var filteredSongs: [Song] {
        let ordered = store.sortedSongs(songs)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return ordered }
        return ordered.filter { song in
            [song.displayTitle, song.displayArtist, song.displayAlbum].contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        let visibleSongs = filteredSongs
        List {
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
                }.buttonStyle(.borderless).foregroundColor(.accentColor)
            }
            if visibleSongs.isEmpty {
                Text(L(songs.isEmpty ? "no_songs" : "no_results")).foregroundColor(.secondary)
            } else {
                ForEach(visibleSongs) { song in
                    if selecting {
                        Button { toggleSelection(song.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selectedIDs.contains(song.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(.accentColor).font(.title2)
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
        .safeAreaInset(edge: .top) {
            if showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.accentColor)
                    TextField(L("search_songs"), text: $query).focused($searchFocused)
                        .submitLabel(.search)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
        .onChange(of: showingSearch) { value in
            if value {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { searchFocused = true }
            } else {
                query = ""
                searchFocused = false
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    if selecting { endSelection() } else { selecting = true }
                } label: { Text(L(selecting ? "cancel" : "select_multiple_songs")) }
                    .foregroundColor(.accentColor).disabled(songs.isEmpty && !selecting)
                SongSortMenu(mode: store.settings.sortMode, direction: store.settings.sortDirection) { mode, direction in
                    store.updateSettings {
                        $0.sortMode = mode
                        $0.sortDirection = direction
                    }
                }
                Button {
                    showingSearch.toggle()
                } label: { Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.accentColor) }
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
            if filteredGroups.isEmpty { Text(L("no_results")).foregroundColor(.secondary) }
            ForEach(filteredGroups, id: \.0) { group in
                Section(header: Text(group.0).font(.headline)) {
                    ForEach(group.1) { song in SongRow(song: song, context: group.1) }
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if showingSearch {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.accentColor)
                    TextField(L(isAlbums ? "search_albums" : "search"), text: $query).focused($searchFocused)
                        .submitLabel(.search)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
        .onChange(of: showingSearch) { value in
            if value {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { searchFocused = true }
            } else {
                query = ""
                searchFocused = false
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showingSearch.toggle()
                } label: { Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.accentColor) }
                .accessibilityLabel(Text(L(isAlbums ? "search_albums" : "search")))
            }
        }
    }
}

struct FavoritesView: View {
    @EnvironmentObject var store: LibraryStore
    private var songs: [Song] {
        let ids = Set(store.library.favoriteIDs)
        return store.sortedSongs().filter { ids.contains($0.id) }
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
        return store.sortedSongs().filter {
            $0.displayTitle.lowercased().contains(q) || $0.displayArtist.lowercased().contains(q) ||
            $0.displayAlbum.lowercased().contains(q) || $0.genre.lowercased().contains(q)
        }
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
        return store.sortedPlaylists().filter { $0.name.lowercased().contains(q) }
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
