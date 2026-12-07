import Foundation
import CryptoKit
import AVFoundation
import SwiftUI
import UIKit

struct ImportSummary {
    var imported = 0
    var duplicates = 0
    var replaced = 0
    var failures: [String] = []
    var songIDs: [String] = []
}

struct MetadataUpdateResult {
    let tags: MP3Tags.Tags?
    let sourceWriteError: Error?
    let updatedExternalOriginal: Bool
}

private struct SourceAccessStore: Codable {
    var bookmarks: [String: Data]
    var externalSongIDs: Set<String>
}

enum LibraryStoreError: LocalizedError {
    case songNotFound(String)
    case sourceBookmarkMissing(String)
    case sourcePermissionDenied(String)
    case sourceBookmarkInvalid(String)
    case sourceFileMismatch
    case sourceFileUnreadable(String)
    case sourceBookmarkCreationFailed(String)
    case sourceBookmarkPersistenceFailed(String)
    case sourceWriteCoordinationFailed(String)

    var errorDescription: String? {
        switch self {
        case .songNotFound(let id):
            return "\(L("metadata_song_not_found")) \(id)"
        case .sourceBookmarkMissing(let name):
            return "\(L("metadata_original_access_missing")) \(name)"
        case .sourcePermissionDenied(let name):
            return "\(L("metadata_original_permission_denied")) \(name)"
        case .sourceBookmarkInvalid(let name):
            return "\(L("metadata_original_unavailable")) \(name)"
        case .sourceFileMismatch:
            return L("metadata_original_mismatch")
        case .sourceFileUnreadable(let name):
            return "\(L("metadata_relink_read_failed")) \(name)"
        case .sourceBookmarkCreationFailed(let reason):
            return "\(L("metadata_bookmark_creation_failed")) \(reason)"
        case .sourceBookmarkPersistenceFailed(let reason):
            return "\(L("metadata_bookmark_persistence_failed")) \(reason)"
        case .sourceWriteCoordinationFailed(let reason):
            return "\(L("metadata_source_write_failed")) \(reason)"
        }
    }
}

