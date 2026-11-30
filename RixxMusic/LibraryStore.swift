import Foundation
import CryptoKit
import AVFoundation
import SwiftUI

struct ImportSummary {
    var imported = 0
    var duplicates = 0
    var failures: [String] = []
}

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var library: LibraryData
    @Published var settings: AppSettings
    @Published private(set) var index = LibraryIndex()
    @Published private(set) var isImporting = false
    @Published private(set) var importProgress: String = ""

    let documentsDirectory: URL
    let musicDirectory: URL
    let backupsDirectory: URL
    let artworkStore: ArtworkStore

    private let libraryURL: URL
    private let settingsURL: URL
    private let allowed = Set(["mp3", "m4a", "aac", "flac", "wav"])
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let ioQueue = DispatchQueue(label: "com.wiwyxuper.rixxmusic.library", qos: .utility)
    private var saveWork: DispatchWorkItem?
    private var favoriteSet: Set<String> = []

    init(documentsDirectory docs: URL? = nil) {
        let resolved = docs ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        documentsDirectory = resolved
        musicDirectory = resolved.appendingPathComponent("Music", isDirectory: true)
        backupsDirectory = resolved.appendingPathComponent("Backups", isDirectory: true)
        libraryURL = resolved.appendingPathComponent("library.json")
        settingsURL = resolved.appendingPathComponent("settings.json")
        artworkStore = ArtworkStore(documentsDirectory: resolved)
        try? FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)

        encoder.outputFormatting = [.sortedKeys]
        if let data = try? Data(contentsOf: libraryURL), let value = try? decoder.decode(LibraryData.self, from: data) {
            library = value
        } else { library = LibraryData() }
        if let data = try? Data(contentsOf: settingsURL), let value = try? decoder.decode(AppSettings.self, from: data) {
            settings = value
        } else { settings = AppSettings() }
        favoriteSet = Set(library.favoriteIDs)
        migrateArtworkIfNeeded()
        rebuildIndex()
        UserDefaults.standard.set(settings.language.rawValue, forKey: "petal.language")
    }

    // MARK: - persistence

    func save() { save(debounced: true) }

    func saveNow() { save(debounced: false) }

    private func save(debounced: Bool) {
        saveWork?.cancel()
        let libSnapshot = library
        let setSnapshot = settings
        let libURL = libraryURL
        let setURL = settingsURL
        let enc = encoder
        let work = DispatchWorkItem {
            if let data = try? enc.encode(libSnapshot) { try? data.write(to: libURL, options: .atomic) }
            if let data = try? enc.encode(setSnapshot) { try? data.write(to: setURL, options: .atomic) }
        }
        saveWork = work
        if debounced {
            ioQueue.asyncAfter(deadline: .now() + 0.35, execute: work)
        } else {
            ioQueue.async(execute: work)
        }
        UserDefaults.standard.set(settings.language.rawValue, forKey: "petal.language")
    }

    private func migrateArtworkIfNeeded() {
        var changed = false
        for i in library.songs.indices {
            var song = library.songs[i]
            if song.artworkKey == nil, let data = song.artworkData {
                song.artworkKey = artworkStore.store(data: data, for: song.id)
                song.artworkData = nil
                library.songs[i] = song
                changed = true
            } else if song.artworkData != nil {
                song.artworkData = nil
                library.songs[i] = song
                changed = true
            }
            if song.extraMetadata == nil {
                let url = song.fileURL(musicDirectory)
                if FileManager.default.fileExists(atPath: url.path) {
                    let meta = MetadataReader.extract(url: url)
                    if song.title.isEmpty || song.title == song.originalName { song.title = meta.title.isEmpty ? (song.originalName as NSString).deletingPathExtension : meta.title }
                    if song.artist.isEmpty || ["artista desconocido", "unknown artist"].contains(song.artist.lowercased()) { song.artist = meta.artist }
                    if song.album.isEmpty { song.album = meta.album }
                    if song.genre.isEmpty { song.genre = meta.genre }
                    if song.year.isEmpty { song.year = meta.year }
                    if song.track == 0 { song.track = meta.track }
                    if song.duration <= 0 { song.duration = meta.duration }
                    if song.artworkKey == nil, let art = meta.artwork { song.artworkKey = artworkStore.store(data: art, for: song.id) }
                    song.extraMetadata = meta.extra
                    library.songs[i] = song
                    changed = true
                }
            }
        }
        for i in library.playlists.indices {
            var pl = library.playlists[i]
            if pl.artworkKey == nil, let data = pl.artworkData {
                pl.artworkKey = artworkStore.store(data: data, for: "playlist-\(pl.id)")
                pl.artworkData = nil
                library.playlists[i] = pl
                changed = true
            } else if pl.artworkData != nil {
                pl.artworkData = nil
                library.playlists[i] = pl
                changed = true
            }
        }
        if changed { save(debounced: false) }
    }

    private func rebuildIndex() {
        index = LibraryIndex.build(from: library.songs, sortMode: settings.sortMode)
        favoriteSet = Set(library.favoriteIDs)
    }

    private func publishLibraryChange(rebuild: Bool = true) {
        if rebuild { rebuildIndex() }
        save()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    // MARK: - importación

    func importURLs(_ urls: [URL], completion: ((ImportSummary) -> Void)? = nil) {
        isImporting = true
        importProgress = L("import_music")
        let existingHashes = Set(library.songs.map { $0.fileHash })
        ioQueue.async {
            var summary = ImportSummary()
            var seen = existingHashes
            let files = urls.flatMap { self.collectFiles($0) }
            var newSongs: [Song] = []
            for (idx, source) in files.enumerated() {
                let ext = source.pathExtension.lowercased()
                guard self.allowed.contains(ext) else { continue }
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                guard let hash = self.fileHash(source) else { continue }
                if seen.contains(hash) { summary.duplicates += 1; continue }
                let fileName = UUID().uuidString + "." + ext
                let destination = self.musicDirectory.appendingPathComponent(fileName)
                do { try FileManager.default.copyItem(at: source, to: destination) }
                catch {
                    summary.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
                    continue
                }
                let meta = MetadataReader.extract(url: destination)
                let folder = source.deletingLastPathComponent().lastPathComponent
                let songID = UUID().uuidString
                let artworkKey = meta.artwork.flatMap { self.artworkStore.store(data: $0, for: songID) }
                let song = Song(
                    id: songID,
                    title: meta.title.isEmpty ? source.deletingPathExtension().lastPathComponent : meta.title,
                    artist: meta.artist, album: meta.album, genre: meta.genre, year: meta.year, track: meta.track,
                    artworkKey: artworkKey, fileName: fileName, folder: folder, duration: meta.duration,
                    dateAdded: Date().timeIntervalSince1970, originalName: source.lastPathComponent,
                    fileHash: hash, extraMetadata: meta.extra
                )
                newSongs.append(song)
                seen.insert(hash)
                summary.imported += 1
                if idx % 20 == 0 {
                    let progress = "\(idx + 1)/\(files.count)"
                    DispatchQueue.main.async { self.importProgress = progress }
                }
            }
            DispatchQueue.main.async {
                if !newSongs.isEmpty {
                    self.library.songs.append(contentsOf: newSongs)
                    self.publishLibraryChange()
                }
                self.isImporting = false
                self.importProgress = ""
                completion?(summary)
            }
        }
    }

    /// Sync wrapper used by existing call sites.
    @discardableResult
    func importURLsSync(_ urls: [URL]) -> ImportSummary {
        var summary = ImportSummary()
        let files = urls.flatMap { collectFiles($0) }
        var seen = Set(library.songs.map { $0.fileHash })
        var newSongs: [Song] = []
        for source in files {
            let ext = source.pathExtension.lowercased()
            guard allowed.contains(ext) else { continue }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            guard let hash = fileHash(source) else { continue }
            if seen.contains(hash) { summary.duplicates += 1; continue }
            let fileName = UUID().uuidString + "." + ext
            let destination = musicDirectory.appendingPathComponent(fileName)
            do { try FileManager.default.copyItem(at: source, to: destination) }
            catch { summary.failures.append("\(source.lastPathComponent): \(error.localizedDescription)"); continue }
            let meta = MetadataReader.extract(url: destination)
            let folder = source.deletingLastPathComponent().lastPathComponent
            let songID = UUID().uuidString
            let artworkKey = meta.artwork.flatMap { artworkStore.store(data: $0, for: songID) }
            let song = Song(id: songID, title: meta.title.isEmpty ? source.deletingPathExtension().lastPathComponent : meta.title,
                            artist: meta.artist, album: meta.album, genre: meta.genre, year: meta.year, track: meta.track,
                            artworkKey: artworkKey, fileName: fileName, folder: folder, duration: meta.duration,
                            dateAdded: Date().timeIntervalSince1970, originalName: source.lastPathComponent,
                            fileHash: hash, extraMetadata: meta.extra)
            newSongs.append(song); seen.insert(hash); summary.imported += 1
        }
        if !newSongs.isEmpty { library.songs.append(contentsOf: newSongs); publishLibraryChange() }
        return summary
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
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize else { return nil }
        let handle = try? FileHandle(forReadingFrom: url)
        let sample = handle?.readData(ofLength: 1_048_576) ?? Data()
        try? handle?.close()
        var combined = sample
        combined.append(contentsOf: String(size).utf8)
        return SHA256.hash(data: combined).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - canciones

    func song(withID id: String) -> Song? { index.songsByID[id] }

    func sortedSongs(_ songs: [Song]? = nil) -> [Song] {
        LibraryIndex.sorted(songs ?? library.songs, by: settings.sortMode)
    }

    func update(song: Song, artworkData: Data? = nil) {
        guard let i = library.songs.firstIndex(where: { $0.id == song.id }) else { return }
        var updated = song
        if let artworkData {
            updated.artworkKey = artworkStore.store(data: artworkData, for: song.id)
        }
        updated.artworkData = nil
        library.songs[i] = updated
        index.songsByID[updated.id] = updated
        // Update ID3 off main, but with already-known artwork.
        let art = artworkData ?? artworkStore.loadData(for: updated.artworkKey)
        let fileURL = updated.fileURL(musicDirectory)
        if updated.fileName.lowercased().hasSuffix(".mp3") {
            ioQueue.async { _ = ID3TagWriter.write(url: fileURL, song: updated, artworkData: art) }
        }
        publishLibraryChange(rebuild: true)
    }

    func delete(song: Song) {
        library.songs.removeAll { $0.id == song.id }
        library.favoriteIDs.removeAll { $0 == song.id }
        for i in library.playlists.indices { library.playlists[i].songIDs.removeAll { $0 == song.id } }
        try? FileManager.default.removeItem(at: song.fileURL(musicDirectory))
        artworkStore.remove(key: song.artworkKey)
        publishLibraryChange()
    }

    func toggleFavorite(_ songID: String) {
        if favoriteSet.contains(songID) {
            favoriteSet.remove(songID)
            library.favoriteIDs.removeAll { $0 == songID }
        } else {
            favoriteSet.insert(songID)
            library.favoriteIDs.append(songID)
        }
        save()
        // Favorites are lightweight; avoid full index rebuild.
        objectWillChange.send()
    }

    func isFavorite(_ songID: String) -> Bool { favoriteSet.contains(songID) }

    // MARK: - playlists

    func createPlaylist(name: String, artwork: Data? = nil, songIDs: [String] = []) -> Playlist {
        let id = UUID().uuidString
        let artKey = artwork.flatMap { artworkStore.store(data: $0, for: "playlist-\(id)") }
        let playlist = Playlist(id: id, name: name, artworkKey: artKey, songIDs: songIDs, dateCreated: Date().timeIntervalSince1970)
        library.playlists.append(playlist)
        publishLibraryChange(rebuild: false)
        return playlist
    }

    func renamePlaylist(id: String, name: String, artwork: Data? = nil) {
        guard let i = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        library.playlists[i].name = name
        if let artwork { library.playlists[i].artworkKey = artworkStore.store(data: artwork, for: "playlist-\(id)") }
        publishLibraryChange(rebuild: false)
    }

    func deletePlaylist(id: String) {
        if let pl = library.playlists.first(where: { $0.id == id }) { artworkStore.remove(key: pl.artworkKey) }
        library.playlists.removeAll { $0.id == id }
        publishLibraryChange(rebuild: false)
    }

    func add(songIDs: [String], toPlaylist id: String) {
        guard let i = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        let existing = Set(library.playlists[i].songIDs)
        for songID in songIDs where !existing.contains(songID) { library.playlists[i].songIDs.append(songID) }
        publishLibraryChange(rebuild: false)
    }

    func remove(songID: String, fromPlaylist id: String) {
        guard let i = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        library.playlists[i].songIDs.removeAll { $0 == songID }
        publishLibraryChange(rebuild: false)
    }

    func moveSong(inPlaylist id: String, from: IndexSet, to: Int) {
        guard let i = library.playlists.firstIndex(where: { $0.id == id }) else { return }
        library.playlists[i].songIDs.move(fromOffsets: from, toOffset: to)
        publishLibraryChange(rebuild: false)
    }

    func songs(in playlist: Playlist) -> [Song] {
        playlist.songIDs.compactMap { song(withID: $0) }
    }

    // MARK: - ajustes y respaldo

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        let oldSort = settings.sortMode
        body(&settings)
        if settings.sortMode != oldSort { rebuildIndex() }
        save()
    }

    @discardableResult
    func createBackup() -> URL? {
        save(debounced: false)
        return ZIPService.create(library: library, settings: settings, songs: library.songs,
                                 musicDirectory: musicDirectory, backupsDirectory: backupsDirectory,
                                 artworkDirectory: artworkStore.directory)?.url
    }

    func restoreBackup(at url: URL) {
        let result = ZIPService.restore(url: url, musicDirectory: musicDirectory, artworkDirectory: artworkStore.directory)
        if let restoredLibrary = result.library { library = restoredLibrary }
        if let restoredSettings = result.settings { settings = restoredSettings }
        migrateArtworkIfNeeded()
        rebuildIndex()
        save(debounced: false)
    }
}
