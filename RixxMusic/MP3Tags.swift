import Foundation

// Read bounded ID3 tags without loading the audio payload into memory.
enum MP3Tags {
    struct Tags {
        var text: [String: String] = [:]
        var artwork: Data?
    }
    static func integer(_ bytes: ArraySlice<UInt8>, sync: Bool = false) -> Int {
        bytes.reduce(0) { ($0 << (sync ? 7 : 8)) | Int(sync ? $1 & 127 : $1) }
    }
    static func decode(_ bytes: [UInt8], encoding: UInt8) -> String {
        let enc: String.Encoding
        switch encoding { case 1: enc = .utf16; case 2: enc = .utf16BigEndian; case 3: enc = .utf8; default: enc = .isoLatin1 }
        return (String(bytes: bytes, encoding: enc) ?? "").trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines)).replacingOccurrences(of: "\0", with: " / ")
    }
    static func deunsync(_ b: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []; var i = 0
        while i < b.count { result.append(b[i]); if b[i] == 255 && i+1 < b.count && b[i+1] == 0 { i += 1 }; i += 1 }
        return result
    }
    static func terminator(_ b: [UInt8], start: Int, encoding: UInt8) -> Int? {
        let width = (encoding == 1 || encoding == 2) ? 2 : 1
        var i = start
        while i + width <= b.count { if b[i] == 0 && (width == 1 || b[i+1] == 0) { return i }; i += width }
        return nil
    }
    static func read(_ url: URL) -> Tags {
        var result = Tags()
        guard let f = try? FileHandle(forReadingFrom: url) else { return result }
        defer { try? f.close() }
        let h = Array(f.readData(ofLength: 10))
        if h.count == 10 && Array(h.prefix(3)) == [73,68,51] && (2...4).contains(h[3]) {
            let version = h[3], flags = h[5], length = integer(h[6..<10], sync: true)
            if length <= 32 * 1024 * 1024 && !(version == 2 && flags & 64 != 0) {
                var b = Array(f.readData(ofLength: length))
                if version < 4 && flags & 128 != 0 { b = deunsync(b) }
                var p = 0
                if version >= 3 && flags & 64 != 0 && b.count >= 4 { p = integer(b[0..<4], sync: version == 4) + (version == 3 ? 4 : 0) }
                let header = version == 2 ? 6 : 10, keySize = version == 2 ? 3 : 4
                while p + header <= b.count {
                    let key = String(bytes: b[p..<p+keySize], encoding: .ascii) ?? ""
                    guard !key.isEmpty, key.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }) else { break }
                    let n = integer(b[p+keySize..<p+keySize+(version == 2 ? 3 : 4)], sync: version == 4)
                    let format = version == 2 ? 0 : b[p+9]
                    p += header
                    guard n > 0 && n <= b.count-p else { break }
                    var frame = Array(b[p..<p+n]); p += n
                    if version == 3 && format & 192 != 0 || version == 4 && format & 12 != 0 { continue }
                    if version == 4 && (format & 2 != 0 || flags & 128 != 0) { frame = deunsync(frame) }
                    let skip = version == 3 ? (format & 32 != 0 ? 1 : 0) : version == 4 ? (format & 64 != 0 ? 1 : 0) + (format & 1 != 0 ? 4 : 0) : 0
                    guard frame.count > skip else { continue }; frame = Array(frame.dropFirst(skip))
                    let enc = frame[0], width = enc == 1 || enc == 2 ? 2 : 1
                    if key == "APIC" || key == "PIC" {
                        let typeIndex: Int
                        if key == "PIC" { typeIndex = 4 } else { guard let end = terminator(frame, start: 1, encoding: 0) else { continue }; typeIndex = end+1 }
                        guard typeIndex+1 < frame.count, let end = terminator(frame, start: typeIndex+1, encoding: enc), end+width < frame.count else { continue }
                        if result.artwork == nil || frame[typeIndex] == 3 { result.artwork = Data(frame.dropFirst(end+width)) }
                    } else if key == "TXXX" || key == "TXX" || key == "USLT" || key == "ULT" {
                        let lyric = key == "USLT" || key == "ULT", start = lyric ? 4 : 1
                        guard let end = terminator(frame, start: start, encoding: enc) else { continue }
                        let name = lyric ? "lyrics" : decode(Array(frame[start..<end]), encoding: enc).lowercased()
                        result.text[name] = decode(Array(frame.dropFirst(end+width)), encoding: enc)
                    } else if key.hasPrefix("T") { result.text[key] = decode(Array(frame.dropFirst()), encoding: enc) }
                }
            }
        }
        if let size = try? f.seekToEnd(), size >= 128 {
            try? f.seek(toOffset: size-128)
            let b = Array(f.readData(ofLength: 128))
            if b.count == 128 && Array(b.prefix(3)) == [84,65,71] {
                for (key, range) in [("v1title",3..<33),("v1artist",33..<63),("v1album",63..<93),("v1year",93..<97)] { result.text[key] = decode(Array(b[range]), encoding: 0) }
                if b[125] == 0 && b[126] > 0 { result.text["v1track"] = String(b[126]) }
                let genres = ["Blues","Classic Rock","Country","Dance","Disco","Funk","Grunge","Hip-Hop","Jazz","Metal","New Age","Oldies","Other","Pop","R&B","Rap","Reggae","Rock","Techno","Industrial","Alternative","Ska","Death Metal","Pranks","Soundtrack","Euro-Techno","Ambient","Trip-Hop","Vocal","Jazz+Funk","Fusion","Trance","Classical","Instrumental","Acid","House","Game","Sound Clip","Gospel","Noise","Alternative Rock","Bass","Soul","Punk","Space","Meditative","Instrumental Pop","Instrumental Rock","Ethnic","Gothic","Darkwave","Techno-Industrial","Electronic","Pop-Folk","Eurodance","Dream","Southern Rock","Comedy","Cult","Gangsta","Top 40","Christian Rap","Pop/Funk","Jungle","Native American","Cabaret","New Wave","Psychedelic","Rave","Showtunes","Trailer","Lo-Fi","Tribal","Acid Punk","Acid Jazz","Polka","Retro","Musical","Rock & Roll","Hard Rock"]
                if Int(b[127]) < genres.count { result.text["v1genre"] = genres[Int(b[127])] }
            }
        }
        return result
    }
}
