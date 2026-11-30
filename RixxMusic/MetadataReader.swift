import Foundation
import AVFoundation

struct ExtractedMetadata {
    var title = ""
    var artist = ""
    var album = ""
    var genre = ""
    var year = ""
    var track = 0
    var artwork: Data?
    var duration: Double = 0
    var extra: [String: String] = [:]
}

enum MetadataReader {
    static func extract(url: URL) -> ExtractedMetadata {
        var result = ExtractedMetadata()
        let asset = AVAsset(url: url)
        result.duration = asset.duration.seconds.isFinite ? asset.duration.seconds : 0

        for item in asset.commonMetadata {
            let key = (item.identifier?.rawValue ?? "").lowercased()
            let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if key == "aart" || key.contains("albumartist") || key.contains("album artist") {
                if !value.isEmpty { result.extra["albumArtist"] = value }
            }
            else if key.contains("title"), result.title.isEmpty { result.title = value }
            else if key.contains("artist"), result.artist.isEmpty { result.artist = value }
            else if key.contains("album"), result.album.isEmpty { result.album = value }
            else if key.contains("genre"), result.genre.isEmpty { result.genre = value }
            else if (key.contains("year") || key.contains("date")), result.year.isEmpty { result.year = value }
            else if key.contains("track"), result.track == 0 {
                result.track = Int(value.split(separator: "/").first ?? "") ?? 0
            }
            else if key.contains("disc") || key.contains("disk"), !value.isEmpty { result.extra["disc"] = value }

            if key.contains("artwork") {
                if let data = item.dataValue { result.artwork = data }
                else if let data = item.value as? Data { result.artwork = data }
            }
        }

        for item in asset.metadata(forFormat: .iTunesMetadata) {
            let key = (item.identifier?.rawValue ?? "").lowercased()
            let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if (key == "©gen" || key.contains("genre")), result.genre.isEmpty { result.genre = value }
            if (key == "©day" || key.contains("year") || key.contains("date")), result.year.isEmpty { result.year = value }
            if key == "aart" || key.contains("albumartist") || key.contains("album artist"), !value.isEmpty {
                result.extra["albumArtist"] = value
            }
            if (key == "trkn" || key.contains("track")), result.track == 0 {
                if let data = item.dataValue, data.count >= 8 {
                    let n = data[2...3].reduce(0) { ($0 << 8) | Int($1) }
                    result.track = n
                } else { result.track = Int(value.split(separator: "/").first ?? "") ?? 0 }
            }
            if key == "disk" || key.contains("disc") {
                if let data = item.dataValue, data.count >= 4 {
                    let n = data[2...3].reduce(0) { ($0 << 8) | Int($1) }
                    if n > 0 { result.extra["disc"] = String(n) }
                } else if !value.isEmpty {
                    result.extra["disc"] = value
                }
            }
            if key.contains("albumartist"), !value.isEmpty { result.extra["albumArtist"] = value }
        }

        if url.pathExtension.lowercased() == "flac" ||
            result.artwork == nil || result.title.isEmpty || result.artist.isEmpty || result.album.isEmpty {
            if let flac = FLACReader.read(url: url) {
                if result.title.isEmpty { result.title = flac.title }
                if result.artist.isEmpty { result.artist = flac.artist }
                if result.album.isEmpty { result.album = flac.album }
                if result.genre.isEmpty { result.genre = flac.genre }
                if result.year.isEmpty { result.year = flac.year }
                if result.track == 0 { result.track = flac.track }
                if result.artwork == nil { result.artwork = flac.artwork }
                if !flac.albumArtist.isEmpty { result.extra["albumArtist"] = flac.albumArtist }
                if !flac.disc.isEmpty { result.extra["disc"] = flac.disc }
            }
        }
        if url.pathExtension.lowercased() == "mp3" {
            let tags = MP3Tags.read(url)
            func first(_ keys: String...) -> String { keys.compactMap { tags.text[$0] }.first { !$0.isEmpty } ?? "" }
            func prefer(_ new: String, _ old: String) -> String { new.isEmpty ? old : new }
            result.title = prefer(first("TIT2", "TT2", "v1title"), result.title)
            result.artist = prefer(first("TPE1", "TP1", "v1artist"), result.artist)
            result.album = prefer(first("TALB", "TAL", "v1album"), result.album)
            result.genre = prefer(first("TCON", "TCO", "v1genre"), result.genre)
            result.year = prefer(first("TDRC", "TYER", "TYE", "v1year"), result.year)
            result.track = Int(first("TRCK", "TRK", "v1track").split(separator: "/").first ?? "") ?? result.track
            result.artwork = tags.artwork ?? result.artwork
            result.extra = tags.text
            for (label, value) in [("albumArtist", first("TPE2", "TP2")), ("composer", first("TCOM", "TCM")), ("disc", first("TPOS", "TPA")), ("featuring", first("featuring", "feat", "featured artist", "featuredartist"))] where !value.isEmpty { result.extra[label] = value }
        }
        return result
    }
}

