import Foundation

/// Escribe etiquetas ID3v2.4 al principio de un MP3 sin tocar los fotogramas de audio.
enum ID3TagWriter {
    static func write(url: URL, song: Song) -> Bool {
        guard let original = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        let audio = stripExistingID3(original)
        var frames = Data()
        appendText(&frames, id: "TIT2", value: song.title)
        appendText(&frames, id: "TPE1", value: song.artist)
        appendText(&frames, id: "TALB", value: song.album)
        appendText(&frames, id: "TCON", value: song.genre)
        if !song.year.isEmpty { appendText(&frames, id: "TDRC", value: song.year) }
        if song.track > 0 { appendText(&frames, id: "TRCK", value: String(song.track)) }
        if let art = song.artworkData { appendPicture(&frames, data: art) }

        guard !frames.isEmpty else { return true }
        var tag = Data()
        tag.append(contentsOf: Array("ID3".utf8))
        tag.append(4)   // ID3v2.4
        tag.append(0)   // flags
        tag.append(contentsOf: synchsafe(frames.count))
        tag.append(frames)
        let result = tag + audio
        do {
            try result.write(to: url, options: .atomic)
            return true
        } catch { return false }
    }

    private static func stripExistingID3(_ data: Data) -> Data {
        guard data.count >= 10, String(data: data.prefix(3), encoding: .ascii) == "ID3" else { return data }
        let size = Int(data[6]) << 21 | Int(data[7]) << 14 | Int(data[8]) << 7 | Int(data[9])
        let footer = data[5] & 0x10 != 0 ? 10 : 0
        let skip = min(10 + size + footer, data.count)
        return data.subdata(in: skip..<data.count)
    }

    private static func appendText(_ target: inout Data, id: String, value: String) {
        guard !value.isEmpty else { return }
        var payload = Data([3])
        payload.append(contentsOf: Array(value.utf8))
        appendFrame(&target, id: id, payload: payload)
    }

    private static func appendPicture(_ target: inout Data, data image: Data) {
        var payload = Data([3])
        payload.append(contentsOf: Array("image/jpeg".utf8))
        payload.append(0)
        payload.append(3) // front cover
        payload.append(0) // empty description terminator
        payload.append(image)
        appendFrame(&target, id: "APIC", payload: payload)
    }

    private static func appendFrame(_ target: inout Data, id: String, payload: Data) {
        guard id.utf8.count == 4 else { return }
        target.append(contentsOf: Array(id.utf8))
        var size = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &size) { target.append(contentsOf: $0) }
        target.append(contentsOf: [0, 0])
        target.append(payload)
    }

    private static func synchsafe(_ value: Int) -> [UInt8] {
        let v = UInt32(value)
        return [UInt8((v >> 21) & 0x7f), UInt8((v >> 14) & 0x7f), UInt8((v >> 7) & 0x7f), UInt8(v & 0x7f)]
    }
}
