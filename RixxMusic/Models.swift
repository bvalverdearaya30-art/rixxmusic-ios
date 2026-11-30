import Foundation

struct Song: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var genre: String
    var year: String
    var track: Int
    /// Legacy field kept only for migration from older library.json files.
    var artworkData: Data? = nil
    /// Stable key for on-disk artwork cache (usually song id).
    var artworkKey: String? = nil
    var fileName: String
    var folder: String
    var duration: Double
    var dateAdded: Double
    var originalName: String
    var fileHash: String
    var extraMetadata: [String: String]? = nil

    var displayTitle: String { title.isEmpty ? originalName : title }
    var displayArtist: String { artist.isEmpty ? L("unknown_artist") : artist }
    var displayAlbum: String { album.isEmpty ? L("unknown_album") : album }
    var albumArtist: String { extraMetadata?["albumArtist"] ?? "" }
    var searchableBlob: String {
        [displayTitle, displayArtist, displayAlbum, albumArtist, genre, year, composer].joined(separator: " ").lowercased()
    }
    var composer: String { extraMetadata?["composer"] ?? "" }

    func fileURL(_ musicDirectory: URL) -> URL { musicDirectory.appendingPathComponent(fileName) }

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, genre, year, track, artworkData, artworkKey, fileName, folder,
             duration, dateAdded, originalName, fileHash, extraMetadata
    }

    init(id: String, title: String, artist: String, album: String, genre: String, year: String,
         track: Int, artworkData: Data? = nil, artworkKey: String? = nil, fileName: String,
         folder: String, duration: Double, dateAdded: Double, originalName: String,
         fileHash: String, extraMetadata: [String: String]? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.album = album; self.genre = genre
        self.year = year; self.track = track; self.artworkData = artworkData; self.artworkKey = artworkKey
        self.fileName = fileName; self.folder = folder; self.duration = duration; self.dateAdded = dateAdded
        self.originalName = originalName; self.fileHash = fileHash; self.extraMetadata = extraMetadata
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        album = try c.decodeIfPresent(String.self, forKey: .album) ?? ""
        genre = try c.decodeIfPresent(String.self, forKey: .genre) ?? ""
        year = try c.decodeIfPresent(String.self, forKey: .year) ?? ""
        track = try c.decodeIfPresent(Int.self, forKey: .track) ?? 0
        artworkData = try c.decodeIfPresent(Data.self, forKey: .artworkData)
        artworkKey = try c.decodeIfPresent(String.self, forKey: .artworkKey)
        fileName = try c.decode(String.self, forKey: .fileName)
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        dateAdded = try c.decodeIfPresent(Double.self, forKey: .dateAdded) ?? 0
        originalName = try c.decodeIfPresent(String.self, forKey: .originalName) ?? ""
        fileHash = try c.decodeIfPresent(String.self, forKey: .fileHash) ?? ""
        extraMetadata = try c.decodeIfPresent([String: String].self, forKey: .extraMetadata)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encode(album, forKey: .album)
        try c.encode(genre, forKey: .genre)
        try c.encode(year, forKey: .year)
        try c.encode(track, forKey: .track)
        // artworkData intentionally omitted from new saves; artwork lives in ArtworkStore.
        try c.encodeIfPresent(artworkKey, forKey: .artworkKey)
        try c.encode(fileName, forKey: .fileName)
        try c.encode(folder, forKey: .folder)
        try c.encode(duration, forKey: .duration)
        try c.encode(dateAdded, forKey: .dateAdded)
        try c.encode(originalName, forKey: .originalName)
        try c.encode(fileHash, forKey: .fileHash)
        try c.encodeIfPresent(extraMetadata, forKey: .extraMetadata)
    }
}

struct Playlist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var artworkData: Data? = nil
    var artworkKey: String? = nil
    var songIDs: [String]
    var dateCreated: Double

    enum CodingKeys: String, CodingKey { case id, name, artworkData, artworkKey, songIDs, dateCreated }

    init(id: String, name: String, artworkData: Data? = nil, artworkKey: String? = nil, songIDs: [String], dateCreated: Double) {
        self.id = id; self.name = name; self.artworkData = artworkData; self.artworkKey = artworkKey
        self.songIDs = songIDs; self.dateCreated = dateCreated
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        artworkData = try c.decodeIfPresent(Data.self, forKey: .artworkData)
        artworkKey = try c.decodeIfPresent(String.self, forKey: .artworkKey)
        songIDs = try c.decodeIfPresent([String].self, forKey: .songIDs) ?? []
        dateCreated = try c.decodeIfPresent(Double.self, forKey: .dateCreated) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(artworkKey, forKey: .artworkKey)
        try c.encode(songIDs, forKey: .songIDs)
        try c.encode(dateCreated, forKey: .dateCreated)
    }
}

struct LibraryData: Codable {
    var songs: [Song] = []
    var playlists: [Playlist] = []
    var favoriteIDs: [String] = []
}

enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return L("theme_system")
        case .light: return L("theme_light")
        case .dark: return L("theme_dark")
        }
    }
}

enum LanguageMode: String, Codable, CaseIterable, Identifiable {
    case system, es, en
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return L("language_system")
        case .es: return "Español"
        case .en: return "English"
        }
    }
}

enum SortMode: String, Codable, CaseIterable, Identifiable {
    case title, artist, album, duration, dateAdded
    var id: String { rawValue }
    var label: String {
        switch self {
        case .title: return L("sort_title")
        case .artist: return L("sort_artist")
        case .album: return L("sort_album")
        case .duration: return L("sort_duration")
        case .dateAdded: return L("sort_date_added")
        }
    }
}

enum RepeatMode: Int, Codable, CaseIterable, Identifiable {
    case off, all, one
    var id: Int { rawValue }
}

struct AppSettings: Codable {
    var crossfadeEnabled = false
    var crossfadeSeconds: Double = 4
    var fadeInEnabled = false
    var fadeInSeconds: Double = 2
    var fadeOutEnabled = false
    var fadeOutSeconds: Double = 2
    var theme: ThemeMode = .dark
    var language: LanguageMode = .system
    var sortMode: SortMode = .title
    var shuffle = false
    var repeatMode: RepeatMode = .off
    var volume: Float = 1
}

func L(_ key: String) -> String {
    let preferred = LanguageResolver.current
    if let path = Bundle.main.path(forResource: preferred, ofType: "lproj"),
       let bundle = Bundle(path: path) {
        let value = NSLocalizedString(key, bundle: bundle, comment: "")
        if value != key { return value }
    }
    return NSLocalizedString(key, bundle: Bundle.main, comment: "")
}

enum LanguageResolver {
    static var current: String {
        let mode = LanguageMode(rawValue: UserDefaults.standard.string(forKey: "petal.language") ?? "system") ?? .system
        if mode != .system { return mode.rawValue }
        let first = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first ?? Locale.current.languageCode ?? "en"
        return first.hasPrefix("es") ? "es" : "en"
    }
}
