import Foundation

/// Lightweight derived indexes to avoid rescanning/sorting the full song array on every view render.
struct LibraryIndex {
    var songsByID: [String: Song] = [:]
    var albumGroups: [(String, [Song])] = []
    var artistGroups: [(String, [Song])] = []
    var albumArtistGroups: [(String, [Song])] = []
    var folderGroups: [(String, [Song])] = []

    static func build(from songs: [Song], sortMode: SortMode) -> LibraryIndex {
        var idx = LibraryIndex()
        idx.songsByID = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        idx.albumGroups = grouped(songs, sortMode: sortMode) { $0.displayAlbum }
        idx.artistGroups = grouped(songs, sortMode: sortMode) { $0.displayArtist }
        idx.albumArtistGroups = grouped(songs, sortMode: sortMode) { $0.albumArtist.isEmpty ? $0.displayArtist : $0.albumArtist }
        idx.folderGroups = grouped(songs, sortMode: sortMode) { $0.folder.isEmpty ? L("import") : $0.folder }
        return idx
    }

    static func sorted(_ songs: [Song], by mode: SortMode) -> [Song] {
        switch mode {
        case .title: return songs.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        case .artist: return songs.sorted { ($0.displayArtist, $0.displayTitle) < ($1.displayArtist, $1.displayTitle) }
        case .album: return songs.sorted { ($0.displayAlbum, $0.track) < ($1.displayAlbum, $1.track) }
        case .duration: return songs.sorted { $0.duration > $1.duration }
        case .dateAdded: return songs.sorted { $0.dateAdded > $1.dateAdded }
        }
    }

    private static func grouped(_ songs: [Song], sortMode: SortMode, by key: (Song) -> String) -> [(String, [Song])] {
        let dict = Dictionary(grouping: songs, by: key)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, sorted(dict[$0] ?? [], by: sortMode)) }
    }
}
