import Foundation

/// Writes ID3v2.4 tags at the beginning of an MP3 without touching audio frames.
/// The audio payload is preserved byte-for-byte after the tag.
enum ID3TagWriter {
    static func write(url: URL, song: Song, inPlace: Bool = false) throws -> MP3Tags.Tags {
        let fm = FileManager.default
        let original: Data
        do {
            original = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ID3TagWriterError.readFailed(url, error)
        }

        let audio = stripExistingID3(original)
        guard !audio.isEmpty else { throw ID3TagWriterError.invalidAudio(url) }

        var frames = Data()
        appendText(&frames, id: "TIT2", value: song.title)
        appendText(&frames, id: "TPE1", value: song.artist)
        appendText(&frames, id: "TALB", value: song.album)
        appendText(&frames, id: "TCON", value: song.genre)
        if !song.year.isEmpty { appendText(&frames, id: "TDRC", value: song.year) }
        if song.track > 0 { appendText(&frames, id: "TRCK", value: String(song.track)) }

        let extra = song.extraMetadata ?? [:]
        let existing = Set(["TIT2", "TPE1", "TALB", "TCON", "TDRC", "TYER", "TRCK", "TXXX", "APIC", "USLT"])
        let generatedFields = Set([
            "albumArtist", "composer", "disc", "featuring", "lyrics",
            "feat", "featured artist", "featuredartist"
        ])
        for (key, value) in extra.sorted(by: { $0.key < $1.key }) {
            let isTextFrame = key.count == 4 && key.hasPrefix("T") && key == key.uppercased()
            if isTextFrame {
                if !existing.contains(key) { appendText(&frames, id: key, value: value) }
            } else if !generatedFields.contains(key) && !key.hasPrefix("v1") {
                appendUserText(&frames, description: key, value: value)
            }
        }
        for (key, id) in [("albumArtist", "TPE2"), ("composer", "TCOM"), ("disc", "TPOS")] where extra[id] == nil {
            appendText(&frames, id: id, value: extra[key] ?? "")
        }
        if let feat = extra["featuring"], !feat.isEmpty {
            var payload = Data([3])
            payload.append(Data("featuring".utf8))
            payload.append(0)
            payload.append(Data(feat.utf8))
            appendFrame(&frames, id: "TXXX", payload: payload)
        }
        if let lyrics = extra["lyrics"], !lyrics.isEmpty {
            var payload = Data([3, 0x65, 0x6E, 0x67, 0]) // UTF-8, eng, empty descriptor
            payload.append(Data(lyrics.utf8))
            appendFrame(&frames, id: "USLT", payload: payload)
        }
        if let art = song.artworkData { appendPicture(&frames, data: art) }

        var result = audio
        if !frames.isEmpty {
            var tag = Data()
            tag.append(contentsOf: Array("ID3".utf8))
            tag.append(4)   // ID3v2.4
            tag.append(0)   // revision
            tag.append(0)   // flags
            tag.append(contentsOf: synchsafe(frames.count))
            tag.append(frames)
            result = tag + audio
        }

        if inPlace {
            // Security-scoped files from the Files app must be modified in place.
            // Replacing them with a temp file only changes the app's sandbox copy.
            do {
                try result.write(to: url)
            } catch {
                throw ID3TagWriterError.writeFailed(url, error)
            }
        } else {
            // Atomic write for files owned by the app's Music directory.
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".rixx_id3_\(UUID().uuidString).tmp")
            do {
                try result.write(to: tmp, options: .atomic)
                if fm.fileExists(atPath: url.path) {
                    _ = try fm.replaceItemAt(url, withItemAt: tmp, backupItemName: nil, options: .usingNewMetadataOnly)
                } else {
                    try fm.moveItem(at: tmp, to: url)
                }
            } catch {
                try? fm.removeItem(at: tmp)
                do {
                    try result.write(to: url, options: .atomic)
                } catch {
                    throw ID3TagWriterError.writeFailed(url, error)
                }
            }
        }

