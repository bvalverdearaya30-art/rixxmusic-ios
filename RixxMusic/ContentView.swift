import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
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
                NavigationLink { SongListView(songs: store.sortedSongs(), title: L("songs")) } label: {
                    Label(L("songs"), systemImage: "music.note")
                }
                NavigationLink { GroupedListView(title: L("artists"), groups: artistGroups) } label: {
                    Label(L("artists"), systemImage: "mic.fill")
                }
                NavigationLink { GroupedListView(title: L("albums"), groups: albumGroups) } label: {
                    Label(L("albums"), systemImage: "square.stack")
                }
                NavigationLink { GroupedListView(title: L("folders"), groups: folderGroups) } label: {
                    Label(L("folders"), systemImage: "folder.fill")
                }
                NavigationLink { PlaylistListView() } label: {
                    Label(L("playlists"), systemImage: "music.note.list")
                }
                NavigationLink { FavoritesView() } label: {
                    Label(L("favorites"), systemImage: "heart.fill")
                }
                NavigationLink { SearchView() } label: {
                    Label(L("search"), systemImage: "magnifyingglass")
                }
                NavigationLink { SettingsView() } label: {
                    Label(L("settings"), systemImage: "gearshape.fill")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("RixxMusic")
            .toolbar {
                Button { showingImporter = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: importTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    let summary = store.importURLs(urls)
                    importMessage = "\(L("imported")): \(summary.imported) · \(L("duplicates")): \(summary.duplicates)"
                case .failure(let error):
                    importMessage = error.localizedDescription
                }
            }
            .alert(L("import_music"), isPresented: Binding(get: { !importMessage.isEmpty },
                                                           set: { if !$0 { importMessage = "" } })) {
                Button(L("done"), role: .cancel) { importMessage = "" }
            } message: { Text(importMessage) }
        }
        .overlay(alignment: .bottom) { MiniPlayer() }
        .sheet(isPresented: $player.showFullPlayer) { FullPlayerView() }
        .preferredColorScheme(colorScheme)
    }

    private var colorScheme: ColorScheme? {
        switch store.settings.theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    private var artistGroups: [(String, [Song])] {
        grouped { $0.displayArtist }
    }

    private var albumGroups: [(String, [Song])] {
        grouped { $0.displayAlbum }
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

struct SongListView: View {
    let songs: [Song]
    let title: String

    var body: some View {
        Group {
            if songs.isEmpty {
                Text(L("no_songs")).foregroundColor(.secondary).padding()
            } else {
                List {
                    ForEach(songs) { song in
                        SongRow(song: song, context: songs)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GroupedListView: View {
    let title: String
    let groups: [(String, [Song])]

    var body: some View {
        List {
            ForEach(groups, id: \.0) { group in
                Section(header: Text(group.0).font(.headline)) {
                    ForEach(group.1) { song in
                        SongRow(song: song, context: group.1)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct FavoritesView: View {
    @EnvironmentObject var store: LibraryStore
    private var songs: [Song] {
        store.sortedSongs(store.library.songs.filter { store.library.favoriteIDs.contains($0.id) })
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
