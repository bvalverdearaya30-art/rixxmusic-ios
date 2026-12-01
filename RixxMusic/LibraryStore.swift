import Foundation
import CryptoKit
import AVFoundation
import SwiftUI

struct ImportSummary {
    var imported = 0
    var duplicates = 0
    var failures: [String] = []
}

enum LibraryStoreError: LocalizedError {
    case songNotFound(String)

    var errorDescription: String? {
        switch self {
        case .songNotFound(let id):
            return "\(L("metadata_song_not_found")) \(id)"
        }
    }
}

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var library: LibraryData {
        didSet {
                if !updatingReferencesOnly {
                    sortedCache = nil
                    sortedSubsetCache = nil
                    playlistSongCache.removeAll()
                    songIndex = nil
                    albumGroupsCache = nil
                }
        }
    }
    @Published var settings: AppSettings

    let documentsDirectory: URL
    let musicDirectory: URL
    let backupsDirectory: URL

    private let libraryURL: URL
    private let settingsURL: URL
    private let allowed = ["mp3", "m4a", "aac", "flac", "wav"]
    private var sortedCache: (SortMode, SortDirection, [Song])?
    private var sortedSubsetCache: (ids: [String], mode: SortMode, direction: SortDirection, songs: [Song])?
    private var playlistSongCache: [String: (SortMode, SortDirection, [Song])] = [:]
    private var songIndex: [String: Song]?
    private var albumGroupsCache: [AlbumGroup]?
    private var updatingReferencesOnly = false
    private let libraryWriteQueue = DispatchQueue(label: "com.rixxmusic.library.persistence", qos: .utility)
    private var pendingFavoriteSave: DispatchWorkItem?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        documentsDirectory = docs
        musicDirectory = docs.appendingPathComponent("Music", isDirectory: true)
        backupsDirectory = docs.appendingPathComponent("Backups", isDirectory: true)
        libraryURL = docs.appendingPathComponent("library.json")
        settingsURL = docs.appendingPathComponent("settings.json")
        try? FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)

        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? Data(contentsOf: libraryURL), let value = try? decoder.decode(LibraryData.self, from: data) {
            library = value
        } else { library = LibraryData() }
        if let data = try? Data(contentsOf: settingsURL), let value = try? decoder.decode(AppSettings.self, from: data) {
            settings = value
        } else { settings = AppSettings() }
        UserDefaults.standard.set(settings.language.rawValue, forKey: "petal.language")
        repairImportedMetadata()
    }

    private func repairImportedMetadata() {
        var changed = false
        for i in library.songs.indices where library.songs[i].extraMetadata == nil {
            var song = library.songs[i]
            let url = song.fileURL(musicDirectory)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let meta = MetadataReader.extract(url: url)
            if song.title.isEmpty || song.title == song.originalName { song.title = meta.title.isEmpty ? (song.originalName as NSString).deletingPathExtension : meta.title }
            if song.artist.isEmpty || ["artista desconocido", "unknown artist"].contains(song.artist.lowercased()) { song.artist = meta.artist }
            if song.album.isEmpty { song.album = meta.album }
            if song.genre.isEmpty { song.genre = meta.genre }
            if song.year.isEmpty { song.year = meta.year }
            if song.track == 0 { song.track = meta.track }
            if song.duration <= 0 { song.duration = meta.duration }
            if song.artworkData == nil { song.artworkData = meta.artwork }
            song.extraMetadata = meta.extra
            library.songs[i] = song
            changed = true
        }
        if changed { save() }
    }

    func save() {
        // All writes to library.json use one serial queue, so a delayed favorite
        // snapshot can never overwrite a newer import, playlist or restored backup.
        pendingFavoriteSave?.cancel()
        pendingFavoriteSave = nil
        let snapshot = library
        libraryWriteQueue.sync { writeLibrary(snapshot) }
        saveSettings()
    }

    private func writeLibrary(_ snapshot: LibraryData) {
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: libraryURL, options: .atomic)
        }
    }

    private func scheduleFavoriteSave() {
        // Coalesce rapid taps, without encoding artwork or writing JSON on the UI thread.
        pendingFavoriteSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushFavoriteSave() }
        pendingFavoriteSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: work)
    }

    func flushFavoriteSave() {
        guard let pending = pendingFavoriteSave else { return }
        pending.cancel()
        pendingFavoriteSave = nil
        let snapshot = library
        libraryWriteQueue.async { [self] in writeLibrary(snapshot) }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) { try? data.write(to: settingsURL, options: .atomic) }
        UserDefaults.standard.set(settings.language.rawValue, forKey: "petal.language")
    }

    // MARK: - importaciÃ³n

    @Published private(set) var isImporting = false
    func importURLs(_ urls: [URL], completion: @escaping (ImportSummary) -> Void) {
        guard !isImporting else { return }
        isImporting = true
        let existingHashes = Set(library.songs.map { $0.fileHash })
        // Keep folder permissions alive until all child files have been copied.
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        DispatchQueue.global(qos: .userInitiated).async {
            let (songs, summary) = self.prepareImport(urls, existingHashes: existingHashes)
            scoped.forEach { $0.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                if !songs.isEmpty { self.library.songs.append(contentsOf: songs); self.save() }
                self.isImporting = false
                completion(summary)
            }
        }
    }

    private func prepareImport(_ urls: [URL], existingHashes: Set<String>) -> ([Song], ImportSummary) {
        var summary = ImportSummary()
        let files = urls.flatMap { collectFiles($0) }
        var seen = existingHashes
        var importedSongs: [Song] = []

        for source in files {
            let ext = source.pathExtension.lowercased()
            guard allowed.contains(ext) else { continue }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            guard let hash = fileHash(source) else { continue }
            if seen.contains(hash) {
                summary.duplicates += 1
                continue
            }
            let fileName = UUID().uuidString + "." + ext
            let destination = musicDirectory.appendingPathComponent(fileName)
            do {
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                summary.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            let meta = MetadataReader.extract(url: destination)
            let folder = source.lastPathComponent.contains("/") ? source.deletingLastPathComponent().lastPathComponent : L("import")
            let song = Song(
                id: UUID().uuidString,
                title: meta.title.isEmpty ? source.deletingPathExtension().lastPathComponent : meta.title,
                artist: meta.artist,
                album: meta.album,
                genre: meta.genre,
                year: meta.year,
                track: meta.track,
                artworkData: meta.artwork,
                fileName: fileName,
                folder: folder,
                duration: meta.duration,
                dateAdded: Date().timeIntervalSince1970,
                originalName: source.lastPathComponent,
                fileHash: hash,
                extraMetadata: meta.extra
            )
            importedSongs.append(song)
            seen.insert(hash)
            summary.imported += 1
        }
        return (importedSongs, summary)
    }

    private func collectFiles(_ url: URL) -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [url] }
        if !isDirectory.boolValue { return [url] }
        var result: [URL] = []
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isDirectory != true else { continue }
            if allowed.contains(child.pathExtension.lowercased()) { result.append(child) }
        }
        return result
    }

    private func fileHash(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return nil }
        let handle = try? FileHandle(forReadingFrom: url)
        let sample = handle?.readData(ofLength: 1_048_576) ?? Data()
        try? handle?.close()
        var combined = sample
        combined.append(contentsOf: String(size).utf8)
        return SHA256.hash(data: combined).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - canciones

    func song(withID id: String) -> Song? {
        if songIndex == nil { songIndex = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        return songIndex?[id]
    }

    func sortedSongs(_ songs: [Song]? = nil) -> [Song] {
        if songs == nil, let cached = sortedCache,
           cached.0 == settings.sortMode, cached.1 == settings.sortDirection {
            return cached.2
        }
        let input = songs ?? library.songs
        if songs != nil {
            let ids = input.map(\.id)
            if let cached = sortedSubsetCache, cached.ids == ids,
               cached.mode == settings.sortMode, cached.direction == settings.sortDirection {
                return cached.songs
            }
            let result = SongSorter.sorted(input, by: settings.sortMode, direction: settings.sortDirection)
            sortedSubsetCache = (ids, settings.sortMode, settings.sortDirection, result)
            return result
        }
        let result = SongSorter.sorted(input, by: settings.sortMode, direction: settings.sortDirection)
        sortedCache = (settings.sortMode, settings.sortDirection, result)
        return result
    }

    func update(song: Song) throws {
        guard let index = library.songs.firstIndex(where: { $0.id == song.id }) else {
            throw LibraryStoreError.songNotFound(song.id)
        }
        var updatedSong = song
        updatedSong.dateModified = Date().timeIntervalSince1970
        if updatedSong.fileName.lowercased().hasSuffix(".mp3") {
            try ID3TagWriter.write(url: updatedSong.fileURL(musicDirectory), song: updatedSong)
        }
        library.songs[index] = updatedSong
        save()
        objectWillChange.send()
    }

    func delete(song: Song) {
        library.songs.removeAll { $0.id == song.id }
        library.favoriteIDs.removeAll { $0 == song.id }
        let now = Date().timeIntervalSince1970
        for i in library.playlists.indices {
            let count = library.playlists[i].songIDs.count
            library.playlists[i].songIDs.removeAll { $0 == song.id }
            if library.playlists[i].songIDs.count != count {
                library.playlists[i].dateModified = now
            }
        }
        try? FileManager.default.removeItem(at: song.fileURL(musicDirectory))
        save()
        objectWillChange.send()
    }

    func toggleFavorite(_ songID: String) {
        // Publish the new state once, immediately; song caches remain valid.
        var ids = library.favoriteIDs
        if ids.contains(songID) {
            ids.removeAll { $0 == songID }
        } else {
            ids.append(songID)
        }
        updatingReferencesOnly = true
        library.favoriteIDs = ids
        updatingReferencesOnly = false
        scheduleFavoriteSave()
    }

    func isFavorite(_ songID: String) -> Bool { library.favoriteIDs.contains(songID) }

    // MARK: - playlists

    // All reference changes publish once, retain song caches and use the same
    // serialized, coalesced persistence as favorites.
    private func updatePlaylists(_ playlists: [Playlist]) {
        let existing = Dictionary(library.playlists.map { ($0.id, $0) },
                                  uniquingKeysWith: { first, _ in first })
        var updated = playlists
        let now = Date().timeIntervalSince1970
        for index in updated.indices {
            guard let previous = existing[updated[index].id] else { continue }
            if previous.name != updated[index].name ||
                previous.artworkData != updated[index].artworkData ||
                previous.songIDs != updated[index].songIDs ||
                previous.sortMode != updated[index].sortMode ||
                previous.sortDirection != updated[index].sortDirection {
                updated[index].dateModified = now
            }
        }
        playlistSongCache.removeAll()
        updatingReferencesOnly = true
        library.playlists = updated
        updatingReferencesOnly = false
        scheduleFavoriteSave()
    }

    func createPlaylist(name: String, artwork: Data? = nil, songIDs: [String] = []) -> Playlist {
        var playlist = Playlist(id: UUID().uuidString, name: name, artworkData: artwork,
                                songIDs: [], dateCreated: Date().timeIntervalSince1970)
        playlist.appendUniqueSongIDs(songIDs, validIDs: Set(library.songs.map(\.id)))
        var lists = library.playlists
        lists.append(playlist)
        updatePlaylists(lists)
        return playlist
    }

    func renamePlaylist(id: String, name: String, artwork: Data? = nil) {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        var lists = library.playlists
        lists[index].name = name
        if let artwork { lists[index].artworkData = artwork }
        updatePlaylists(lists)
    }

    func setPlaylistArtwork(id: String, artwork: Data?) {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        var lists = library.playlists
        lists[index].artworkData = artwork
        updatePlaylists(lists)
    }

    func deletePlaylist(id: String) {
        updatePlaylists(library.playlists.filter { $0.id != id })
    }

    func setPlaylistSort(id: String, mode: SortMode, direction: SortDirection) {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        var lists = library.playlists
        lists[index].sortMode = mode
        lists[index].sortDirection = direction
        updatePlaylists(lists)
    }

    @discardableResult
    func add(songIDs: [String], toPlaylist id: String) -> Int {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return 0 }
        var lists = library.playlists
        let count = lists[index].appendUniqueSongIDs(songIDs, validIDs: Set(library.songs.map(\.id)))
        if count > 0 { updatePlaylists(lists) }
        return count
    }

    func remove(songID: String, fromPlaylist id: String) {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        var lists = library.playlists
        lists[index].songIDs.removeAll { $0 == songID }
        updatePlaylists(lists)
    }

    func moveSong(inPlaylist id: String, from: IndexSet, to: Int) {
        guard let index = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        var lists = library.playlists
        guard lists[index].sortMode == .manual else { return }
        lists[index].songIDs.move(fromOffsets: from, toOffset: to)
        updatePlaylists(lists)
    }

    func songs(in playlist: Playlist) -> [Song] {
        if let cached = playlistSongCache[playlist.id],
           cached.0 == playlist.sortMode, cached.1 == playlist.sortDirection {
            return cached.2
        }
        let songs = playlist.songIDs.compactMap { song(withID: $0) }
        let sorted = SongSorter.sorted(songs, by: playlist.sortMode, direction: playlist.sortDirection)
        playlistSongCache[playlist.id] = (playlist.sortMode, playlist.sortDirection, sorted)
        return sorted
    }

    func sortedPlaylists() -> [Playlist] {
        let playlists = library.playlists
        let sorted = playlists.sorted { left, right in
            let result: ComparisonResult
            switch settings.playlistSortMode {
            case .dateCreated:
                result = compare(left.dateCreated, right.dateCreated)
            case .dateModified:
                result = compare(left.dateModified, right.dateModified)
            case .name:
                result = left.name.localizedStandardCompare(right.name)
            }
            if result == .orderedSame {
                return left.id.localizedStandardCompare(right.id) == .orderedAscending
            }
            return settings.playlistSortDirection == .ascending
                ? result == .orderedAscending
                : result == .orderedDescending
        }
        return sorted
    }

    func albumGroups() -> [AlbumGroup] {
        if let albumGroupsCache { return albumGroupsCache }
        let groups = AlbumOrganizer.groups(from: library.songs)
        albumGroupsCache = groups
        return groups
    }

    // MARK: - ajustes y respaldo

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        body(&settings)
        sortedCache = nil
        sortedSubsetCache = nil
        albumGroupsCache = nil
        saveSettings()
    }

    private func compare<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
        if left < right { return .orderedAscending }
        if left > right { return .orderedDescending }
        return .orderedSame
    }

    @discardableResult
    func createBackup() -> URL? { ZIPService.create(library: library, settings: settings, songs: library.songs,
                                                    musicDirectory: musicDirectory, backupsDirectory: backupsDirectory)?.url }

    func restoreBackup(at url: URL) {
        let result = ZIPService.restore(url: url, musicDirectory: musicDirectory)
        if let restoredLibrary = result.library { library = restoredLibrary }
        if let restoredSettings = result.settings { settings = restoredSettings }
        save()
    }
}