        // Independent verification: read back from disk.
        let savedTags = MP3Tags.read(url)
        let expectedFrames: [(String, String?)] = [
            ("TIT2", song.title.isEmpty ? nil : song.title),
            ("TPE1", song.artist.isEmpty ? nil : song.artist),
            ("TALB", song.album.isEmpty ? nil : song.album),
            ("TCON", song.genre.isEmpty ? nil : song.genre),
            ("TDRC", song.year.isEmpty ? nil : song.year),
            ("TRCK", song.track > 0 ? String(song.track) : nil)
        ]
        for (frame, expected) in expectedFrames where savedTags.text[frame] != expected {
            throw ID3TagWriterError.verificationFailed(url, frame)
        }
        if let art = song.artworkData, !art.isEmpty, savedTags.artwork != art {
            throw ID3TagWriterError.verificationFailed(url, "APIC")
        }
        return savedTags
    }

    private static func stripExistingID3(_ data: Data) -> Data {
        var start = 0
        var end = data.count
        if data.count >= 10, String(data: data.prefix(3), encoding: .ascii) == "ID3" {
            let size = Int(data[6]) << 21 | Int(data[7]) << 14 | Int(data[8]) << 7 | Int(data[9])
            let flags = data[5]
            let footer = (flags & 0x10) != 0 ? 10 : 0
            start = min(10 + size + footer, data.count)
        }
        if end - start >= 128, String(data: data[(end - 128)..<end].prefix(3), encoding: .ascii) == "TAG" {
            end -= 128
        }
        guard start < end else { return Data() }
        return data.subdata(in: start..<end)
    }

    private static func appendText(_ target: inout Data, id: String, value: String) {
        guard !value.isEmpty else { return }
        var payload = Data([3])
        payload.append(contentsOf: Array(value.utf8))
        appendFrame(&target, id: id, payload: payload)
    }

    private static func appendUserText(_ target: inout Data, description: String, value: String) {
        guard !description.isEmpty, !value.isEmpty else { return }
        var payload = Data([3])
        payload.append(contentsOf: Array(description.utf8))
        payload.append(0)
        payload.append(contentsOf: Array(value.utf8))
        appendFrame(&target, id: "TXXX", payload: payload)
    }

    private static func appendPicture(_ target: inout Data, data image: Data) {
        var payload = Data([3])
        payload.append(contentsOf: Array((image.starts(with: [137, 80, 78, 71]) ? "image/png" : "image/jpeg").utf8))
        payload.append(0)
        payload.append(3) // front cover
        payload.append(0) // empty description terminator
        payload.append(image)
        appendFrame(&target, id: "APIC", payload: payload)
    }

    private static func appendFrame(_ target: inout Data, id: String, payload: Data) {
        guard id.utf8.count == 4 else { return }
        target.append(contentsOf: Array(id.utf8))
        target.append(contentsOf: synchsafe(payload.count))
        target.append(contentsOf: [0, 0])
        target.append(payload)
    }

    private static func synchsafe(_ value: Int) -> [UInt8] {
        let v = UInt32(max(0, value))
        return [UInt8((v >> 21) & 0x7f), UInt8((v >> 14) & 0x7f), UInt8((v >> 7) & 0x7f), UInt8(v & 0x7f)]
    }
}

enum ID3TagWriterError: LocalizedError {
    case readFailed(URL, Error)
    case writeFailed(URL, Error)
    case invalidAudio(URL)
    case verificationFailed(URL, String)

    var errorDescription: String? {
        switch self {
        case .readFailed(let url, let error):
            return "\(L("metadata_read_error")) \(url.lastPathComponent): \(error.localizedDescription)"
        case .writeFailed(let url, let error):
            return "\(L("metadata_write_error")) \(url.lastPathComponent): \(error.localizedDescription)"
        case .invalidAudio(let url):
            return "\(L("metadata_invalid_mp3")) \(url.lastPathComponent)"
        case .verificationFailed(let url, let frame):
            return "\(L("metadata_verification_failed")) \(url.lastPathComponent) (\(frame))"
        }
    }
}
