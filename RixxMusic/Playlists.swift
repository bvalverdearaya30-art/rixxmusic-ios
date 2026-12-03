import SwiftUI
import UniformTypeIdentifiers

struct PlaylistAddRequest: Identifiable {
    let id = UUID()
    let songIDs: [String]
}

struct PlaylistListView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var showingNew = false
    @State private var newName = ""

    private var playlists: [Playlist] { store.sortedPlaylists() }

    var body: some View {
        List {
            ForEach(playlists) { playlist in
                NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                    HStack(spacing: 12) {
                        ArtworkView(playlist.artworkData).frame(width: 52, height: 52)
                        VStack(alignment: .leading) {
                            MusicTypography.title(playlist.name).font(.body.weight(.semibold))
                            MusicTypography.secondary("\(playlist.songIDs.count) \(L("songs"))").font(.caption)
                        }
                    }
                }
            }
            .onDelete { indexSet in
                let playlistIDs = indexSet.map { playlists[$0].id }
                for id in playlistIDs { store.deletePlaylist(id: id) }
            }
        }
        .playerScrollClearance()
        .navigationTitle(L("playlists"))
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                PlaylistSortMenu(mode: store.settings.playlistSortMode, direction: store.settings.playlistSortDirection) { mode, direction in
                    store.updateSettings {
                        $0.playlistSortMode = mode
                        $0.playlistSortDirection = direction
                    }
                }
                Button { showingNew = true } label: { Image(systemName: "plus") }
            }
        }
        .alert(L("new_playlist"), isPresented: $showingNew) {
            TextField(L("playlist_name"), text: $newName)
            Button(L("cancel"), role: .cancel) { newName = "" }
            Button(L("save")) {
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    _ = store.createPlaylist(name: newName.trimmingCharacters(in: .whitespaces))
                    newName = ""
                }
            }
        }
    }
}

