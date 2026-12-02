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
    var dateModified: Double
    var originalName: String
    var fileHash: String
    var extraMetadata: [String: String]? = nil
    /// Security-scoped bookmark to the original file selected by the user (when available).
    /// Used to write ID3 tags back to the original MP3 outside the app sandbox.
    var sourceBookmarkData: Data? = nil

    var displayTitle: String { title.isEmpty ? originalName : title }
    var displayArtist: String { artist.isEmpty ? L("unknown_artist") : artist }
    var displayAlbum: String { album.isEmpty ? L("unknown_album") : album }
    var discNumber: Int {
        guard let raw = extraMetadata?["disc"] ?? extraMetadata?["TPOS"] ?? extraMetadata?["disk"],
              let value = Int((raw.split(separator: "/").first ?? "").trimmingCharacters(in: .whitespaces)),
              value > 0 else { return 1 }
        return value
    }

    func fileURL(_ musicDirectory: URL) -> URL { musicDirectory.appendingPathComponent(fileName) }

    init(id: String, title: String, artist: String, album: String, genre: String, year: String,
         track: Int, artworkData: Data?, fileName: String, folder: String, duration: Double,
         dateAdded: Double, dateModified: Double? = nil, originalName: String, fileHash: String,
         extraMetadata: [String: String]? = nil, sourceBookmarkData: Data? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.year = year
        self.track = track
        self.artworkData = artworkData
        self.fileName = fileName
        self.folder = folder
        self.duration = duration
        self.dateAdded = dateAdded
        self.dateModified = dateModified ?? dateAdded
        self.originalName = originalName
        self.fileHash = fileHash
        self.extraMetadata = extraMetadata
        self.sourceBookmarkData = sourceBookmarkData
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, artist, album, genre, year, track, artworkData, fileName, folder
        case duration, dateAdded, dateModified, originalName, fileHash, extraMetadata, sourceBookmarkData
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        artist = try values.decode(String.self, forKey: .artist)
        album = try values.decode(String.self, forKey: .album)
        genre = try values.decode(String.self, forKey: .genre)
        year = try values.decode(String.self, forKey: .year)
        track = try values.decode(Int.self, forKey: .track)
        artworkData = try values.decodeIfPresent(Data.self, forKey: .artworkData)
        fileName = try values.decode(String.self, forKey: .fileName)
        folder = try values.decode(String.self, forKey: .folder)
        duration = try values.decode(Double.self, forKey: .duration)
        dateAdded = try values.decode(Double.self, forKey: .dateAdded)
        dateModified = try values.decodeIfPresent(Double.self, forKey: .dateModified) ?? dateAdded
        originalName = try values.decode(String.self, forKey: .originalName)
        fileHash = try values.decode(String.self, forKey: .fileHash)
        extraMetadata = try values.decodeIfPresent([String: String].self, forKey: .extraMetadata)
        sourceBookmarkData = try values.decodeIfPresent(Data.self, forKey: .sourceBookmarkData)
    }
}

struct AlbumGroup: Identifiable {
    let id: String
    let title: String
    let artist: String
    let songs: [Song]
}

enum AlbumOrganizer {
    private struct Key: Hashable {
        let album: String
    }

    static func groups(from songs: [Song]) -> [AlbumGroup] {
        let groupedSongs = Dictionary(grouping: songs, by: key(for:))
        return groupedSongs.map { entry in
            let key = entry.key
            let groupSongs = entry.value
            let orderedSongs = sortedSongs(groupSongs)
            let representative = orderedSongs[0]
            let artist = albumArtist(for: representative)
            return AlbumGroup(
                id: key.album,
                title: representative.displayAlbum,
                artist: artist,
                songs: orderedSongs
            )
        }
        .sorted {
            let titleOrder = $0.title.localizedStandardCompare($1.title)
            return titleOrder == .orderedSame
                ? $0.artist.localizedStandardCompare($1.artist) == .orderedAscending
                : titleOrder == .orderedAscending
        }
    }