struct FLACMetadata {
    var title = ""
    var artist = ""
    var album = ""
    var genre = ""
    var year = ""
    var track = 0
    var albumArtist = ""
    var disc = ""
    var artwork: Data?
}

enum FLACReader {
    static func read(url: URL) -> FLACMetadata? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 8,
              String(data: data.prefix(4), encoding: .ascii) == "fLaC" else { return nil }
        var meta = FLACMetadata()
        var offset = 4
        while offset + 4 <= data.count {
            let header = data[offset]
            let last = header & 0x80 != 0
            let type = Int(header & 0x7f)
            let length = Int(data[offset + 1]) << 16 | Int(data[offset + 2]) << 8 | Int(data[offset + 3])
            offset += 4
            guard offset + length <= data.count else { break }
            let block = Data(data[offset..<(offset + length)])
            if type == 4 { parseComments(block, into: &meta) }
            if type == 6, meta.artwork == nil { meta.artwork = parsePicture(block) }
            offset += length
            if last { break }
        }
        return meta
    }

    private static func parseComments(_ block: Data, into meta: inout FLACMetadata) {
        var pos = 0
        guard let vendorLen = readLE32(block, &pos) else { return }
        pos += Int(vendorLen)
        guard let count = readLE32(block, &pos) else { return }
        for _ in 0..<min(Int(count), 200) {
            guard let len = readLE32(block, &pos), pos + Int(len) <= block.count else { break }
            guard let entry = String(data: block[pos..<(pos + Int(len))], encoding: .utf8) else { break }
            pos += Int(len)
            let parts = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).lowercased()
            let value = String(parts[1])
            switch key {
            case "title": if meta.title.isEmpty { meta.title = value }
            case "artist": if meta.artist.isEmpty { meta.artist = value }
            case "album": if meta.album.isEmpty { meta.album = value }
            case "genre": if meta.genre.isEmpty { meta.genre = value }
            case "date", "year": if meta.year.isEmpty { meta.year = value }
            case "tracknumber", "track": if meta.track == 0 { meta.track = Int(value.split(separator: "/").first ?? "") ?? 0 }
            case "albumartist", "album artist": if meta.albumArtist.isEmpty { meta.albumArtist = value }
            case "discnumber", "disc": if meta.disc.isEmpty { meta.disc = value }
            default: break
            }
        }
    }

    private static func parsePicture(_ block: Data) -> Data? {
        var pos = 0
        guard let _ = readLE32(block, &pos) else { return nil }
        guard let mimeLen = readLE32(block, &pos), pos + Int(mimeLen) <= block.count else { return nil }
        pos += Int(mimeLen)
        guard let descLen = readLE32(block, &pos), pos + Int(descLen) <= block.count else { return nil }
        pos += Int(descLen)
        pos += 16
        guard let imageLen = readLE32(block, &pos), pos + Int(imageLen) <= block.count else { return nil }
        return block[pos..<(pos + Int(imageLen))]
    }

    private static func readLE32(_ data: Data, _ pos: inout Int) -> UInt32? {
        guard pos + 4 <= data.count else { return nil }
        let value = UInt32(data[pos]) | UInt32(data[pos + 1]) << 8 | UInt32(data[pos + 2]) << 16 | UInt32(data[pos + 3]) << 24
        pos += 4
        return value
    }
}
