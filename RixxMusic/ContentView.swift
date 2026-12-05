import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum RootTab: String, CaseIterable, Identifiable, Hashable {
    case playlists, favorites, library, albums, search, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playlists: return "Listas"
        case .favorites: return "Favoritos"
        case .library: return "Biblioteca"
        case .albums: return "Álbumes"
        case .search: return L("search")
        case .settings: return "Ajustes"
        }
    }
    var icon: String {
        switch self {
        case .playlists: return "music.note.list"
        case .favorites: return "star.fill"
        case .library: return "play.square.stack.fill"
        case .albums: return "square.stack.fill"
        case .search: return "magnifyingglass"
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

private struct MiniPlayerBoundsKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var miniPlayerBounds: CGRect = .zero
    @State private var selectedTab: RootTab = .playlists
    @State private var tabResetIDs: [RootTab: Int] = [:]

    var body: some View {
        ZStack {
            Group {
                if #available(iOS 26.0, *) {
                    tabs.tabBarMinimizeBehavior(.never)
                } else {
                    tabs
                }
            }
            .allowsHitTesting(!player.showFullPlayer)
            .accessibilityHidden(player.showFullPlayer)

            // Keep the previous tab and mini player visible beneath the interactive
            // full-player sheet instead of covering them with an opaque modal.
            if player.showFullPlayer {
                FullPlayerView(miniPlayerBounds: miniPlayerBounds)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
            }
        }
        .onPreferenceChange(MiniPlayerBoundsKey.self) { bounds in
            if !bounds.isEmpty { miniPlayerBounds = bounds }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.92), value: player.showFullPlayer)
        .preferredColorScheme(colorScheme)
        .background(Color.clear)
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            tabContent(for: .playlists)
                .id(tabResetIDs[.playlists, default: 0])
                .tabItem { Label(RootTab.playlists.title, systemImage: RootTab.playlists.icon) }
                .tag(RootTab.playlists)
            tabContent(for: .favorites)
                .id(tabResetIDs[.favorites, default: 0])
                .tabItem { Label(RootTab.favorites.title, systemImage: RootTab.favorites.icon) }
                .tag(RootTab.favorites)
            tabContent(for: .search)
                .id(tabResetIDs[.search, default: 0])
                .tabItem { Label(RootTab.search.title, systemImage: RootTab.search.icon) }
                .tag(RootTab.search)
            tabContent(for: .albums)
                .id(tabResetIDs[.albums, default: 0])
                .tabItem { Label(RootTab.albums.title, systemImage: RootTab.albums.icon) }
                .tag(RootTab.albums)
            tabContent(for: .settings)
                .id(tabResetIDs[.settings, default: 0])
                .tabItem { Label(RootTab.settings.title, systemImage: RootTab.settings.icon) }
                .tag(RootTab.settings)
        }
    }

    private var tabSelection: Binding<RootTab> {
        Binding(
            get: { selectedTab },
            set: { tab in
                if selectedTab == tab {
                    tabResetIDs[tab, default: 0] += 1
                } else {
                    selectedTab = tab
                }
            }
        )
    }

    @ViewBuilder
    private func tabContent(for tab: RootTab) -> some View {
        // Reserve scroll space without creating an opaque footer behind the glass.
        // A single outer container keeps the player present at every navigation depth.
        ZStack {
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
                case .search:
                    RootScreen(title: L("search")) { GlobalSearchView(isActive: selectedTab == .search) }
                case .settings:
                    RootScreen(title: L("settings")) { SettingsView() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.currentSong != nil {
                MiniPlayer()
                    .frame(maxWidth: .infinity)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: MiniPlayerBoundsKey.self,
                                value: selectedTab == tab ? geometry.frame(in: .global) : .zero)
                        }
                    }
                    .opacity(player.showFullPlayer ? 0 : 1)
                    .padding(.horizontal, MiniPlayerLayout.horizontalInset)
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

// Native TabView re-selection pops embedded NavigationStacks on iOS 18+.
// Keep the legacy navigation container for older supported iOS versions.
private struct RootNavigationContainer<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }
                .navigationViewStyle(.stack)
        }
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
        RootNavigationContainer {
            content
                .navigationTitle(title)
        }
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
        return ["mp3", "flac", "m4a", "aac", "wav", "aiff", "aif", "caf"].compactMap { UTType(filenameExtension: $0, conformingTo: .audio) }.filter { $0.conforms(to: .audio) && !$0.isDynamic }
    }

    var body: some View {
        RootNavigationContainer {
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
                            importMessage = "\(L("imported")): \(summary.imported) · Reemplazadas: \(summary.replaced) · \(L("duplicates")): \(summary.duplicates)"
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

    private enum AlbumOrder: String, CaseIterable {
        case title, artist, modified, added, year
        var label: String {
            switch self {
            case .title: return L("sort_album")
            case .artist: return L("sort_artist")
            case .modified: return L("sort_last_modified")
            case .added: return L("sort_recently_added")
            case .year: return L("year")
            }
        }
    }
    @AppStorage("albumLibraryOrder") private var order: AlbumOrder = .title
    @AppStorage("albumLibraryAscending") private var ascending = true

    private func releaseYear(_ album: AlbumGroup) -> Int? {
        album.songs.compactMap { song -> Int? in
            let prefix = song.year.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4)
            guard prefix.count == 4, let year = Int(prefix), year > 0 else { return nil }
            return year
        }.min()
    }

    private var albums: [AlbumGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = store.albumGroups().filter {
            term.isEmpty || $0.title.localizedStandardContains(term) || $0.artist.localizedStandardContains(term)
        }
        return filtered.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch order {
            case .title: comparison = lhs.title.localizedStandardCompare(rhs.title)
            case .artist: comparison = lhs.artist.localizedStandardCompare(rhs.artist)
            case .modified, .added:
                let a = lhs.songs.map { order == .modified ? $0.dateModified : $0.dateAdded }.max() ?? 0
                let b = rhs.songs.map { order == .modified ? $0.dateModified : $0.dateAdded }.max() ?? 0
                comparison = a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
            case .year:
                let a = releaseYear(lhs), b = releaseYear(rhs)
                if a == nil && b != nil { return false }
                if a != nil && b == nil { return true }
                let x = a ?? 0, y = b ?? 0
                comparison = x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
            }
            if comparison == .orderedSame {
                let title = lhs.title.localizedStandardCompare(rhs.title)
                return title == .orderedSame ? lhs.id < rhs.id : title == .orderedAscending
            }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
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
                            MusicTypography.listTitle(album.title).lineLimit(1)
                            MusicTypography.listArtist(album.artist).lineLimit(1)
                            MusicTypography.secondary("\(album.songs.count) \(L("songs"))").font(.caption2)
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
        }
        .playerScrollClearance()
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
        .playerScrollClearance()
        .navigationTitle(L("albums"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Section {
                        ForEach(AlbumOrder.allCases, id: \.self) { option in
                            Button {
                                if order != option {
                                    order = option
                                    ascending = option == .title || option == .artist
                                }
                            } label: {
                                if order == option { Label(option.label, systemImage: "checkmark") }
                                else { Text(option.label) }
                            }
                        }
                    }
                    Section {
                        Button { ascending = true } label: {
                            if ascending { Label(L("ascending"), systemImage: "checkmark") }
                            else { Text(L("ascending")) }
                        }
                        Button { ascending = false } label: {
                            if !ascending { Label(L("descending"), systemImage: "checkmark") }
                            else { Text(L("descending")) }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").foregroundColor(.accentColor)
                }
                .accessibilityLabel(Text(L("sort_by")))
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
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var showingSongPicker = false
    private let initialAlbum: AlbumGroup

    init(album: AlbumGroup) { initialAlbum = album }

    private var album: AlbumGroup {
        store.albumGroups().first { $0.id == initialAlbum.id } ?? initialAlbum
    }

    private var songs: [Song] { album.songs }
    private var artistKey: String {
        SongArtistCredits.normalized(SongArtistCredits.primaryName(in: album.artist))
    }
    private var currentSongIDs: Set<String> { Set(songs.map(\.id)) }

    private var moreAlbums: [AlbumGroup] {
        store.albumGroups().filter { candidate in
            candidate.id != album.id && candidate.songs.contains {
                SongArtistCredits.normalized(SongArtistCredits.primaryArtist(in: $0)) == artistKey
            }
        }
    }

    private var appearingAlbums: [AlbumGroup] {
        store.albumGroups().filter { candidate in
            candidate.id != album.id && candidate.songs.contains { song in
                SongArtistCredits.artists(in: song).contains {
                    SongArtistCredits.normalized($0) == artistKey
                } && SongArtistCredits.normalized(SongArtistCredits.primaryArtist(in: song)) != artistKey
            }
        }
    }

    private var featuredSongs: [Song] {
        store.sortedSongs().filter { song in
            !currentSongIDs.contains(song.id) &&
            SongArtistCredits.artists(in: song).contains {
                SongArtistCredits.normalized($0) == artistKey
            } &&
            SongArtistCredits.normalized(SongArtistCredits.primaryArtist(in: song)) != artistKey
        }
    }

    private var moreSongs: [Song] {
        store.sortedSongs().filter { song in
            !currentSongIDs.contains(song.id) &&
            SongArtistCredits.normalized(SongArtistCredits.primaryArtist(in: song)) == artistKey
        }
    }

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
                onAdd: { playlistRequest = PlaylistAddRequest(songIDs: songs.map(\.id)) },
                usesAlbumLayout: true
            )
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            // Use the actual ID3 track number; fall back to its position in
            // the already disc/track-sorted album when metadata is missing.
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRow(song: song, context: songs, onPlay: { play($0) },
                        albumTrackNumber: index + 1,
                        albumPrimaryArtist: AlbumOrganizer.primaryArtist(in: songs.first?.displayArtist ?? album.artist))
                    .listRowInsets(EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 20))
                    .listRowBackground(Color.clear)
            }

            if !moreAlbums.isEmpty {
                RelatedContentSection(title: L("more_by_artist")) {
                    ForEach(moreAlbums) { album in
                        RelatedAlbumCard(album: album)
                    }
                }
                .listRowInsets(EdgeInsets(top: 18, leading: 20, bottom: player.currentSong != nil && (moreSongs.isEmpty && appearingAlbums.isEmpty && featuredSongs.isEmpty) ? 0 : 8, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if !appearingAlbums.isEmpty || !featuredSongs.isEmpty {
                RelatedContentSection(title: L("appears_in")) {
                    ForEach(appearingAlbums) { album in
                        RelatedAlbumCard(album: album)
                    }
                    ForEach(featuredSongs) { song in
                        RelatedSongCard(song: song, context: featuredSongs)
                    }
                }
                .listRowInsets(EdgeInsets(top: 18, leading: 20, bottom: player.currentSong != nil && (moreSongs.isEmpty) ? 0 : 8, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if !moreSongs.isEmpty {
                RelatedContentSection(title: L("more_songs_by_artist")) {
                    ForEach(moreSongs) { song in
                        RelatedSongCard(song: song, context: moreSongs)
                    }
                }
                .listRowInsets(EdgeInsets(top: 18, leading: 20, bottom: player.currentSong != nil && (true) ? 0 : 8, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .playerScrollClearance()
        .listStyle(.plain)
        .modifier(AlbumTransparentListModifier())
        .background {
            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let data = store.albumArtwork(for: album),
                       let image = ArtworkCache.shared.image(data, pixels: 400) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped().blur(radius: 55).scaleEffect(1.35).opacity(0.85)
                    } else {
                        LinearGradient(colors: [.petalDeep, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    LinearGradient(colors: [Color(red: 0.19, green: 0.20, blue: 0.29).opacity(0.40), .black.opacity(0.30), Color(red: 0.08, green: 0.13, blue: 0.24).opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .clipped()
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle(MusicTypography.title(album.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(L("rename")) {
                        renameText = album.title
                        showingRename = true
                    }
                    Button(L("artwork")) {
                        draftArtwork = store.albumArtwork(for: album)
                        showingCoverEditor = true
                    }
                    Button(L("select_songs")) { showingSongPicker = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel(Text("Opciones del álbum"))
            }
        }
        .sheet(item: $playlistRequest) { request in
            PlaylistPickerView(songIDs: request.songIDs)
        }
        .alert(L("rename"), isPresented: $showingRename) {
            TextField("Nombre del álbum", text: $renameText)
            Button(L("cancel"), role: .cancel) {}
            Button(L("save")) { store.renameAlbum(id: album.id, name: renameText) }
        }
        .sheet(isPresented: $showingSongPicker) {
            PlaylistSongPickerView(albumID: album.id)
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
        player.play(song: song, context: songs, name: album.title)
    }

    private func shuffle() {
        player.playShuffled(context: songs, name: album.title)
    }
}

private struct AlbumTransparentListModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content
                .scrollContentBackground(.hidden)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
        } else {
            content
        }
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
            MusicTypography.title(title)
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
    @EnvironmentObject private var player: AudioEngine
    let songs: [Song]
    let title: String
    var isFavorites = false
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
            if isFavorites && !selecting {
                HStack(spacing: 14) {
                    Button {
                        player.playShuffled(context: visibleSongs, name: L("favorites"), isFavorites: true)
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .background(Color.primary.opacity(0.10), in: Circle())
                            .foregroundColor(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L("shuffle")))

                    Button {
                        guard let first = visibleSongs.first else { return }
                        player.setShuffle(false)
                        store.updateSettings { $0.shuffle = false }
                        player.play(song: first, context: visibleSongs, name: L("favorites"), isFavorites: true)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text(L("play"))
                                .font(.system(size: 16, weight: .bold))
                        }
                        .foregroundColor(.black)
                        .frame(width: 160, height: 48)
                        .background(Color.white, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .disabled(visibleSongs.isEmpty)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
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
                                    MusicTypography.listTitle(song.displayTitle).lineLimit(1)
                                    MusicTypography.listArtist("\(song.displayArtist) · \(song.displayAlbum)").lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }.foregroundColor(.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(selectedIDs.contains(song.id) ? [.isSelected] : [])
                    } else {
                        SongRow(song: song, context: visibleSongs, onPlay: { selected in
                            if isFavorites {
                                player.play(song: selected, context: visibleSongs, name: L("favorites"), isFavorites: true)
                            } else {
                                player.play(song: selected, context: visibleSongs)
                            }
                        })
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
        .playerScrollClearance()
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
        .playerScrollClearance()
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
                Section(header: (isAlbums ? MusicTypography.title(group.0) : MusicTypography.secondary(group.0)).font(.headline)) {
                    ForEach(group.1) { song in SongRow(song: song, context: group.1) }
                }
            }
        }
        .playerScrollClearance()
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
        .playerScrollClearance()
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
        SongListView(songs: songs, title: L("favorites"), isFavorites: true)
    }
}

private enum SearchFilter: String, CaseIterable, Identifiable {
    case all, artists, albums, songs
    var id: String { rawValue }
    var title: String { L(rawValue == "all" ? "all" : rawValue) }
}

private struct SearchPresentation {
    let artists: [ArtistLibraryRecord]
    let titleAlbums: [AlbumGroup]
    let artistAlbums: [AlbumGroup]
    let appearingAlbums: [AlbumGroup]
    let songs: [Song]
    let appearingSongs: [Song]
}

struct GlobalSearchView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var query = ""
    @State private var filter: SearchFilter = .all
    @State private var catalog = LibrarySearchCatalog(songs: [])
    @State private var buildToken = UUID()
    @State private var hasCatalog = false
    @FocusState private var searchFocused: Bool
    let isActive: Bool

    private var results: SearchPresentation {
        let term = SongArtistCredits.normalized(query)
        guard !term.isEmpty else {
            return SearchPresentation(artists: [], titleAlbums: [], artistAlbums: [],
                                      appearingAlbums: [], songs: [], appearingSongs: [])
        }

        let matchingArtists = catalog.artists.filter { $0.id.contains(term) }
        let titleAlbums = catalog.albums.compactMap {
            $0.normalizedTitle.contains(term) ? $0.album : nil
        }
        let titleSongs = catalog.songs.compactMap {
            $0.normalizedTitle.contains(term) ? $0.song : nil
        }
        let artistAlbums = uniqueAlbums(matchingArtists.flatMap(\.albums))
        let appearingAlbums = uniqueAlbums(matchingArtists.flatMap(\.appearingAlbums))
            .filter { album in !titleAlbums.contains(where: { $0.id == album.id }) &&
                !artistAlbums.contains(where: { $0.id == album.id }) }
        let songs = uniqueSongs(
            (matchingArtists.isEmpty && !titleAlbums.isEmpty ? [] : titleSongs) +
            matchingArtists.flatMap(\.primarySongs)
        )
        let songIDs = Set(songs.map(\.id))
        let appearingSongs = uniqueSongs(matchingArtists.flatMap(\.featuredSongs))
            .filter { !songIDs.contains($0.id) }

        return SearchPresentation(
            artists: matchingArtists,
            titleAlbums: titleAlbums,
            artistAlbums: artistAlbums.filter { album in
                !titleAlbums.contains(where: { $0.id == album.id })
            },
            appearingAlbums: appearingAlbums,
            songs: songs,
            appearingSongs: appearingSongs
        )
    }

    var body: some View {
        let matches = results
        let hasVisibleResults = showsAnyResults(for: matches)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.accentColor)
                TextField(L("search"), text: $query)
                    .focused($searchFocused)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L("clear_search")))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SearchFilter.allCases) { option in
                        Button { filter = option } label: {
                            Text(option.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(filter == option ? Color.accentColor : Color.primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    filter == option ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if filter == .all || filter == .artists {
                        if !matches.artists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                searchSectionHeading(L("artists"))
                                ForEach(matches.artists) { artist in
                                    NavigationLink {
                                        ArtistDetailView(artist: artist)
                                    } label: {
                                        HStack(spacing: 12) {
                                            ArtworkView(artist.artworkData, cornerRadius: 28)
                                                .frame(width: 48, height: 48)
                                                .clipShape(Circle())
                                            MusicTypography.listArtist(artist.name)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if filter == .all || filter == .albums {
                        if !matches.titleAlbums.isEmpty {
                            albumResults(matches.titleAlbums, title: L("albums"))
                        }
                        if !matches.artistAlbums.isEmpty {
                            albumResults(matches.artistAlbums, title: L("albums_by_artist"))
                        }
                        if !matches.appearingAlbums.isEmpty {
                            albumResults(matches.appearingAlbums, title: L("appears_in"))
                        }
                    }

                    if filter == .all || filter == .songs {
                        if !matches.songs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                searchSectionHeading(L("songs"))
                                ForEach(matches.songs) { song in
                                    SongRow(song: song, context: matches.songs)
                                }
                            }
                        }
                        if !matches.appearingSongs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                searchSectionHeading(L("appears_in"))
                                ForEach(matches.appearingSongs) { song in
                                    SongRow(song: song, context: matches.appearingSongs)
                                }
                            }
                        }
                    }

                    if hasCatalog &&
                        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                        !hasVisibleResults {
                        Text(L("no_results"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 36)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            }
            .playerScrollClearance()
        }
        .onAppear {
            focusSearchIfActive()
        }
        .onReceive(store.$library) { library in
            rebuildCatalog(from: library.songs)
        }
        .onChange(of: isActive) { active in
            if active {
                focusSearchIfActive()
            } else {
                searchFocused = false
            }
        }
    }

    private func albumResults(_ albums: [AlbumGroup], title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            searchSectionHeading(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        RelatedAlbumCard(album: album, artworkSize: 116)
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func searchSectionHeading(_ title: String) -> some View {
        MusicTypography.title(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.primary)
    }

    private func rebuildCatalog(from songs: [Song]) {
        let token = UUID()
        buildToken = token
        DispatchQueue.global(qos: .userInitiated).async {
            let newCatalog = LibrarySearchCatalog(songs: songs)
            DispatchQueue.main.async {
                guard self.buildToken == token else { return }
                self.catalog = newCatalog
                self.hasCatalog = true
            }
        }
    }

    private func focusSearchIfActive() {
        guard isActive else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.searchFocused = true
        }
    }

    private func showsAnyResults(for matches: SearchPresentation) -> Bool {
        switch filter {
        case .all:
            return !matches.artists.isEmpty || !matches.titleAlbums.isEmpty ||
                !matches.artistAlbums.isEmpty || !matches.appearingAlbums.isEmpty ||
                !matches.songs.isEmpty || !matches.appearingSongs.isEmpty
        case .artists:
            return !matches.artists.isEmpty
        case .albums:
            return !matches.titleAlbums.isEmpty || !matches.artistAlbums.isEmpty ||
                !matches.appearingAlbums.isEmpty
        case .songs:
            return !matches.songs.isEmpty || !matches.appearingSongs.isEmpty
        }
    }

    private func uniqueSongs(_ songs: [Song]) -> [Song] {
        var seen = Set<String>()
        return songs.filter { seen.insert($0.id).inserted }
    }

    private func uniqueAlbums(_ albums: [AlbumGroup]) -> [AlbumGroup] {
        var seen = Set<String>()
        return albums.filter { seen.insert($0.id).inserted }
    }

}

private struct RelatedContentSection<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MusicTypography.title(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    content
                }
                .padding(.vertical, 1)
            }
        }
    }
}

private struct RelatedAlbumCard: View {
    @EnvironmentObject private var store: LibraryStore
    let album: AlbumGroup
    var artworkSize: CGFloat = 142

    var body: some View {
        NavigationLink {
            AlbumDetailView(album: album)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ArtworkView(store.albumArtwork(for: album), cornerRadius: 9)
                    .frame(width: artworkSize, height: artworkSize)
                MusicTypography.listTitle(album.title)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                MusicTypography.listArtist(album.artist)
                    .lineLimit(1)
            }
            .frame(width: artworkSize, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct RelatedSongCard: View {
    @EnvironmentObject private var player: AudioEngine
    let song: Song
    let context: [Song]
    private let artworkSize: CGFloat = 142

    var body: some View {
        Button {
            player.play(song: song, context: context, name: song.displayAlbum)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ArtworkView(song.artworkData, cornerRadius: 9)
                    .frame(width: artworkSize, height: artworkSize)
                MusicTypography.listTitle(song.displayTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                MusicTypography.listArtist("\(song.displayArtist) · \(song.displayAlbum)")
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(width: artworkSize, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(L("play")) \(song.displayTitle), \(song.displayArtist)"))
    }
}

private struct ArtistDetailView: View {
    let artist: ArtistLibraryRecord

    private var allSongs: [Song] {
        var seen = Set<String>()
        return (artist.primarySongs + artist.featuredSongs).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        List {
            if !artist.albums.isEmpty {
                Section(L("albums")) {
                    ForEach(artist.albums) { album in
                        albumRow(album)
                    }
                }

            }
            if !artist.primarySongs.isEmpty {
                Section(L("songs")) {
                    ForEach(artist.primarySongs) { song in
                        SongRow(song: song, context: allSongs)
                    }
                }
            }
            if !artist.appearingAlbums.isEmpty || !artist.featuredSongs.isEmpty {
                Section(L("appears_in")) {
                    ForEach(artist.appearingAlbums) { album in
                        albumRow(album)
                    }
                    ForEach(artist.featuredSongs) { song in
                        SongRow(song: song, context: allSongs)
                    }
                }
            }

        }
        .playerScrollClearance()
        .listStyle(.plain)
        .navigationTitle(MusicTypography.secondary(artist.name))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func albumRow(_ album: AlbumGroup) -> some View {
        NavigationLink {
            AlbumDetailView(album: album)
        } label: {
            HStack(spacing: 12) {
                ArtworkView(album.songs.first(where: { $0.artworkData != nil })?.artworkData)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    MusicTypography.listTitle(album.title).lineLimit(1)
                    MusicTypography.listArtist(album.artist).lineLimit(1)
                }
            }
        }
    }
}

private struct SearchView: View {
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
                        NavigationLink {
                            SongListView(songs: store.library.songs.filter { $0.displayArtist == name }, title: name)
                        } label: { MusicTypography.secondary(name) }
                    }
                }
            }
            if !matchedAlbums.isEmpty {
                Section(L("albums")) {
                    ForEach(matchedAlbums, id: \.self) { name in
                        NavigationLink {
                            SongListView(songs: store.library.songs.filter { $0.displayAlbum == name }, title: name)
                        } label: { MusicTypography.title(name) }
                    }
                }
            }
            if !matchedPlaylists.isEmpty {
                Section(L("playlists")) {
                    ForEach(matchedPlaylists) { playlist in
                        NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: { MusicTypography.title(playlist.name) }
                    }
                }
            }
            if !query.isEmpty && matchedSongs.isEmpty && matchedArtists.isEmpty && matchedAlbums.isEmpty && matchedPlaylists.isEmpty {
                Text(L("no_results")).foregroundColor(.secondary)
            }
        }
        .playerScrollClearance()
        .navigationTitle(L("search"))
    }
}


private struct PlayerScrollClearance: ViewModifier {
    @EnvironmentObject private var player: AudioEngine
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            // Match the compact player rather than reserving space for the old 61pt bar.
            // Leave a small readable gap above its top edge at the end of a list.
            content.contentMargins(.bottom, player.currentSong == nil ? 0 : MiniPlayerLayout.height + 6, for: .scrollContent)
        } else {
            content
        }
    }
}

extension View {
    func playerScrollClearance() -> some View {
        modifier(PlayerScrollClearance())
    }
}