    static func sortedSongs(_ songs: [Song]) -> [Song] {
        songs.sorted { left, right in
            if left.discNumber != right.discNumber { return left.discNumber < right.discNumber }
            let leftTrack = left.track > 0 ? left.track : Int.max
            let rightTrack = right.track > 0 ? right.track : Int.max
            if leftTrack != rightTrack { return leftTrack < rightTrack }
            let titleOrder = left.displayTitle.localizedStandardCompare(right.displayTitle)
            return titleOrder == .orderedSame ? left.id < right.id : titleOrder == .orderedAscending
        }
    }

    static func group(containing song: Song, in groups: [AlbumGroup]) -> AlbumGroup? {
        guard !song.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return groups.first { group in group.songs.contains { $0.id == song.id } }
    }

    static func primaryArtist(in value: String) -> String {
        let separators = [",", ";", " & ", " and ", " feat. ", " feat ", " ft. ", " ft ", " featuring ", " with ", " x "]
        let firstSeparator = separators
            .compactMap { value.range(of: $0, options: .caseInsensitive) }
            .min { $0.lowerBound < $1.lowerBound }
        guard let firstSeparator else { return value.trimmingCharacters(in: .whitespacesAndNewlines) }
        return String(value[..<firstSeparator.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func playbackOrder(startingAt song: Song, in albumSongs: [Song], shuffled: Bool) -> [Song] {
        guard albumSongs.contains(where: { $0.id == song.id }) else { return albumSongs }
        guard shuffled else { return albumSongs }
        return [song] + albumSongs.filter { $0.id != song.id }.shuffled()
    }

    private static func key(for song: Song) -> Key {
        Key(album: normalized(song.displayAlbum))
    }

    private static func albumArtist(for song: Song) -> String {
        let albumArtist = song.extraMetadata?["albumArtist"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return albumArtist.isEmpty ? song.displayArtist : albumArtist
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

struct Playlist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var artworkData: Data?
    var songIDs: [String]
    var dateCreated: Double
    var dateModified: Double
    var sortMode: SortMode
    var sortDirection: SortDirection

    // Playlists contain references only, never audio files or copies of Song.
    @discardableResult
    mutating func appendUniqueSongIDs(_ ids: [String], validIDs: Set<String>) -> Int {
        var seen = Set(songIDs)
        let additions = ids.filter { validIDs.contains($0) && seen.insert($0).inserted }
        songIDs.append(contentsOf: additions)
        return additions.count
    }

    init(id: String, name: String, artworkData: Data?, songIDs: [String], dateCreated: Double,
         dateModified: Double? = nil, sortMode: SortMode = .dateAdded,
         sortDirection: SortDirection = .descending) {
        self.id = id
        self.name = name
        self.artworkData = artworkData
        self.songIDs = songIDs
        self.dateCreated = dateCreated
        self.dateModified = dateModified ?? dateCreated
        self.sortMode = sortMode
        self.sortDirection = sortDirection
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, artworkData, songIDs, dateCreated, dateModified, sortMode, sortDirection
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        artworkData = try values.decodeIfPresent(Data.self, forKey: .artworkData)
        songIDs = try values.decode([String].self, forKey: .songIDs)
        dateCreated = try values.decode(Double.self, forKey: .dateCreated)
        dateModified = try values.decodeIfPresent(Double.self, forKey: .dateModified) ?? dateCreated
        sortMode = try values.decodeIfPresent(SortMode.self, forKey: .sortMode) ?? .dateAdded
        sortDirection = try values.decodeIfPresent(SortDirection.self, forKey: .sortDirection) ?? .descending
    }
}

struct LibraryData: Codable {
    var songs: [Song] = []
    var playlists: [Playlist] = []
    var favoriteIDs: [String] = []
    var albumArtworkOverrides: [String: Data]? = nil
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

enum AccentColorOption: String, Codable, CaseIterable, Identifiable {
    case original, appleMusic, spotify, purple, orange, yellow, turquoise, pink, indigo, coral, gold

    var id: String { rawValue }

    // Legacy raw values used by 1.0.8 settings.
    static let appleBlue = AccentColorOption.appleMusic
    static let spotifyGreen = AccentColorOption.spotify

    var hexValue: UInt32 {
        switch self {
        case .original: return 0xFA243C
        case .appleMusic: return 0x0091FF
        case .spotify: return 0x1ED760
        case .purple: return 0xBF5AF2
        case .orange: return 0xFF9F0A
        case .yellow: return 0xFFD60A
        case .turquoise: return 0x64D2FF
        case .pink: return 0xFF375F
        case .indigo: return 0x5E5CE6
        case .coral: return 0xFF6961
        case .gold: return 0xD4AF37
        }
    }

    var hex: UInt32 { hexValue }

    var name: String {
        switch self {
        case .original: return "Color original de RixxMusic"
        case .appleMusic: return "Azul Apple Music"
        case .spotify: return "Verde Spotify"
        case .purple: return "Morado"
        case .orange: return "Naranja"
        case .yellow: return "Amarillo"
        case .turquoise: return "Turquesa"
        case .pink: return "Rosa"
        case .indigo: return "Índigo"
        case .coral: return "Rojo coral"
        case .gold: return "Dorado"
        }
    }

    var label: String { name }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "appleBlue": self = .appleMusic
        case "spotifyGreen": self = .spotify
        default: self = AccentColorOption(rawValue: raw) ?? .original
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
    case dateAdded, dateModified, title, artist, album, duration, manual
    var id: String { rawValue }
    static let libraryOptions: [SortMode] = [.dateAdded, .dateModified, .title, .artist, .album, .duration]
    var label: String {
        switch self {
        case .dateAdded: return L("sort_recently_added")
        case .dateModified: return L("sort_last_modified")
        case .title: return L("sort_title")
        case .artist: return L("sort_artist")
        case .album: return L("sort_album")
        case .duration: return L("sort_duration")
        case .manual: return L("sort_manual")
        }
    }
}

enum SortDirection: String, Codable, CaseIterable, Identifiable {
    case ascending, descending
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ascending: return L("sort_ascending")
        case .descending: return L("sort_descending")
        }
    }
}

enum PlaylistListSortMode: String, Codable, CaseIterable, Identifiable {
    case dateCreated, dateModified, name
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dateCreated: return L("sort_recent_playlists")
        case .dateModified: return L("sort_last_modified")
        case .name: return L("sort_playlist_name")
        }
    }
}

enum SongSorter {
    static func sorted(_ songs: [Song], by mode: SortMode, direction: SortDirection) -> [Song] {
        guard mode != .manual else { return songs }
        return songs.sorted { left, right in
            let result = compare(left, right, by: mode)
            let comparison = result == .orderedSame
                ? left.id.localizedStandardCompare(right.id)
                : result
            return direction == .ascending
                ? comparison == .orderedAscending
                : comparison == .orderedDescending
        }
    }

    private static func compare(_ left: Song, _ right: Song, by mode: SortMode) -> ComparisonResult {
        switch mode {
        case .dateAdded:
            return compare(left.dateAdded, right.dateAdded)
        case .dateModified:
            return compare(left.dateModified, right.dateModified)
        case .title:
            return left.displayTitle.localizedStandardCompare(right.displayTitle)
        case .artist:
            let artistOrder = left.displayArtist.localizedStandardCompare(right.displayArtist)
            return artistOrder == .orderedSame
                ? left.displayTitle.localizedStandardCompare(right.displayTitle)
                : artistOrder
        case .album:
            let albumOrder = left.displayAlbum.localizedStandardCompare(right.displayAlbum)
            return albumOrder == .orderedSame ? compare(left.track, right.track) : albumOrder
        case .duration:
            return compare(left.duration, right.duration)
        case .manual:
            return .orderedSame
        }
    }

    private static func compare<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
        if left < right { return .orderedAscending }
        if left > right { return .orderedDescending }
        return .orderedSame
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
    var sortMode: SortMode = .dateAdded
    var sortDirection: SortDirection = .descending
    var playlistSortMode: PlaylistListSortMode = .dateCreated
    var playlistSortDirection: SortDirection = .descending
    var shuffle = false
    var repeatMode: RepeatMode = .off
    var volume: Float = 1
    var accentColorID: String = AccentColorOption.original.rawValue

    var accentColor: AccentColorOption {
        get { AccentColorOption(rawValue: accentColorID) ?? .original }
        set { accentColorID = newValue.rawValue }
    }

    private enum CodingKeys: String, CodingKey {
        case crossfadeEnabled, crossfadeSeconds, fadeInEnabled, fadeInSeconds, fadeOutEnabled, fadeOutSeconds
        case theme, accentColor, language, sortMode, sortDirection, playlistSortMode, playlistSortDirection
        case shuffle, repeatMode, volume, accentColorID
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        crossfadeEnabled = try values.decodeIfPresent(Bool.self, forKey: .crossfadeEnabled) ?? false
        crossfadeSeconds = try values.decodeIfPresent(Double.self, forKey: .crossfadeSeconds) ?? 4
        fadeInEnabled = try values.decodeIfPresent(Bool.self, forKey: .fadeInEnabled) ?? false
        fadeInSeconds = try values.decodeIfPresent(Double.self, forKey: .fadeInSeconds) ?? 2
        fadeOutEnabled = try values.decodeIfPresent(Bool.self, forKey: .fadeOutEnabled) ?? false
        fadeOutSeconds = try values.decodeIfPresent(Double.self, forKey: .fadeOutSeconds) ?? 2
        theme = try values.decodeIfPresent(ThemeMode.self, forKey: .theme) ?? .dark
        if let storedID = try values.decodeIfPresent(String.self, forKey: .accentColorID) {
            accentColorID = storedID
        } else if let legacyColor = try values.decodeIfPresent(AccentColorOption.self, forKey: .accentColor) {
            accentColor = legacyColor
        } else {
            accentColorID = AccentColorOption.original.rawValue
        }
        language = try values.decodeIfPresent(LanguageMode.self, forKey: .language) ?? .system
        sortMode = try values.decodeIfPresent(SortMode.self, forKey: .sortMode) ?? .dateAdded
        sortDirection = try values.decodeIfPresent(SortDirection.self, forKey: .sortDirection) ?? .descending
        playlistSortMode = try values.decodeIfPresent(PlaylistListSortMode.self, forKey: .playlistSortMode) ?? .dateCreated
        playlistSortDirection = try values.decodeIfPresent(SortDirection.self, forKey: .playlistSortDirection) ?? .descending
        shuffle = try values.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        repeatMode = try values.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
        volume = try values.decodeIfPresent(Float.self, forKey: .volume) ?? 1
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(crossfadeEnabled, forKey: .crossfadeEnabled)
        try container.encode(crossfadeSeconds, forKey: .crossfadeSeconds)
        try container.encode(fadeInEnabled, forKey: .fadeInEnabled)
        try container.encode(fadeInSeconds, forKey: .fadeInSeconds)
        try container.encode(fadeOutEnabled, forKey: .fadeOutEnabled)
        try container.encode(fadeOutSeconds, forKey: .fadeOutSeconds)
        try container.encode(theme, forKey: .theme)
        try container.encode(accentColorID, forKey: .accentColorID)
        try container.encode(language, forKey: .language)
        try container.encode(sortMode, forKey: .sortMode)
        try container.encode(sortDirection, forKey: .sortDirection)
        try container.encode(playlistSortMode, forKey: .playlistSortMode)
        try container.encode(playlistSortDirection, forKey: .playlistSortDirection)
        try container.encode(shuffle, forKey: .shuffle)
        try container.encode(repeatMode, forKey: .repeatMode)
        try container.encode(volume, forKey: .volume)
    }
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
