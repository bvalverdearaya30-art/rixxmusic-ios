import XCTest
import Foundation
import CryptoKit
@testable import RixxMusic

final class RixxMusicTests: XCTestCase {
    private func makeSong(fileName: String = "sample.mp3", id: String = "test-1",
                          title: String = "Prueba", artist: String = "Artista",
                          dateAdded: Double = 0, dateModified: Double? = nil) -> Song {
        Song(id: id, title: title, artist: artist, album: "Álbum",
             genre: "Pop", year: "2024", track: 3,
             artworkData: Data([0xff, 0xd8, 0xff, 0xd9]),
             fileName: fileName, folder: "Pruebas", duration: 12,
             dateAdded: dateAdded, dateModified: dateModified,
             originalName: fileName, fileHash: "hash")
    }

    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func occurrences(of marker: Data, in data: Data) -> Int {
        let bytes = [UInt8](data)
        let pattern = [UInt8](marker)
        guard !pattern.isEmpty, bytes.count >= pattern.count else { return 0 }
        var count = 0
        for index in 0...(bytes.count - pattern.count) {
            if Array(bytes[index..<(index + pattern.count)]) == pattern { count += 1 }
        }
        return count
    }

    func testAccentColorDefaultsAndPersistsAcrossSettingsEncoding() throws {
        let previousSettings = Data(#"{"theme":"dark"}"#.utf8)
        let migrated = try JSONDecoder().decode(AppSettings.self, from: previousSettings)
        XCTAssertEqual(migrated.accentColor, .original)

        var settings = AppSettings()
        settings.accentColor = .spotify
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.accentColor, .spotify)
    }

    func testAccentColorPaletteUsesRequestedHexValues() {
        XCTAssertEqual(AccentColorOption.allCases.map(\.hexValue), [
            0xFA243C, 0x0091FF, 0x1ED760, 0xBF5AF2, 0xFF9F0A, 0xFFD60A,
            0x64D2FF, 0xFF375F, 0x5E5CE6, 0xFF6961, 0xD4AF37
        ])
    }

    func testAlbumPrimaryArtistOmitsCollaborators() {
        XCTAssertEqual(AlbumOrganizer.primaryArtist(in: "Artista principal feat. Invitado"), "Artista principal")
        XCTAssertEqual(AlbumOrganizer.primaryArtist(in: "Artista principal, colaborador"), "Artista principal")
        XCTAssertEqual(AlbumOrganizer.primaryArtist(in: "Artista único"), "Artista único")
    }

    func testArtistCreditsRecognizeCollaboratorsAndIgnoreDiacritics() {
        XCTAssertEqual(
            SongArtistCredits.names(in: "Beyoncé feat. J Balvin & Bad Bunny"),
            ["Beyoncé", "J Balvin", "Bad Bunny"]
        )
        XCTAssertEqual(SongArtistCredits.normalized("Beyoncé"), SongArtistCredits.normalized("Beyonce"))
    }

    func testLibrarySearchCatalogSeparatesArtistAlbumsFromCollaborations() {
        var ownSong = makeSong(id: "own")
        ownSong.album = "Álbum propio"
        ownSong.artist = "Artista"
        ownSong.extraMetadata = ["albumArtist": "Artista"]

        var collaboration = makeSong(id: "collaboration")
        collaboration.album = "Recopilación"
        collaboration.artist = "Invitado feat. Artista"
        collaboration.extraMetadata = ["albumArtist": "Invitado"]

        let catalog = LibrarySearchCatalog(songs: [ownSong, collaboration])
        let artist = catalog.artists.first { $0.id == SongArtistCredits.normalized("Artista") }

        XCTAssertEqual(artist?.primarySongs.map(\.id), ["own"])
        XCTAssertEqual(artist?.featuredSongs.map(\.id), ["collaboration"])
        XCTAssertEqual(artist?.albums.map(\.title), ["Álbum propio"])
        XCTAssertEqual(artist?.appearingAlbums.map(\.title), ["Recopilación"])
    }