struct PlaylistDetailView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    let playlistID: String
    @State private var showingDuplicates = false
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var editMode: EditMode = .inactive
    private enum Editor: String, Identifiable {
        case cover, songs, files
        var id: String { rawValue }
    }
    @State private var editor: Editor?
    @State private var coverData: Data?
    @State private var playlistRequest: PlaylistAddRequest?
    @State private var editingSong: Song?
    @State private var albumDestination: AlbumGroup?
    @State private var showingAddOptions = false
    @State private var importMessage = ""
    @State private var query = ""
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool

    private var playlist: Playlist? { store.library.playlists.first { $0.id == playlistID } }
    private var albumNavigationActive: Binding<Bool> {
        Binding(
            get: { albumDestination != nil },
            set: { if !$0 { albumDestination = nil } }
        )
    }
    private var importTypes: [UTType] {
        return ["mp3", "flac", "m4a", "aac", "wav", "aiff", "aif", "caf"].compactMap { UTType(filenameExtension: $0, conformingTo: .audio) }.filter { $0.conforms(to: .audio) && !$0.isDynamic }
    }

    private var songs: [Song] {
        guard let playlist else { return [] }
        return store.songs(in: playlist)
    }
    private var playlistArtworkData: Data? {
        playlist?.artworkData ?? songs.first(where: { $0.artworkData != nil })?.artworkData
    }

    private var visibleSongs: [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return songs }
        return songs.filter { song in
            [song.displayTitle, song.displayArtist, song.displayAlbum].contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        Group {
            if let playlist {
                List {
                    CollectionDetailHeader(
                        artworkData: playlistArtworkData,
                        title: playlist.name,
                        subtitle: "\(songs.count) \(L("songs"))",
                        isDisabled: songs.isEmpty,
                        isAddDisabled: store.isImporting,
                        onShuffle: {
                            player.playShuffled(context: songs, name: playlist.name, playlistID: playlist.id)
                        },
                        onPlay: {
                            if let first = songs.first {
                                player.play(song: first, context: songs, name: playlist.name, playlistID: playlist.id)
                            }
                        },
                        onAdd: { showingAddOptions = true }
                    )
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                    .listRowSeparator(.hidden)

                    if visibleSongs.isEmpty && !songs.isEmpty && !query.isEmpty {
                        Text(L("no_results")).foregroundColor(.secondary)
                    }
                    ForEach(visibleSongs) { song in
                        HStack(spacing: 10) {
                            Button {
                                player.play(song: song, context: visibleSongs, name: playlist.name, playlistID: playlist.id)
                            } label: {
                                HStack(spacing: 10) {
                                    ArtworkView(song.artworkData).frame(width: 42, height: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        MusicTypography.title(song.displayTitle).font(MusicTypography.listTitleFont).foregroundColor(.primary)
                                        MusicTypography.secondary(song.displayArtist).font(MusicTypography.listArtistFont)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Menu {
                                Button { player.playNext(song: song) } label: {
                                    Label(L("play_next"), systemImage: "text.insert")
                                }
                                Button { store.toggleFavorite(song.id) } label: {
                                    Label(store.isFavorite(song.id) ? L("remove_from_favorites") : L("add_to_favorites"),
                                          systemImage: store.isFavorite(song.id) ? "heart.fill" : "heart")
                                }
                                Button { playlistRequest = PlaylistAddRequest(songIDs: [song.id]) } label: {
                                    Label(L("add_to_playlist"), systemImage: "music.note.list")
                                }
                                Button { editingSong = song } label: {
                                    Label(L("edit_metadata"), systemImage: "square.and.pencil")
                                }
                                Button(role: .destructive) {
                                    store.remove(songID: song.id, fromPlaylist: playlist.id)
                                } label: {
                                    Label(L("remove_from_playlist"), systemImage: "trash")
                                }
                                if let album = store.albumGroup(containing: song.id) {
                                    Button { albumDestination = album } label: {
                                        Label(L("go_to_album"), systemImage: "square.stack")
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis").font(.headline).foregroundColor(.secondary).frame(width: 30, height: 30)
                            }
                        }
                    }
                    .onMove { indices, newOffset in
                        guard query.isEmpty else { return }
                        store.moveSong(inPlaylist: playlist.id, from: indices, to: newOffset)
                    }
                }
                .background {
                    NavigationLink(
                        destination: Group {
                            if let albumDestination {
                                AlbumDetailView(album: albumDestination)
                            } else {
                                EmptyView()
                            }
                        },
                        isActive: albumNavigationActive
                    ) {
                        EmptyView()
                    }
                    .hidden()
                }
                .playerScrollClearance()
                .listStyle(.plain)
                .environment(\.editMode, $editMode)
                .safeAreaInset(edge: .top) {
                    if showingSearch {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundColor(.accentColor)
                            TextField(L("search_songs"), text: $query).focused($searchFocused)
                                .submitLabel(.search)
                            if !query.isEmpty {
                                Button { query = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }.buttonStyle(.borderless)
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
                .confirmationDialog(L("add_to_playlist"), isPresented: $showingAddOptions, titleVisibility: .visible) {
                    Button(L("add_songs_from_library")) { editor = .songs }
                    Button(L("add_songs_from_files")) { editor = .files }
                    Button(L("cancel"), role: .cancel) {}
                }
                .alert(L("import_music"), isPresented: Binding(
                    get: { !importMessage.isEmpty },
                    set: { if !$0 { importMessage = "" } }
                )) {
                    Button(L("done"), role: .cancel) { importMessage = "" }
                } message: {
                    Text(importMessage)
                }
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            showingSearch.toggle()
                        } label: {
                            Image(systemName: showingSearch ? "xmark" : "magnifyingglass").foregroundColor(.accentColor)
                        }
                        .accessibilityLabel(Text(L("search_songs")))
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button(L("rename")) {
                                renameText = playlist.name
                                showingRename = true
                            }
                            Button(L("artwork")) {
                                coverData = playlist.artworkData
                                editor = .cover
                            }
                            Button(L("select_songs")) { editor = .songs }
                            Button { showingDuplicates = true } label: {
                                Label("Detectar duplicados", systemImage: "doc.on.doc")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        SongSortMenu(mode: playlist.sortMode, direction: playlist.sortDirection, includesManual: true) { mode, direction in
                            store.setPlaylistSort(id: playlist.id, mode: mode, direction: direction)
                            editMode = mode == .manual ? .active : .inactive
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if playlist.sortMode == .manual {
                            EditButton()
                        }
                    }
                }
            } else { Text(L("no_results")) }
        }
        .navigationTitle(L("playlists"))
        .onChange(of: songs.map(\.id)) { _ in
            player.syncPlaylistOrder(id: playlistID, songs: songs)
        }
        .onAppear {
            if playlist?.sortMode == .manual { editMode = .active }
        }
        .alert(L("rename"), isPresented: $showingRename) {
            TextField(L("playlist_name"), text: $renameText)
            Button(L("cancel"), role: .cancel) {}
            Button(L("save")) {
                if !renameText.isEmpty { store.renamePlaylist(id: playlistID, name: renameText) }
            }
        }
        .sheet(isPresented: $showingDuplicates) {
            PlaylistDuplicatesView(playlistID: playlistID)
        }
        .sheet(item: $editor) { item in
            switch item {
            case .cover:
                CoverEditorView(data: $coverData, title: L("artwork")) {
                    store.setPlaylistArtwork(id: playlistID, artwork: coverData)
                    editor = nil
                }
            case .songs:
                PlaylistSongPickerView(playlistID: playlistID)
            case .files:
                OpenInPlaceDocumentPicker(
                    contentTypes: importTypes,
                    allowsMultipleSelection: true,
                    onPick: { urls in
                        editor = nil
                        store.importURLs(urls) { summary in
                            let addedCount = store.add(songIDs: summary.songIDs, toPlaylist: playlistID)
                            importMessage = "\(L("imported")): \(summary.imported) · Reemplazadas: \(summary.replaced) · \(L("duplicates")): \(summary.duplicates) · \(L("add_to_playlist")): \(addedCount)"
                            if !summary.failures.isEmpty {
                                importMessage += "\n\n\(summary.failures.joined(separator: "\n"))"
                            }
                        }
                    },
                    onCancel: { editor = nil }
                )
                .ignoresSafeArea()
            }
        }
        .sheet(item: $playlistRequest) { request in
            PlaylistPickerView(songIDs: request.songIDs)
        }
        .sheet(item: $editingSong) { song in
            MetadataEditorView(song: song)
        }
    }
}

struct PlaylistPickerView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.presentationMode) private var presentation
    let songIDs: [String]
    var onAdded: (() -> Void)? = nil
    @State private var newName = ""
    @State private var showingNew = false
    @State private var message = ""
    private var playlists: [Playlist] { store.sortedPlaylists() }

    var body: some View {
        NavigationView {
            List {
                ForEach(playlists) { playlist in
                    Button {
                        let count = store.add(songIDs: songIDs, toPlaylist: playlist.id)
                        if count > 0 {
                            onAdded?()
                            presentation.wrappedValue.dismiss()
                        } else {
                            message = L("playlist_no_new_songs")
                        }
                    } label: {
                        HStack {
                            ArtworkView(playlist.artworkData).frame(width: 40, height: 40)
                            MusicTypography.title(playlist.name).foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "plus").foregroundColor(.accentColor)
                        }
                    }.buttonStyle(.borderless)
                }
                Button { showingNew = true } label: {
                    Label(L("new_playlist"), systemImage: "plus.circle").foregroundColor(.accentColor)
                }
            }
            .navigationTitle(L("add_to_playlist"))
            .confirmationDialog(message, isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } }), titleVisibility: .visible) {
                Button(L("done"), role: .cancel) { message = "" }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { presentation.wrappedValue.dismiss() } }
            }
            .alert(L("new_playlist"), isPresented: $showingNew) {
                TextField(L("playlist_name"), text: $newName)
                Button(L("cancel"), role: .cancel) {}
                Button(L("save")) {
                    if !newName.isEmpty {
                        var seen = Set<String>()
                        _ = store.createPlaylist(name: newName, songIDs: songIDs.filter { seen.insert($0).inserted })
                        onAdded?()
                        newName = ""
                        presentation.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}

struct PlaylistSongPickerView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let playlistID: String?
    let albumID: String?
    @State private var query = ""
    @State private var selected: Set<String> = []
    @State private var playlistRequest: PlaylistAddRequest?

    init(playlistID: String) {
        self.playlistID = playlistID
        self.albumID = nil
    }

    init(albumID: String) {
        self.playlistID = nil
        self.albumID = albumID
    }

    private func addSelection(_ songs: [Song]) {
        let ids = songs.filter { selected.contains($0.id) }.map(\.id)
        if albumID != nil {
            guard !ids.isEmpty else { return }
            playlistRequest = PlaylistAddRequest(songIDs: ids)
        } else if let playlistID {
            store.add(songIDs: ids, toPlaylist: playlistID)
            dismiss()
        }
    }

    var body: some View {
        let allSongs: [Song] = albumID.map { id in
            store.albumGroups().first { $0.id == id }?.songs ?? []
        } ?? store.sortedSongs()
        let existing = Set(playlistID.flatMap { id in store.library.playlists.first { $0.id == id }?.songIDs } ?? [])
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = q.isEmpty ? allSongs : allSongs.filter {
            $0.displayTitle.localizedStandardContains(q) || $0.displayArtist.localizedStandardContains(q)
        }
        NavigationView {
            List {
                TextField(L("search"), text: $query).textFieldStyle(.roundedBorder)
                Section {
                    Button(L("select_all_songs")) { selected = Set(allSongs.map(\.id)).subtracting(existing) }
                    Button(L("deselect_all_songs")) { selected.removeAll() }
                    Button("\(L("add_to_playlist")) (\(selected.count))") {
                        addSelection(allSongs)
                    }.disabled(selected.isEmpty)
                }.buttonStyle(.borderless).foregroundColor(.accentColor)
                ForEach(visible) { song in
                    Button {
                        if selected.contains(song.id) { selected.remove(song.id) }
                        else { selected.insert(song.id) }
                    } label: {
                        HStack {
                            ArtworkView(song.artworkData).frame(width: 40, height: 40)
                            VStack(alignment: .leading) {
                                MusicTypography.title(song.displayTitle).font(MusicTypography.listTitleFont).foregroundColor(.primary)
                                MusicTypography.secondary(song.displayArtist).font(MusicTypography.listArtistFont)
                            }
                            Spacer()
                            Image(systemName: existing.contains(song.id) || selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(existing.contains(song.id) ? .secondary : .accentColor)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(existing.contains(song.id))
                }
            }
            .navigationTitle(L("select_songs"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("done")) {
                        addSelection(allSongs)
                    }
                    .disabled(albumID != nil && selected.isEmpty)
                }
            }
        }.navigationViewStyle(.stack)
        .sheet(item: $playlistRequest) { request in
            PlaylistPickerView(songIDs: request.songIDs, onAdded: {
                selected.removeAll()
            })
        }
    }
}

struct CoverEditorView: View {
    @Environment(\.presentationMode) private var presentation
    @Binding var data: Data?
    let title: String
    let onSave: () -> Void
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var importError: String?

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                ArtworkView(data, cornerRadius: 16).frame(width: 220, height: 220)
                HStack(spacing: 16) {
                    Button(L("choose_photo")) { showingPhotos = true }
                    Button(L("choose_file")) { showingFiles = true }
                    Button("Eliminar portada", role: .destructive) { data = Data() }
                        .foregroundColor(.red)
                }
                .font(.subheadline)
                .foregroundColor(.accentColor)
                Spacer()
            }
            .padding()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("save"), action: onSave) }
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { presentation.wrappedValue.dismiss() } }
            }
            .sheet(isPresented: $showingPhotos) { PhotoPicker(imageData: $data) }
            .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        data = try Data(contentsOf: url)
                    } catch {
                        importError = error.localizedDescription
                    }
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled {
                        importError = error.localizedDescription
                    }
                }
            }
            .alert(L("choose_file"), isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button(L("done"), role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
    }
}


