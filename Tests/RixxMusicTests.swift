import XCTest
import Foundation
@testable import RixxMusic

final class RixxMusicTests: XCTestCase {
    private func makeSong(fileName: String = "sample.mp3") -> Song {
        Song(id: "test-1", title: "Prueba", artist: "Artista", album: "Álbum",
             genre: "Pop", year: "2024", track: 3,
             artworkData: Data([0xff, 0xd8, 0xff, 0xd9]),
             fileName: fileName, folder: "Pruebas", duration: 12,
             dateAdded: 0, originalName: fileName, fileHash: "hash")
    }

    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testID3WriterPreservesAudioAndWritesFrames() throws {
        let dir = try tempDirectory()
        let url = dir.appendingPathComponent("song.mp3")
        let audio = Data([0x01, 0x02, 0x03, 0x04])
        try audio.write(to: url)
        XCTAssertTrue(ID3TagWriter.write(url: url, song: makeSong()))
        let tagged = try Data(contentsOf: url)
        XCTAssertEqual(String(data: tagged.prefix(3), encoding: .ascii), "ID3")
        XCTAssertNotNil(tagged.range(of: Data("TIT2".utf8)))
        XCTAssertNotNil(tagged.range(of: Data("TPE1".utf8)))
        XCTAssertNotNil(tagged.range(of: Data("APIC".utf8)))
        XCTAssertEqual(tagged.suffix(audio.count), audio)
    }

    func testFLACReaderParsesVorbisComments() throws {
        var comment = Data()
        func le32(_ value: UInt32, into data: inout Data) {
            data.append(UInt8(value & 0xff))
            data.append(UInt8((value >> 8) & 0xff))
            data.append(UInt8((value >> 16) & 0xff))
            data.append(UInt8((value >> 24) & 0xff))
        }
        let entries = ["TITLE=Prueba FLAC", "ARTIST=Artista FLAC"]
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
}