    func testAlbumArtworkOverridePersistsWithoutChangingSongArtwork() throws {
        let artwork = Data([0x89, 0x50, 0x4e, 0x47])
        var library = LibraryData()
        let song = makeSong()
        library.songs = [song]
        library.albumArtworkOverrides = ["álbum": artwork]

        let encoded = try JSONEncoder().encode(library)
        let decoded = try JSONDecoder().decode(LibraryData.self, from: encoded)
        XCTAssertEqual(decoded.albumArtworkOverrides?["álbum"], artwork)
        XCTAssertEqual(decoded.songs.first?.artworkData, song.artworkData)

        let legacy = Data(#"{"songs":[],"playlists":[],"favoriteIDs":[]}"#.utf8)
        let migrated = try JSONDecoder().decode(LibraryData.self, from: legacy)
        XCTAssertNil(migrated.albumArtworkOverrides)
    }

    func testID3WriterPreservesAudioAndWritesFrames() throws {
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("song.mp3")
        let audio = Data([0x01, 0x02, 0x03, 0x04])
        try audio.write(to: url)
        let verifiedTags = try ID3TagWriter.write(url: url, song: makeSong())
        XCTAssertEqual(verifiedTags.text["TIT2"], "Prueba")
        XCTAssertEqual(verifiedTags.text["TPE1"], "Artista")
        XCTAssertEqual(verifiedTags.artwork, makeSong().artworkData)
        let tagged = try Data(contentsOf: url)
        XCTAssertEqual(String(data: tagged.prefix(3), encoding: .ascii), "ID3")
        XCTAssertNotNil(tagged.range(of: Data("TIT2".utf8)))
        XCTAssertNotNil(tagged.range(of: Data("TPE1".utf8)))
        XCTAssertNotNil(tagged.range(of: Data("APIC".utf8)))
        XCTAssertEqual(tagged.suffix(audio.count), audio)
    }

    func testID3WriterInPlacePreservesAudioAndUpdatesFile() throws {
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("in-place.mp3")
        let audio = Data([0x21, 0x22, 0x23, 0x24, 0x25])
        try audio.write(to: url)

        try ID3TagWriter.write(url: url, song: makeSong(), inPlace: true)

        let saved = try Data(contentsOf: url)
        XCTAssertEqual(MP3Tags.read(url).text["TIT2"], "Prueba")
        XCTAssertEqual(saved.suffix(audio.count), audio)
    }

    func testTenConsecutiveMetadataEditsAreWrittenInPlaceWithoutDuplicates() throws {
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("repeated.mp3")
        let audio = Data([0x31, 0x32, 0x33, 0x34, 0x35, 0x36])
        try audio.write(to: url)

        var song = makeSong()
        song.artworkData = nil
        let marker = Data("ID3".utf8)

        for index in 1...10 {
            song.title = "Edición \(index)"
            try ID3TagWriter.write(url: url, song: song, inPlace: true)

            let saved = try Data(contentsOf: url)
            XCTAssertEqual(String(data: saved.prefix(3), encoding: .ascii), "ID3")
            XCTAssertEqual(occurrences(of: marker, in: saved), 1)
            XCTAssertEqual(MP3Tags.read(url).text["TIT2"], "Edición \(index)")
            XCTAssertEqual(saved.suffix(audio.count), audio)
        }
    }

    func testID3WriterReplacesExistingTagsWithoutChangingAudioBytes() throws {
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("song.mp3")
        let audio = Data([0x11, 0x22, 0x33, 0x44])
        try audio.write(to: url)

        var original = makeSong()
        original.extraMetadata = [
            "publisher": "Rixx Records",
            "albumArtist": "Artista del álbum",
            "composer": "Compositor",
            "disc": "2"
        ]
        try ID3TagWriter.write(url: url, song: original)

        var withID3v1 = try Data(contentsOf: url)
        var oldTag = Data(repeating: 0, count: 128)
        oldTag.replaceSubrange(0..<3, with: Data("TAG".utf8))
        withID3v1.append(oldTag)
        try withID3v1.write(to: url)

        var updated = original
        updated.title = "Updated title"
        updated.genre = "Jazz"
        try ID3TagWriter.write(url: url, song: updated)

        let saved = try Data(contentsOf: url)
        let tags = MP3Tags.read(url)
        XCTAssertEqual(saved.suffix(audio.count), audio)
        XCTAssertEqual(tags.text["TIT2"], "Updated title")
        XCTAssertEqual(tags.text["TPE1"], original.artist)
        XCTAssertEqual(tags.text["TALB"], original.album)
        XCTAssertEqual(tags.text["TCON"], "Jazz")
        XCTAssertEqual(tags.text["TDRC"], original.year)
        XCTAssertEqual(tags.text["TRCK"], String(original.track))
        XCTAssertEqual(tags.text["publisher"], "Rixx Records")
        XCTAssertEqual(tags.text["TPE2"], "Artista del álbum")
        XCTAssertEqual(tags.text["TCOM"], "Compositor")
        XCTAssertEqual(tags.text["TPOS"], "2")
        XCTAssertEqual(tags.artwork, original.artworkData)
        XCTAssertNil(saved.range(of: Data("TAG".utf8)))
    }

    func testID3v23TagsCanBeReadAndRewrittenWithoutChangingAudio() throws {
        var frames = Data()
        func appendFrame(_ id: String, value: String, to data: inout Data) {
            var payload = Data([1, 0xff, 0xfe])
            for codeUnit in value.utf16 {
                payload.append(UInt8(codeUnit & 0x00ff))
                payload.append(UInt8((codeUnit >> 8) & 0x00ff))
            }
            data.append(contentsOf: id.utf8)
            data.append(contentsOf: [
                UInt8((payload.count >> 24) & 0xff),
                UInt8((payload.count >> 16) & 0xff),
                UInt8((payload.count >> 8) & 0xff),
                UInt8(payload.count & 0xff),
                0, 0
            ])
            data.append(payload)
        }
        appendFrame("TIT2", value: "Título anterior", to: &frames)
        appendFrame("TPE1", value: "Artista anterior", to: &frames)

        var mp3 = Data("ID3".utf8)
        mp3.append(contentsOf: [
            3, 0, 0,
            UInt8((frames.count >> 21) & 0x7f),
            UInt8((frames.count >> 14) & 0x7f),
            UInt8((frames.count >> 7) & 0x7f),
            UInt8(frames.count & 0x7f)
        ])
        mp3.append(frames)
        let audio = Data([0x11, 0x22, 0x33, 0x44])
        mp3.append(audio)

        let url = try tempDirectory().appendingPathComponent("legacy.mp3")
        try mp3.write(to: url)
        XCTAssertEqual(MP3Tags.read(url).text["TIT2"], "Título anterior")
        XCTAssertEqual(MP3Tags.read(url).text["TPE1"], "Artista anterior")

        var song = makeSong()
        song.title = "Título actualizado"
        song.artist = "Artista actualizado"
        let tags = try ID3TagWriter.write(url: url, song: song)
        let saved = try Data(contentsOf: url)
        XCTAssertEqual(saved[3], 4)
        XCTAssertEqual(tags.text["TIT2"], song.title)
        XCTAssertEqual(tags.text["TPE1"], song.artist)
        XCTAssertEqual(MP3Tags.read(url).text["TIT2"], song.title)
        XCTAssertEqual(saved.suffix(audio.count), audio)
    }

    func testID3v24FooterDoesNotTruncateAudioWhenRewriting() throws {
        let audio = Data([0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
                          0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x00])
        // ID3v2.4 header size excludes the header and footer but includes frames.
        var mp3 = Data("ID3".utf8)
        mp3.append(contentsOf: [4, 0, 0x10, 0, 0, 0, 11])
        mp3.append(contentsOf: Array("TIT2".utf8))
        mp3.append(contentsOf: [0, 0, 0, 1, 0, 0, 3]) // one-byte UTF-8 frame
        mp3.append(contentsOf: Array("3DI".utf8))
        mp3.append(contentsOf: [4, 0, 0x10, 0, 0, 0, 11])
        mp3.append(audio)

        let url = try tempDirectory().appendingPathComponent("footer.mp3")
        try mp3.write(to: url)
        try ID3TagWriter.write(url: url, song: makeSong())

        let rewritten = try Data(contentsOf: url)
        XCTAssertEqual(rewritten.suffix(audio.count), audio)
    }

    func testOriginalMP3CanBeRelinkedOnlyWhenHashMatches() throws {
        let store = LibraryStore.shared
        let directory = try tempDirectory()
        let sourceURL = directory.appendingPathComponent("source.mp3")
        let sourceData = Data([0xff, 0xfb, 0x90, 0x64, 0x11, 0x22, 0x33, 0x44])
        try sourceData.write(to: sourceURL)

        var hashInput = sourceData
        hashInput.append(contentsOf: String(sourceData.count).utf8)
        let sourceHash = SHA256.hash(data: hashInput).map { String(format: "%02x", $0) }.joined()
        let songID = UUID().uuidString
        let songFileName = "\(songID).mp3"
        var song = makeSong(fileName: songFileName, id: songID)
        song.fileHash = sourceHash

        let initialCount = store.library.songs.count
        store.library.songs.append(song)
        defer { store.delete(song: song) }

        let mismatchedURL = directory.appendingPathComponent("different.mp3")
        try Data([0x00, 0x01, 0x02]).write(to: mismatchedURL)
        XCTAssertThrowsError(try store.attachOriginalMP3(at: mismatchedURL, to: song))
        XCTAssertFalse(store.hasOriginalMP3Access(for: song.id))

        try store.attachOriginalMP3(at: sourceURL, to: song)
        XCTAssertTrue(store.hasOriginalMP3Access(for: song.id))
        XCTAssertEqual(store.library.songs.count, initialCount + 1)
    }

    func testID3WriterReportsReadFailure() throws {
        let url = try tempDirectory().appendingPathComponent("missing.mp3")
        XCTAssertThrowsError(try ID3TagWriter.write(url: url, song: makeSong())) { error in
            XCTAssertNotNil(error.localizedDescription)
        }
    }

    func testFLACReaderParsesVorbisComments() throws {
        var comment = Data()
        func le32(_ value: UInt32, into data: inout Data) {
            data.append(UInt8(value & 0xff))
            data.append(UInt8((value >> 8) & 0xff))
            data.append(UInt8((value >> 16) & 0xff))
            data.append(UInt8((value >> 24) & 0xff))
        }
        let entries = [
            "TITLE=Prueba FLAC",
            "ARTIST=Artista FLAC",
            "ALBUMARTIST=Artista del álbum",
            "DISCNUMBER=2/2",
            "TRACKNUMBER=4/12"
        ]
        le32(0, into: &comment)
        le32(UInt32(entries.count), into: &comment)
        for entry in entries {
            le32(UInt32(entry.utf8.count), into: &comment)
            comment.append(contentsOf: Array(entry.utf8))
        }
        var file = Data("fLaC".utf8)
        file.append(0x84)
        file.append(UInt8((comment.count >> 16) & 0xff))
        file.append(UInt8((comment.count >> 8) & 0xff))
        file.append(UInt8(comment.count & 0xff))
        file.append(comment)
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("sample.flac")
        try file.write(to: url)
        let meta = FLACReader.read(url: url)
        XCTAssertEqual(meta?.title, "Prueba FLAC")
        XCTAssertEqual(meta?.artist, "Artista FLAC")
        XCTAssertEqual(meta?.albumArtist, "Artista del álbum")
        XCTAssertEqual(meta?.disc, "2/2")
        XCTAssertEqual(meta?.track, 4)
    }

    func testPlaylistReferencesDeduplicateAndPersist() throws {
        let ids = (0..<10_000).map { "song-\($0)" }
        let valid = Set(ids)
        var list = Playlist(id: "list", name: "Prueba", artworkData: nil, songIDs: [], dateCreated: 0)
        XCTAssertEqual(list.appendUniqueSongIDs([ids[0]], validIDs: valid), 1)
        XCTAssertEqual(list.appendUniqueSongIDs(ids + [ids[0], "missing"], validIDs: valid), 9_999)
        XCTAssertEqual(list.appendUniqueSongIDs(ids, validIDs: valid), 0)
        XCTAssertEqual(list.songIDs, ids)
        let encoded = try JSONEncoder().encode(list)
        let decoded = try JSONDecoder().decode(Playlist.self, from: encoded)
        XCTAssertEqual(decoded.songIDs, ids)
        XCTAssertLessThan(encoded.count, 200_000)
    }

    func testSongSortModesAndDirections() {
        let songs = [
            makeSong(id: "a", title: "Beta", artist: "Zeta", dateAdded: 2, dateModified: 3),
            makeSong(id: "b", title: "Alpha", artist: "Alfa", dateAdded: 1, dateModified: 5),
            makeSong(id: "c", title: "Gamma", artist: "Alfa", dateAdded: 3, dateModified: 1)
        ]

        XCTAssertEqual(SongSorter.sorted(songs, by: .dateAdded, direction: .descending).map(\.id), ["c", "a", "b"])
        XCTAssertEqual(SongSorter.sorted(songs, by: .dateAdded, direction: .ascending).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(SongSorter.sorted(songs, by: .dateModified, direction: .descending).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(SongSorter.sorted(songs, by: .title, direction: .ascending).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(SongSorter.sorted(songs, by: .artist, direction: .ascending).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(SongSorter.sorted(songs, by: .manual, direction: .descending).map(\.id), ["a", "b", "c"])
    }

    func testAlbumGroupingMergesTracksByAlbumAcrossArtistsAndSortsByDiscAndTrack() throws {
        func albumSong(_ id: String, artist: String, track: Int, disc: String = "1", album: String = "Live") -> Song {
            Song(id: id, title: id, artist: artist, album: album, genre: "Rock", year: "2024",
                 track: track, artworkData: nil, fileName: "\(id).mp3", folder: "", duration: 10,
                 dateAdded: 0, originalName: "\(id).mp3", fileHash: id, extraMetadata: ["disc": disc])
        }
        let songs = [
            albumSong("b", artist: "Artista A", track: 1, disc: "2/2"),
            albumSong("c", artist: "Artista B", track: 1),
            albumSong("a", artist: "Artista A", track: 2),
            albumSong("d", artist: "Artista A", track: 1),
            albumSong("e", artist: "Artista C", track: 1, album: "Studio")
        ]

        let albums = AlbumOrganizer.groups(from: songs)
        XCTAssertEqual(albums.count, 2)
        let live = try XCTUnwrap(albums.first { $0.title == "Live" })
        XCTAssertEqual(live.songs.map(\.id), ["c", "d", "a", "b"])
        XCTAssertEqual(albums.first { $0.title == "Studio" }?.songs.map(\.id), ["e"])
    }

    func testAlbumLookupUsesCurrentAlbumMetadataAndHidesUnassignedAlbums() throws {
        var song = makeSong(id: "album-lookup")
        song.album = "First album"
        var groups = AlbumOrganizer.groups(from: [song])
        XCTAssertEqual(AlbumOrganizer.group(containing: song, in: groups)?.title, "First album")

        song.album = "Updated album"
        groups = AlbumOrganizer.groups(from: [song])
        XCTAssertEqual(AlbumOrganizer.group(containing: song, in: groups)?.title, "Updated album")

        song.album = " \n "
        groups = AlbumOrganizer.groups(from: [song])
        XCTAssertNil(AlbumOrganizer.group(containing: song, in: groups))
    }

    func testPlaybackShufflePreservesSourceAndCurrentSong() {
        let songs = [makeSong(id: "a"), makeSong(id: "b"), makeSong(id: "c"), makeSong(id: "d")]
        let shuffled = PlaybackQueueOrder.shuffled(songs, startingAt: songs[2])
        XCTAssertEqual(shuffled.first?.id, "c")
        XCTAssertEqual(shuffled.count, songs.count)
        XCTAssertEqual(Set(shuffled.map(\.id)), Set(songs.map(\.id)))
        XCTAssertEqual(songs.map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(songs.firstIndex(where: { $0.id == shuffled[0].id }), 2)
    }

    func testShuffleBalancesLargeAndSmallArtists() {
        let major = (0..<300).map { makeSong(id: "major-\($0)", artist: "Major \($0 % 3)") }
        let minor = (0..<100).map { makeSong(id: "minor-\($0)", artist: "Minor \($0)") }
        let songs = major + minor
        var minorCount = 0
        var adjacentMajor = false
        var longMinorRun = false
        for _ in 0..<40 {
            let queue = PlaybackQueueOrder.shuffled(songs, startingAt: major[0])
            XCTAssertEqual(queue.first?.id, major[0].id)
            XCTAssertEqual(queue.count, songs.count)
            XCTAssertEqual(Set(queue.map(\.id)), Set(songs.map(\.id)))
            minorCount += queue.prefix(20).filter { $0.id.hasPrefix("minor-") }.count
            var run = 0
            var previousMajor = false
            for track in queue.prefix(40) {
                let isMajor = track.id.hasPrefix("major-")
                if isMajor && previousMajor { adjacentMajor = true }
                run = isMajor ? 0 : run + 1
                if run >= 5 { longMinorRun = true }
                previousMajor = isMajor
            }
        }
        XCTAssertGreaterThan(minorCount, 300)
        XCTAssertLessThan(minorCount, 590)
        XCTAssertTrue(adjacentMajor)
        XCTAssertTrue(longMinorRun)
    }

    func testPlaybackOrderFollowsPlaylistSortAndKeepsQueueOnlyEntries() {
        let a = makeSong(id: "a", artist: "Z", dateAdded: 2, dateModified: 5)
        let b = makeSong(id: "b", artist: "A", dateAdded: 1, dateModified: 8)
        let c = makeSong(id: "c", artist: "M", dateAdded: 3, dateModified: 1)
        let extra = makeSong(id: "extra")
        let queue = [a, c, extra]
        let artist = SongSorter.sorted([a, b, c], by: .artist, direction: .ascending)
        XCTAssertEqual(PlaybackQueueOrder.reordered(queue, following: artist).map(\.id), ["c", "a", "extra"])
        let modified = SongSorter.sorted([a, b, c], by: .dateModified, direction: .descending)
        XCTAssertEqual(PlaybackQueueOrder.reordered(queue, following: modified).map(\.id), ["a", "c", "extra"])
        XCTAssertEqual(PlaybackQueueOrder.reordered(queue, following: [c, b, a]).map(\.id), ["c", "a", "extra"])
    }

    func testAlbumShufflePreservesEverySongAndSelectedStartingTrack() {
        let songs = (0..<200).map { index in
            makeSong(id: "song-\(index)", title: "Canción \(index)", dateAdded: Double(index))
        }
        let selected = songs[87]
        let shuffled = AlbumOrganizer.playbackOrder(startingAt: selected, in: songs, shuffled: true)

        XCTAssertEqual(shuffled.first?.id, selected.id)
        XCTAssertEqual(shuffled.count, songs.count)
        XCTAssertEqual(Set(shuffled.map(\.id)), Set(songs.map(\.id)))
    }

    func testSortPreferencesAndDatesDecodeLegacyData() throws {
        let legacySettings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"sortMode":"title"}"#.utf8))
        XCTAssertEqual(legacySettings.sortMode, .title)
        XCTAssertEqual(legacySettings.sortDirection, .descending)
        XCTAssertEqual(AppSettings().sortMode, .dateAdded)

        let legacyPlaylistData = Data(#"{"id":"list","name":"Prueba","songIDs":[],"dateCreated":12}"#.utf8)
        let legacyPlaylist = try JSONDecoder().decode(Playlist.self, from: legacyPlaylistData)
        XCTAssertEqual(legacyPlaylist.dateModified, 12)
        XCTAssertEqual(legacyPlaylist.sortMode, .dateAdded)

        var settings = AppSettings()
        settings.sortMode = .artist
        settings.sortDirection = .ascending
        settings.playlistSortMode = .name
        settings.playlistSortDirection = .ascending
        let restoredSettings = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restoredSettings.sortMode, .artist)
        XCTAssertEqual(restoredSettings.sortDirection, .ascending)
        XCTAssertEqual(restoredSettings.playlistSortMode, .name)
        XCTAssertEqual(restoredSettings.playlistSortDirection, .ascending)

        var oldSongJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(makeSong(dateAdded: 12, dateModified: 20))) as? [String: Any]
        )
        oldSongJSON.removeValue(forKey: "dateModified")
        let oldSongData = try JSONSerialization.data(withJSONObject: oldSongJSON)
        let oldSong = try JSONDecoder().decode(Song.self, from: oldSongData)
        XCTAssertEqual(oldSong.dateModified, oldSong.dateAdded)

        let manualPlaylist = Playlist(id: "manual", name: "Manual", artworkData: nil, songIDs: ["a"],
                                      dateCreated: 0, sortMode: .manual, sortDirection: .ascending)
        let decodedManualPlaylist = try JSONDecoder().decode(Playlist.self, from: JSONEncoder().encode(manualPlaylist))
        XCTAssertEqual(decodedManualPlaylist.sortMode, .manual)
        XCTAssertEqual(decodedManualPlaylist.sortDirection, .ascending)
    }

    func testBackupRoundTrip() throws {
        let dir = try tempDirectory()
        let music = dir.appendingPathComponent("Music", isDirectory: true)
        let backups = dir.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        let song = makeSong()
        try Data("audio-bytes".utf8).write(to: song.fileURL(music))
        var library = LibraryData()
        library.songs = [song]
        library.favoriteIDs = [song.id]
        let settings = AppSettings()
        guard let backup = ZIPService.create(library: library, settings: settings, songs: [song],
                                             musicDirectory: music, backupsDirectory: backups) else {
            XCTFail("No se creó el ZIP")
            return
        }
        XCTAssertEqual(backup.songEntries, 1)
        let restored = ZIPService.restore(url: backup.url, musicDirectory: music)
        XCTAssertEqual(restored.library?.songs.first?.title, "Prueba")
        XCTAssertEqual(restored.library?.favoriteIDs, [song.id])
        XCTAssertEqual(restored.songsRestored, 1)
    }

    func testRemovingSongFromPlaylistKeepsLibraryFavoritesAndOtherPlaylists() throws {
        let store = LibraryStore.shared
        let snapshot = store.library
        defer {
            store.library = snapshot
            store.save()
        }

        let songAID = UUID().uuidString
        let songBID = UUID().uuidString
        let firstPlaylistID = UUID().uuidString
        let secondPlaylistID = UUID().uuidString
        let songA = makeSong(fileName: "\(songAID).mp3", id: songAID)
        let songB = makeSong(fileName: "\(songBID).mp3", id: songBID)

        store.library.songs.append(contentsOf: [songA, songB])
        store.library.favoriteIDs.append(songAID)
        store.library.playlists.append(contentsOf: [
            Playlist(id: firstPlaylistID, name: "Primera", artworkData: nil, songIDs: [songAID, songBID], dateCreated: 0),
            Playlist(id: secondPlaylistID, name: "Segunda", artworkData: nil, songIDs: [songAID], dateCreated: 0)
        ])

        store.remove(songID: songAID, fromPlaylist: firstPlaylistID)

        let first = try XCTUnwrap(store.library.playlists.first { $0.id == firstPlaylistID })
        let second = try XCTUnwrap(store.library.playlists.first { $0.id == secondPlaylistID })
        XCTAssertEqual(first.songIDs, [songBID])
        XCTAssertEqual(second.songIDs, [songAID])
        XCTAssertTrue(store.library.favoriteIDs.contains(songAID))
        XCTAssertTrue(store.library.songs.contains { $0.id == songAID })
    }
}

#if targetEnvironment(simulator)
extension RixxMusicTests {
    @MainActor
    func testSingDuringAVPlayerPlayback() async throws {
        let engine = AudioEngine.shared
        for ext in ["mp3","flac"] {
            let source = try XCTUnwrap(Bundle(for:RixxMusicTests.self).url(forResource:"sing",withExtension:ext))
            let id = UUID().uuidString
            let song = makeSong(fileName:id+"."+ext,id:id)
            let url = song.fileURL(LibraryStore.shared.musicDirectory)
            try FileManager.default.copyItem(at:source,to:url)
            defer {
                engine.stop()
                try? FileManager.default.removeItem(at:url)
            }
            engine.play(song:song, context:[song])
            engine.pause()
            let sing = engine.sing
            sing.set(0,1)
            let deadline = Date().addingTimeInterval(420)
            while sing.progress != nil && Date() < deadline {
                try await Task.sleep(nanoseconds:100_000_000)
            }
            guard sing.progress == nil else { return XCTFail("Core ML timed out") }
            XCTAssertNil(sing.error)
            engine.seek(to:0.25)
            engine.play()
            for (v,b) in [(Float(0),Float(1)),(1,0)] {
                let before = engine.progress
                sing.set(v,b)
                let until = Date().addingTimeInterval(10)
                while Date() < until && (!sing.active || sing.changedSamples < 1000 || engine.progress <= before) {
                    try await Task.sleep(nanoseconds:50_000_000)
                }
                print("AVPlayer Sing",ext,v,b,"changed samples",sing.changedSamples,"position",before,engine.progress)
                XCTAssertTrue(engine.sing === sing)
                XCTAssertTrue(sing.active)
                XCTAssertGreaterThan(sing.changedSamples,999)
                XCTAssertGreaterThan(engine.progress,before)
                XCTAssertNil(sing.error)
            }
            engine.pause()
            engine.seek(to:1.5)
            sing.set(1,1)
            engine.play()
            try await Task.sleep(nanoseconds:700_000_000)
            XCTAssertFalse(sing.active)
            XCTAssertGreaterThan(engine.progress,1.5)
        }
    }
}
#endif