private struct PlaylistDuplicatesView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @Environment(\.dismiss) private var dismiss
    let playlistID: String
    @State private var selected = Set<String>()
    @State private var confirmingFiles = false
    @State private var deletionMessage = ""

    private var songs: [Song] {
        guard let playlist = store.library.playlists.first(where: { $0.id == playlistID }) else { return [] }
        return store.songs(in: playlist)
    }

    private func groups(_ songs: [Song]) -> [[Song]] {
        var parent = Array(songs.indices)
        func root(_ index: Int) -> Int {
            var i = index
            while parent[i] != i { i = parent[i] }
            return i
        }
        func join(_ a: Int, _ b: Int) {
            let artist = SongArtistCredits.normalized(songs[a].artist)
            guard !artist.isEmpty, artist == SongArtistCredits.normalized(songs[b].artist) else { return }
            let x = root(a), y = root(b)
            if x != y { parent[y] = x }
        }
        var hashes: [String: Int] = [:]
        var metadata: [String: [Int]] = [:]
        for (i, song) in songs.enumerated() {
            let artistKey = SongArtistCredits.normalized(song.artist)
            if !song.fileHash.isEmpty && !artistKey.isEmpty {
                let hashKey = artistKey + "\u{001F}" + song.fileHash
                if let previous = hashes[hashKey] { join(previous, i) }
                else { hashes[hashKey] = i }
            }
            let title = SongArtistCredits.normalized(song.title)
            let artist = SongArtistCredits.normalized(song.artist)
            if !title.isEmpty && !artist.isEmpty && song.duration.isFinite && song.duration > 0 {
                let key = title + "\u{001F}" + artist
                metadata[key, default: []].append(i)
            }
        }
        // Also surface possible duplicates with a shared title prefix.
        // Require two complete matching words, or a one-character suffix
        // on a sufficiently long title. Never delete automatically.
        func titleWords(_ value: String) -> [String] {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        }
        var prefixes: [String: [Int]] = [:]
        var titles: [String: [Int]] = [:]
        for (i, song) in songs.enumerated() {
            let words = titleWords(song.title)
            let compact = words.joined(separator: " ")
            let artist = SongArtistCredits.normalized(song.artist)
            guard !compact.isEmpty, !artist.isEmpty else { continue }
            titles[artist + "\u{001F}" + compact, default: []].append(i)
            if words.count >= 2 {
                let key = artist + "\u{001F}" + words.prefix(2).joined(separator: " ")
                prefixes[key, default: []].append(i)
            }
        }
        for bucket in prefixes.values {
            if let first = bucket.first {
                for i in bucket.dropFirst() { join(first, i) }
            }
        }
        for (title, bucket) in titles {
            guard let first = bucket.first else { continue }
            for i in bucket.dropFirst() { join(first, i) }
            if (title.split(separator: "\u{001F}").last?.count ?? 0) >= 5 {
                let shorter = String(title.dropLast()).trimmingCharacters(in: .whitespaces)
                if let other = titles[shorter]?.first { join(first, other) }
            }
        }
        for bucket in metadata.values {
            let ordered = bucket.sorted { songs[$0].duration < songs[$1].duration }
            for (a, b) in zip(ordered, ordered.dropFirst()) {
                if songs[b].duration - songs[a].duration <= 1 { join(a, b) }
            }
        }
        var result: [Int: [Song]] = [:]
        for i in songs.indices { result[root(i), default: []].append(songs[i]) }
        return result.values.filter { $0.count > 1 }.sorted {
            $0[0].displayTitle.localizedStandardCompare($1[0].displayTitle) == .orderedAscending
        }
    }

    var body: some View {
        let matches = groups(songs)
        NavigationView {
            List {
                if matches.isEmpty {
                    Text("No se encontraron canciones duplicadas").foregroundColor(.secondary)
                } else {
                    ForEach(matches.indices, id: \.self) { index in
                        Section(header: (MusicTypography.title(matches[index][0].displayTitle + " · ") + MusicTypography.secondary(matches[index][0].displayArtist))) {
                            ForEach(matches[index]) { song in
                                HStack {
                                    Button {
                                        player.play(song: song, context: songs, name: store.library.playlists.first(where: { $0.id == playlistID })?.name ?? "", playlistID: playlistID)
                                    } label: {
                                        HStack {
                                            ArtworkView(song.artworkData).frame(width: 40, height: 40)
                                            VStack(alignment: .leading) {
                                                MusicTypography.title(song.displayTitle).font(MusicTypography.listTitleFont).foregroundColor(.primary)
                                                MusicTypography.secondary(song.displayArtist + " · " + (song.fileName as NSString).pathExtension.uppercased()).font(MusicTypography.listArtistFont)
                                            }
                                        }
                                    }.buttonStyle(.borderless)
                                    Spacer()
                                    Button {
                                        if selected.contains(song.id) { selected.remove(song.id) }
                                        else { selected.insert(song.id) }
                                    } label: {
                                        Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                                    }.buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Duplicados")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    HStack(spacing: 12) {
                        Button("Eliminar", role: .destructive) { confirmingFiles = true }
                            .font(.subheadline)
                            .foregroundColor(.red)
                            .disabled(selected.isEmpty || matches.contains { group in group.allSatisfy { selected.contains($0.id) } } || store.isImporting)
                        Button(L("done")) { dismiss() }
                    }
                }
            }
            .confirmationDialog("¿Eliminar los archivos originales seleccionados?", isPresented: $confirmingFiles, titleVisibility: .visible) {
                Button("Eliminar definitivamente", role: .destructive) {
                    let current = groups(songs)
                    guard !store.isImporting, !current.contains(where: { group in group.allSatisfy { selected.contains($0.id) } }) else { return }
                    let targets = current.flatMap { $0 }.filter { selected.contains($0.id) }
                    var errors: [String] = []
                    var deleted = 0
                    for song in targets {
                        do {
                            try store.deleteDuplicateIncludingOriginal(song: song)
                            deleted += 1
                        } catch {
                            errors.append(song.displayTitle + ": " + error.localizedDescription)
                        }
                    }
                    selected.removeAll()
                    deletionMessage = "Archivos eliminados: \\(deleted)" + (errors.isEmpty ? "" : "\\n\\n" + errors.joined(separator: "\\n"))
                }
                Button(L("cancel"), role: .cancel) {}
            } message: {
                Text("Se eliminarán los originales de su carpeta de importación, las copias internas y las referencias de todas las playlists. Esta acción no se puede deshacer. Revisa que no sean versiones distintas.")
            }
            .alert("Resultado", isPresented: Binding(get: { !deletionMessage.isEmpty }, set: { if !$0 { deletionMessage = "" } })) {
                Button(L("done"), role: .cancel) { deletionMessage = "" }
            } message: { Text(deletionMessage) }
        }.navigationViewStyle(.stack)
    }
}