struct AlbumRelatedContent {
    var moreAlbums: [AlbumGroup] = []
    var appearingAlbums: [AlbumGroup] = []
    var featuredSongs: [Song] = []
    var moreSongs: [Song] = []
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
                    relatedContentCache = nil
                }
        }
    }
    @Published var settings: AppSettings

    let documentsDirectory: URL
    let musicDirectory: URL
    let backupsDirectory: URL

    private let libraryURL: URL
    private let settingsURL: URL
    private let sourceBookmarksURL: URL
    private var sourceBookmarks: [String: Data] = [:]
    private var externalSourceSongIDs: Set<String> = []
    private let allowed = ["mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "caf"]
    private var sortedCache: (SortMode, SortDirection, [Song])?
    private var sortedSubsetCache: (ids: [String], mode: SortMode, direction: SortDirection, songs: [Song])?
    private var playlistSongCache: [String: (SortMode, SortDirection, [Song])] = [:]
    private var songIndex: [String: Song]?
    private var albumGroupsCache: [AlbumGroup]?
    private var relatedContentCache: (albumID: String, mode: SortMode, direction: SortDirection, content: AlbumRelatedContent)?
    private var updatingReferencesOnly = false
    private let libraryWriteQueue = DispatchQueue(label: "com.rixxmusic.library.persistence", qos: .utility)
    private let settingsWriteQueue = DispatchQueue(label: "com.rixxmusic.settings.persistence", qos: .utility)
    private var pendingFavoriteSave: DispatchWorkItem?
    private var pendingSettingsSave: DispatchWorkItem?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        documentsDirectory = docs
        musicDirectory = docs.appendingPathComponent("Music", isDirectory: true)
        backupsDirectory = docs.appendingPathComponent("Backups", isDirectory: true)
        libraryURL = docs.appendingPathComponent("library.json")
        settingsURL = docs.appendingPathComponent("settings.json")
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        sourceBookmarksURL = applicationSupport.appendingPathComponent("mp3-source-bookmarks.json")
        try? FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: applicationSupport, withIntermediateDirectories: true)

        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if FileManager.default.fileExists(atPath: sourceBookmarksURL.path) {
            do {
                let data = try Data(contentsOf: sourceBookmarksURL)
                if let access = try? decoder.decode(SourceAccessStore.self, from: data) {
                    sourceBookmarks = access.bookmarks
                    externalSourceSongIDs = access.externalSongIDs
                } else {
                    sourceBookmarks = try decoder.decode([String: Data].self, from: data)
                    externalSourceSongIDs = Set(sourceBookmarks.keys)
                }
            } catch {
                NSLog("Unable to load MP3 source access: %@", error.localizedDescription)
            }
        }
        if let data = try? Data(contentsOf: libraryURL), let value = try? decoder.decode(LibraryData.self, from: data) {
            library = value
        } else { library = LibraryData() }
        if let data = try? Data(contentsOf: settingsURL), let value = try? decoder.decode(AppSettings.self, from: data) {
            settings = value
        } else { settings = AppSettings() }
        UserDefaults.standard.set(settings.language.rawValue, forKey: "petal.language")
        UserDefaults.standard.set(settings.accentColorID, forKey: "petal.accentColorID")
        repairImportedMetadata()
        migrateVerifiedCopies()
    }


    private func migrateVerifiedCopies() {
        // Only discard an old copy if the original is accessible and byte-identical.
        var changed = false
        for i in library.songs.indices {
            var song = library.songs[i]
            let local = song.fileURL(musicDirectory)
            guard FileManager.default.fileExists(atPath: local.path),
                  let bookmark = sourceBookmarks[song.id] ?? song.sourceBookmarkData else { continue }
            var stale = false
            guard let source = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
                  source.startAccessingSecurityScopedResource() else { continue }
            defer { source.stopAccessingSecurityScopedResource() }
            guard source.standardizedFileURL.resolvingSymlinksInPath() != local.standardizedFileURL.resolvingSymlinksInPath(),
                  let originalHash = fileHash(source), let localHash = fileHash(local),
                  originalHash == localHash else { continue }
            song.sourceBookmarkData = bookmark
            song.fileHash = originalHash
            library.songs[i] = song
            // Persist the playable reference before removing any audio.
            guard let data = try? encoder.encode(library),
                  (try? data.write(to: libraryURL, options: .atomic)) != nil else { continue }
            do { try FileManager.default.removeItem(at: local); changed = true }
            catch { NSLog("Unable to remove verified internal copy: %@", error.localizedDescription) }
        }
        if changed { save() }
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
        libraryWriteQueue.async { [self] in writeLibrary(snapshot) }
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
        let snapshot = settings
        let settingsURL = settingsURL
        let language = snapshot.language.rawValue
        let accent = snapshot.accentColorID
        UserDefaults.standard.set(language, forKey: "petal.language")
        UserDefaults.standard.set(accent, forKey: "petal.accentColorID")
        pendingSettingsSave?.cancel()
        let work = DispatchWorkItem { [encoder] in
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: settingsURL, options: .atomic)
            }
        }
        pendingSettingsSave = work
        settingsWriteQueue.async(execute: work)
    }

    // MARK: - importaciÃ³n

    @Published private(set) var isImporting = false
    @Published private(set) var importTotal = 0
    @Published private(set) var importProcessed = 0
    @Published private(set) var importReplaced = 0
    @Published private(set) var importAdded = 0
    @Published private(set) var importReplacing = false
    @Published private(set) var importPreparing = true
    func importURLs(_ urls: [URL], completion: @escaping (ImportSummary) -> Void) {
        guard !isImporting else { return }
        importTotal = urls.count
        importProcessed = 0
        importReplaced = 0
        importAdded = 0
        importReplacing = false
        importPreparing = true
        isImporting = true
        let existingSongs = library.songs
        let existingHashes = Set(existingSongs.map { $0.fileHash })
        // Keep folder permissions alive until all child files have been copied.
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        DispatchQueue.global(qos: .userInitiated).async {
            var summary = ImportSummary()
            let names = Set(existingSongs.map { $0.originalName.lowercased() })
            for url in urls {
                autoreleasepool {
                    if names.contains(url.lastPathComponent.lowercased()) || self.fileHash(url).map({ existingHashes.contains($0) }) == true {
                        summary.duplicates += 1
                    }
                }
            }
            var choice = 0
            if summary.duplicates > 0 {
                let gate = DispatchSemaphore(value: 0)
                let count = summary.duplicates
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    let alert = UIAlertController(title: "Canciones duplicadas", message: "\(count) coincidencias. ¿Reemplazar las canciones existentes?", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "Reemplazar todas", style: .default) { _ in choice = 1; gate.signal() })
                    alert.addAction(UIAlertAction(title: "Omitir duplicadas", style: .default) { _ in gate.signal() })
                    alert.addAction(UIAlertAction(title: "Cancelar importación", style: .cancel) { _ in choice = 2; gate.signal() })
                    guard var presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else { gate.signal(); return }
                    while let next = presenter.presentedViewController { presenter = next }
                    presenter.present(alert, animated: true)
                }
                gate.wait()
            }
            summary = ImportSummary()
            if choice != 2 {
                DispatchQueue.main.sync {
                    self.importReplacing = choice == 1
                    self.importPreparing = false
                }
                var offset = 0
                while offset < urls.count {
                    let end = min(offset + 20, urls.count)
                    let batch = Array(urls[offset..<end])
                    let current = DispatchQueue.main.sync { self.library.songs }
                    autoreleasepool {
                        let (songs, bookmarks, externalIDs, result) = self.prepareImport(batch, existingSongs: current, existingHashes: Set(current.map { $0.fileHash }), replacing: choice == 1)
                        summary.imported += result.imported
                        summary.replaced += result.replaced
                        summary.duplicates += result.duplicates
                        summary.failures.append(contentsOf: result.failures)
                        summary.songIDs.append(contentsOf: result.songIDs)
                        DispatchQueue.main.sync {
                            var updated = self.library.songs
                            var indices = Dictionary(updated.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
                            var oldFiles: [URL] = []
                            for song in songs {
                                if let index = indices[song.id] {
                                    oldFiles.append(updated[index].fileURL(self.musicDirectory))
                                    updated[index] = song
                                    self.sourceBookmarks.removeValue(forKey: song.id)
                                    self.externalSourceSongIDs.remove(song.id)
                                } else {
                                    indices[song.id] = updated.count
                                    updated.append(song)
                                }
                            }
                            self.library.songs = updated
                            self.sourceBookmarks.merge(bookmarks, uniquingKeysWith: { _, new in new })
                            self.externalSourceSongIDs.formUnion(externalIDs)
                            do { try self.persistSourceAccess() } catch { summary.failures.append(error.localizedDescription) }
                            self.save()
                            self.libraryWriteQueue.sync {}
                            for url in oldFiles { try? FileManager.default.removeItem(at: url) }
                            self.importProcessed = end
                            self.importReplaced = summary.replaced
                            self.importAdded = summary.imported
                        }
                    }
                    offset = end
                }
            }
            scoped.forEach { $0.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                self.isImporting = false
                completion(summary)
            }
        }
    }

    private func prepareImport(
        _ urls: [URL],
        existingSongs: [Song],
        existingHashes: Set<String>, replacing: Bool
    ) -> ([Song], [String: Data], Set<String>, ImportSummary) {
        var summary = ImportSummary()
        let files = urls.flatMap { collectFiles($0) }
        var seen = existingHashes
        var importedSongs: [Song] = []
        var bookmarks: [String: Data] = [:]
        var externalSourceIDs = Set<String>()
        var songIDsByHash = Dictionary(existingSongs.map { ($0.fileHash, $0.id) },
                                       uniquingKeysWith: { first, _ in first })
        var includedSongIDs = Set<String>()
        func key(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).trimmingCharacters(in: .whitespacesAndNewlines) }
        let byHash = Dictionary(existingSongs.map { ($0.fileHash, $0) }, uniquingKeysWith: { first, _ in first })
        let byName = Dictionary(grouping: existingSongs, by: { key($0.originalName) })
        let byTags = Dictionary(grouping: existingSongs, by: { key($0.title) + "|" + key($0.artist) + "|" + key($0.album) })
        var replacedIDs = Set<String>()

        for source in files {
            let ext = source.pathExtension.lowercased()
            guard allowed.contains(ext) else { continue }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            guard let hash = fileHash(source) else {
                summary.failures.append(
                    "\(source.lastPathComponent): \(L("metadata_import_access_failed"))"
                )
                continue
            }
            let incoming = MetadataReader.extract(url: source)
            let tags = byTags[key(incoming.title) + "|" + key(incoming.artist) + "|" + key(incoming.album)] ?? []
            let names = byName[key(source.lastPathComponent)] ?? []
            let existing = byHash[hash] ?? (tags.count == 1 && !incoming.title.isEmpty && !incoming.artist.isEmpty ? tags.first : nil) ?? (names.count == 1 ? names.first : nil)
            if (existing != nil || seen.contains(hash)) && (!replacing || existing == nil || replacedIDs.contains(existing!.id)) {
                summary.duplicates += 1
                if let songID = existing?.id ?? songIDsByHash[hash], includedSongIDs.insert(songID).inserted {
                    summary.songIDs.append(songID)
                }
                if ext == "mp3", let existingSong = existingSongs.first(where: { $0.fileHash == hash }) {
                    externalSourceIDs.insert(existingSong.id)
                    do {
                        bookmarks[existingSong.id] = try source.bookmarkData(
                            options: [],
                            includingResourceValuesForKeys: nil,
                            relativeTo: nil
                        )
                    } catch {
                        summary.failures.append(
                            "\(source.lastPathComponent): \(L("metadata_bookmark_creation_failed")) \(error.localizedDescription)"
                        )
                    }
                }
                continue
            }
            let songID = existing?.id ?? UUID().uuidString
            let bookmark: Data
            do {
                bookmark = try source.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                var stale = false
                let resolved = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
                guard resolved.startAccessingSecurityScopedResource() else {
                    throw LibraryStoreError.sourcePermissionDenied(source.lastPathComponent)
                }
                resolved.stopAccessingSecurityScopedResource()
            } catch {
                summary.failures.append(source.lastPathComponent + ": " + error.localizedDescription)
                continue
            }
            let fileName = UUID().uuidString + "." + ext
            let meta = incoming
            let folder = source.deletingLastPathComponent().lastPathComponent
            let song = Song(
                id: songID,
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
                dateAdded: existing?.dateAdded ?? Date().timeIntervalSince1970,
                originalName: source.lastPathComponent,
                fileHash: hash,
                extraMetadata: meta.extra,
                sourceBookmarkData: bookmark
            )
            importedSongs.append(song)
            songIDsByHash[hash] = songID
            if includedSongIDs.insert(songID).inserted {
                summary.songIDs.append(songID)
            }
            bookmarks[songID] = bookmark
            externalSourceIDs.insert(songID)
            seen.insert(hash)
            if existing != nil { replacedIDs.insert(songID); summary.replaced += 1 } else { summary.imported += 1 }
        }
        return (importedSongs, bookmarks, externalSourceIDs, summary)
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

    func hasOriginalMP3Access(for songID: String) -> Bool {
        externalSourceSongIDs.contains(songID) && sourceBookmarks[songID] != nil
    }

    func attachOriginalMP3(at url: URL, to song: Song) throws {
        guard song.fileName.lowercased().hasSuffix(".mp3"),
              url.pathExtension.lowercased() == "mp3" else {
            throw LibraryStoreError.sourceFileMismatch
        }
        guard library.songs.contains(where: { $0.id == song.id }) else {
            throw LibraryStoreError.songNotFound(song.id)
        }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let selectedHash = fileHash(url) else {
            throw LibraryStoreError.sourceFileUnreadable(url.lastPathComponent)
        }
        guard selectedHash == song.fileHash else {
            throw LibraryStoreError.sourceFileMismatch
        }

        let bookmark: Data
        do {
            bookmark = try url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            throw LibraryStoreError.sourceBookmarkCreationFailed(error.localizedDescription)
        }

        let previousBookmark = sourceBookmarks[song.id]
        let wasExternal = externalSourceSongIDs.contains(song.id)
        sourceBookmarks[song.id] = bookmark
        externalSourceSongIDs.insert(song.id)
        do {
            try persistSourceAccess()
        } catch {
            sourceBookmarks[song.id] = previousBookmark
            if !wasExternal { externalSourceSongIDs.remove(song.id) }
            throw LibraryStoreError.sourceBookmarkPersistenceFailed(error.localizedDescription)
        }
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
    @discardableResult
    func update(song: Song) throws -> MetadataUpdateResult {
        guard let index = library.songs.firstIndex(where: { $0.id == song.id }) else {
            throw LibraryStoreError.songNotFound(song.id)
        }
        var updatedSong = song
        updatedSong.dateModified = Date().timeIntervalSince1970
        var updateResult = MetadataUpdateResult(tags: nil, sourceWriteError: nil, updatedExternalOriginal: false)

        if updatedSong.fileName.lowercased().hasSuffix(".mp3"),
           !FileManager.default.fileExists(atPath: updatedSong.fileURL(musicDirectory).path) {
            guard let bookmark = sourceBookmarks[updatedSong.id] ?? updatedSong.sourceBookmarkData else {
                throw LibraryStoreError.sourceBookmarkMissing(updatedSong.originalName)
            }
            let original = try writeOriginalMP3UsingBookmarkData(bookmark, song: updatedSong)
            updatedSong.fileHash = original.fileHash
            updatedSong.extraMetadata = original.tags.text
            updatedSong.sourceBookmarkData = sourceBookmarks[updatedSong.id] ?? bookmark
            updateResult = MetadataUpdateResult(tags: original.tags, sourceWriteError: nil, updatedExternalOriginal: true)
        } else if updatedSong.fileName.lowercased().hasSuffix(".mp3") {
            let localTags = try ID3TagWriter.write(url: updatedSong.fileURL(musicDirectory), song: updatedSong)
            updatedSong.extraMetadata = localTags.text
            updateResult = MetadataUpdateResult(tags: localTags, sourceWriteError: nil, updatedExternalOriginal: false)

            var originalWriteError: Error?
            var wroteOriginal = false

            if externalSourceSongIDs.contains(updatedSong.id), sourceBookmarks[updatedSong.id] != nil {
                do {
                    let original = try writeOriginalMP3(song: updatedSong)
                    updatedSong.fileHash = original.fileHash
                    updatedSong.extraMetadata = original.tags.text
                    if let currentBookmark = sourceBookmarks[updatedSong.id] {
                        updatedSong.sourceBookmarkData = currentBookmark
                    }
                    updateResult = MetadataUpdateResult(tags: original.tags, sourceWriteError: nil, updatedExternalOriginal: true)
                    wroteOriginal = true
                } catch {
                    originalWriteError = error
                }
            } else if let bookmark = updatedSong.sourceBookmarkData {
                do {
                    let original = try writeOriginalMP3UsingBookmarkData(bookmark, song: updatedSong)
                    updatedSong.fileHash = original.fileHash
                    updatedSong.extraMetadata = original.tags.text
                    updateResult = MetadataUpdateResult(tags: original.tags, sourceWriteError: nil, updatedExternalOriginal: true)
                    wroteOriginal = true
                    let storedBookmark = sourceBookmarks[updatedSong.id] ?? bookmark
                    sourceBookmarks[updatedSong.id] = storedBookmark
                    externalSourceSongIDs.insert(updatedSong.id)
                    updatedSong.sourceBookmarkData = storedBookmark
                    try? persistSourceAccess()
                } catch {
                    originalWriteError = error
                }
            } else {
                originalWriteError = LibraryStoreError.sourceBookmarkMissing(updatedSong.originalName)
            }

            if !wroteOriginal, let originalWriteError {
                updateResult = MetadataUpdateResult(tags: localTags, sourceWriteError: originalWriteError, updatedExternalOriginal: false)
            }

            let verified = MP3Tags.read(updatedSong.fileURL(musicDirectory))
            if let t = verified.text["TIT2"], !t.isEmpty { updatedSong.title = t }
            if let a = verified.text["TPE1"] { updatedSong.artist = a }
            if let al = verified.text["TALB"] { updatedSong.album = al }
            if let g = verified.text["TCON"] { updatedSong.genre = g }
            if let y = verified.text["TDRC"] ?? verified.text["TYER"] { updatedSong.year = y }
            if let tr = verified.text["TRCK"], let n = Int(tr.split(separator: "/").first ?? "") { updatedSong.track = n }
            if let art = verified.artwork { updatedSong.artworkData = art }
            if !verified.text.isEmpty { updatedSong.extraMetadata = verified.text }
        }

        library.songs[index] = updatedSong
        save()
        objectWillChange.send()
        return updateResult
    }

    private func writeOriginalMP3(song: Song) throws -> (tags: MP3Tags.Tags, fileHash: String) {
        guard let bookmark = sourceBookmarks[song.id] else {
            throw LibraryStoreError.sourceBookmarkMissing(song.originalName)
        }
        return try writeOriginalMP3UsingBookmarkData(bookmark, song: song)
    }

    private func writeOriginalMP3UsingBookmarkData(_ bookmark: Data, song: Song) throws -> (tags: MP3Tags.Tags, fileHash: String) {
        var isStale = false
        let sourceURL: URL
        do {
            sourceURL = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        } catch {
            throw LibraryStoreError.sourceBookmarkInvalid(song.originalName)
        }
        guard sourceURL.startAccessingSecurityScopedResource() else {
            throw LibraryStoreError.sourcePermissionDenied(song.originalName)
        }
        defer { sourceURL.stopAccessingSecurityScopedResource() }

        if isStale, externalSourceSongIDs.contains(song.id) {
            let previousBookmark = sourceBookmarks[song.id]
            do {
                sourceBookmarks[song.id] = try sourceURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                try persistSourceAccess()
            } catch {
                sourceBookmarks[song.id] = previousBookmark
                throw LibraryStoreError.sourceBookmarkPersistenceFailed(error.localizedDescription)
            }
        }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var writeResult: Result<(tags: MP3Tags.Tags, fileHash: String), Error>?
        coordinator.coordinate(writingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            writeResult = Result {
                // The bookmark was already hash-verified when imported or relinked.
                // Refresh the hash on every write so repeated edits are never blocked
                // by the hash changing after the first successful save.
                let tags = try ID3TagWriter.write(url: coordinatedURL, song: song, inPlace: true)
                guard let updatedHash = fileHash(coordinatedURL) else {
                    throw LibraryStoreError.sourceWriteCoordinationFailed(L("metadata_source_hash_failed"))
                }
                return (tags, updatedHash)
            }
        }
        if let coordinationError {
            throw LibraryStoreError.sourceWriteCoordinationFailed(coordinationError.localizedDescription)
        }
        guard let writeResult else {
            throw LibraryStoreError.sourceWriteCoordinationFailed(L("metadata_source_write_no_result"))
        }
        return try writeResult.get()
    }

    private func persistSourceAccess() throws {
        let access = SourceAccessStore(bookmarks: sourceBookmarks, externalSongIDs: externalSourceSongIDs)
        let data = try encoder.encode(access)
        try data.write(to: sourceBookmarksURL, options: .atomic)
    }


    // Explicit destructive action from the duplicate review screen only.
    func deleteDuplicateIncludingOriginal(song: Song) throws {
        func failure(_ message: String) -> NSError {
            NSError(domain: "RixxMusic.DuplicateDeletion", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard let current = library.songs.first(where: { $0.id == song.id }),
              let bookmark = sourceBookmarks[current.id] ?? current.sourceBookmarkData else {
            throw failure("No se conserva el acceso a la carpeta original.")
        }
        var stale = false
        let source = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, source.startAccessingSecurityScopedResource() else {
            throw failure("iOS no permite acceder al archivo original. No se eliminó la canción.")
        }
        defer { source.stopAccessingSecurityScopedResource() }
        let sourcePath = source.standardizedFileURL.resolvingSymlinksInPath().path
        let local = current.fileURL(musicDirectory)
        guard sourcePath != local.standardizedFileURL.resolvingSymlinksInPath().path else {
            throw failure("No se pudo distinguir el archivo original de la copia interna.")
        }
        for other in library.songs where other.id != current.id {
            guard other.fileName != current.fileName else {
                throw failure("Otra canción utiliza la misma copia interna.")
            }
            guard let otherBookmark = sourceBookmarks[other.id] ?? other.sourceBookmarkData else { continue }
            var otherStale = false
            guard let otherURL = try? URL(resolvingBookmarkData: otherBookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &otherStale) else { continue }
            if otherURL.standardizedFileURL.resolvingSymlinksInPath().path == sourcePath {
                throw failure("Otra canción utiliza el mismo archivo original.")
            }
        }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var outcome: Result<Void, Error>?
        coordinator.coordinate(writingItemAt: source, options: .forDeleting, error: &coordinationError) { url in
            outcome = Result {
                guard let hash = fileHash(url), !current.fileHash.isEmpty, hash == current.fileHash else {
                    throw failure("El archivo original cambió o no se pudo verificar. No se eliminó.")
                }
                try FileManager.default.removeItem(at: url)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw failure("No se pudo eliminar el archivo original.") }
        try outcome.get()
        // Check internal deletion explicitly; do not report full success on failure.
        if FileManager.default.fileExists(atPath: local.path) {
            do { try FileManager.default.removeItem(at: local) }
            catch { throw failure("Se eliminó el original, pero no la copia interna: " + error.localizedDescription) }
        }
        delete(song: current)
    }

    func delete(song: Song) {
        library.songs.removeAll { $0.id == song.id }
        let removedBookmark = sourceBookmarks.removeValue(forKey: song.id) != nil
        let removedExternalSource = externalSourceSongIDs.remove(song.id) != nil
        if removedBookmark || removedExternalSource {
            do {
                try persistSourceAccess()
            } catch {
                NSLog("Unable to remove MP3 source bookmark: %@", error.localizedDescription)
            }
        }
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
        let groups = AlbumOrganizer.groups(from: library.songs).map { album in
            AlbumGroup(id: album.id, title: library.albumNameOverrides?[album.id] ?? album.title,
                       artist: album.artist, songs: album.songs)
        }.sorted { left, right in
            let order = left.title.localizedStandardCompare(right.title)
            return order == .orderedSame ? left.artist.localizedStandardCompare(right.artist) == .orderedAscending : order == .orderedAscending
        }
        albumGroupsCache = groups
        return groups
    }

    func relatedContent(for album: AlbumGroup) -> AlbumRelatedContent {
        if let cached = relatedContentCache, cached.albumID == album.id,
           cached.mode == settings.sortMode, cached.direction == settings.sortDirection {
            return cached.content
        }
        let key = SongArtistCredits.normalized(SongArtistCredits.primaryName(in: album.artist))
        let excluded = Set(album.songs.map(\.id))
        var result = AlbumRelatedContent()
        // Classify each song once, and reuse that classification for album sections.
        var own = Set<String>()
        var featured = Set<String>()
        for song in sortedSongs() where !excluded.contains(song.id) {
            let primary = SongArtistCredits.normalized(SongArtistCredits.primaryArtist(in: song))
            if primary == key {
                own.insert(song.id)
                result.moreSongs.append(song)
            } else if SongArtistCredits.artists(in: song).contains(where: {
                SongArtistCredits.normalized($0) == key
            }) {
                featured.insert(song.id)
                result.featuredSongs.append(song)
            }
        }
        for candidate in albumGroups() where candidate.id != album.id {
            if candidate.songs.contains(where: { own.contains($0.id) }) {
                result.moreAlbums.append(candidate)
            }
            if candidate.songs.contains(where: { featured.contains($0.id) }) {
                result.appearingAlbums.append(candidate)
            }
        }
        relatedContentCache = (album.id, settings.sortMode, settings.sortDirection, result)
        return result
    }

    func albumArtwork(for album: AlbumGroup) -> Data? {
        if let override = library.albumArtworkOverrides?[album.id] {
            return override.isEmpty ? nil : override
        }
        return album.songs.first(where: { $0.artworkData != nil })?.artworkData
    }

    func setAlbumArtwork(id: String, artwork: Data) {
        var overrides = library.albumArtworkOverrides ?? [:]
        overrides[id] = artwork
        library.albumArtworkOverrides = overrides
        save()
    }

    func renameAlbum(id: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var names = library.albumNameOverrides ?? [:]
        names[id] = trimmed
        library.albumNameOverrides = names
        save()
    }

    func albumGroup(containing songID: String) -> AlbumGroup? {
        guard let song = song(withID: songID) else { return nil }
        return AlbumOrganizer.group(containing: song, in: albumGroups())
    }

    // MARK: - ajustes y respaldo

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        body(&settings)
        sortedCache = nil
        sortedSubsetCache = nil
        albumGroupsCache = nil
        relatedContentCache = nil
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
        if let restoredLibrary = result.library {
            library = restoredLibrary
            let restoredIDs = Set(restoredLibrary.songs.map(\.id))
            sourceBookmarks = sourceBookmarks.filter { restoredIDs.contains($0.key) }
            externalSourceSongIDs = externalSourceSongIDs.intersection(restoredIDs)
            do {
                try persistSourceAccess()
            } catch {
                NSLog("Unable to reconcile MP3 source bookmarks: %@", error.localizedDescription)
            }
        }
        if let restoredSettings = result.settings { settings = restoredSettings }
        save()
    }
}



