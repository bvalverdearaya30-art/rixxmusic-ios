import Foundation

struct Song: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var genre: String
    var year: String
    var track: Int
    var artworkData: Data?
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

    func fileURL(_ musicDirectory: URL) -> URL { musicDirectory.appendingPathComponent(fileName) }
}

struct Playlist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var artworkData: Data?
    var songIDs: [String]
    var dateCreated: Double

    // Playlists contain references only, never audio files or copies of Song.
    @discardableResult
    mutating func appendUniqueSongIDs(_ ids: [String], validIDs: Set<String>) -> Int {
        var seen = Set(songIDs)
        let additions = ids.filter { validIDs.contains($0) && seen.insert($0).inserted }
        songIDs.append(contentsOf: additions)
        return additions.count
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
