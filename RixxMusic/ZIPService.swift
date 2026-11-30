import Foundation

/// Copias de seguridad en ZIP sin compresión (método "store"), sin dependencias externas.
enum ZIPService {
    struct BackupResult {
        var url: URL
        var songEntries: Int
    }

    static func create(library: LibraryData, settings: AppSettings, songs: [Song], musicDirectory: URL, backupsDirectory: URL, artworkDirectory: URL? = nil) -> BackupResult? {
        try? FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = backupsDirectory.appendingPathComponent("RixxMusic-\(formatter.string(from: Date())).zip")
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = FileHandle(forWritingAtPath: url.path) else { return nil }
        defer { try? handle.close() }

        var entries: [(name: String, crc: UInt32, size: UInt32, offset: UInt32)] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        func addBytes(name: String, data: Data) {
            let offset = UInt32(handle.offsetInFile)
            handle.write(Data(zipLocalHeader(name: name, size: UInt32(data.count), crc: crc32(data))))
            handle.write(data)
            entries.append((name, crc32(data), UInt32(data.count), offset))
        }

        func addFile(name: String, fileURL: URL) {
            guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return }
            addBytes(name: name, data: data)
        }

        if let libData = try? encoder.encode(library) { addBytes(name: "library.json", data: libData) }
        if let setData = try? encoder.encode(settings) { addBytes(name: "settings.json", data: setData) }
        for song in songs {
            addFile(name: "music/\(song.fileName)", fileURL: song.fileURL(musicDirectory))
        }
        if let artworkDirectory, FileManager.default.fileExists(atPath: artworkDirectory.path),
           let artFiles = try? FileManager.default.contentsOfDirectory(at: artworkDirectory, includingPropertiesForKeys: nil) {
            for file in artFiles where file.isFileURL {
                addFile(name: "artwork/\(file.lastPathComponent)", fileURL: file)
            }
        }

        let centralStart = UInt32(handle.offsetInFile)
        var central = Data()
        for entry in entries {
            central.append(zipCentralHeader(name: entry.name, size: entry.size, crc: entry.crc, offset: entry.offset))
        }
        handle.write(central)
        var end = Data()
        appendU32(0x06054b50, to: &end)
        appendU16(0, to: &end)
        appendU16(0, to: &end)
        appendU16(UInt16(entries.count), to: &end)
        appendU16(UInt16(entries.count), to: &end)
        appendU32(UInt32(central.count), to: &end)
        appendU32(centralStart, to: &end)
        appendU16(0, to: &end)
        handle.write(end)
        return BackupResult(url: url, songEntries: max(0, entries.count - 2))
    }

    struct RestoreResult {
        var library: LibraryData?
        var settings: AppSettings?
        var songsRestored: Int
    }

    static func restore(url: URL, musicDirectory: URL, artworkDirectory: URL? = nil) -> RestoreResult {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return RestoreResult(songsRestored: 0)
        }
        let files = readEntries(data)
        let decoder = JSONDecoder()
        var result = RestoreResult(songsRestored: 0)
        if let lib = files["library.json"], let value = try? decoder.decode(LibraryData.self, from: lib) { result.library = value }
        if let set = files["settings.json"], let value = try? decoder.decode(AppSettings.self, from: set) { result.settings = value }
        try? FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        if let artworkDirectory { try? FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true) }
        for (name, content) in files where name.hasPrefix("music/") {
            let fileName = String(name.dropFirst("music/".count))
            guard !fileName.isEmpty, fileName != "." && fileName != ".." else { continue }
            let target = musicDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: target.path) {
                let alt = musicDirectory.appendingPathComponent("restored-\(UUID().uuidString)-\(fileName)")
                try? content.write(to: alt)
            } else {
                try? content.write(to: target)
            }
            result.songsRestored += 1
        }
        if let artworkDirectory {
            for (name, content) in files where name.hasPrefix("artwork/") {
                let fileName = String(name.dropFirst("artwork/".count))
                guard !fileName.isEmpty else { continue }
                let target = artworkDirectory.appendingPathComponent(fileName)
                try? content.write(to: target, options: .atomic)
            }
        }
        return result
    }

    private static func readEntries(_ data: Data) -> [String: Data] {
        var eocd: Int?
        let lowerBound = max(0, data.count - 66000)
        if data.count >= 22 {
            for i in stride(from: data.count - 22, through: lowerBound, by: -1) {
                if readU32(data, i) == 0x06054b50 { eocd = i; break }
            }
        }
        guard let end = eocd, end + 22 <= data.count else { return [:] }
        let count = Int(readU16(data, end + 10))
        var pos = Int(readU32(data, end + 16))
        var out: [String: Data] = [:]
        for _ in 0..<count where pos + 46 <= data.count {
            guard readU32(data, pos) == 0x02014b50 else { break }
            let nameLen = Int(readU16(data, pos + 28))
            let extraLen = Int(readU16(data, pos + 30))
            let commentLen = Int(readU16(data, pos + 32))
            let localOffset = Int(readU32(data, pos + 42))
            guard pos + 46 + nameLen <= data.count else { break }
            let name = String(data: data[pos + 46 ..< pos + 46 + nameLen], encoding: .utf8) ?? ""
            let size = Int(readU32(data, pos + 24))
            if localOffset + 30 <= data.count, readU32(data, localOffset) == 0x04034b50 {
                let localName = Int(readU16(data, localOffset + 26))
                let localExtra = Int(readU16(data, localOffset + 28))
                let start = localOffset + 30 + localName + localExtra
                if start + size <= data.count { out[name] = data.subdata(in: start ..< start + size) }
            }
            pos += 46 + nameLen + extraLen + commentLen
        }
        return out
    }

    private static func zipLocalHeader(name: String, size: UInt32, crc: UInt32) -> Data {
        var d = Data()
        appendU32(0x04034b50, to: &d)
        appendU16(20, to: &d) // version
        appendU16(0, to: &d)  // flags
        appendU16(0, to: &d)  // stored
        appendU16(0, to: &d)  // time
        appendU16(0, to: &d)  // date
        appendU32(crc, to: &d)
        appendU32(size, to: &d)
        appendU32(size, to: &d)
        appendU16(UInt16(name.utf8.count), to: &d)
        appendU16(0, to: &d)
        d.append(contentsOf: Array(name.utf8))
        return d
    }

    private static func zipCentralHeader(name: String, size: UInt32, crc: UInt32, offset: UInt32) -> Data {
        var d = Data()
        appendU32(0x02014b50, to: &d)
        appendU16(20, to: &d)
        appendU16(20, to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU32(crc, to: &d)
        appendU32(size, to: &d)
        appendU32(size, to: &d)
        appendU16(UInt16(name.utf8.count), to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU16(0, to: &d)
        appendU32(0, to: &d)
        appendU32(offset, to: &d)
        d.append(contentsOf: Array(name.utf8))
        return d
    }

    private static func appendU16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8(value >> 8))
    }

    private static func appendU32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8((value >> 24) & 0xff))
    }

    private static func readU16(_ data: Data, _ pos: Int) -> UInt16 {
        UInt16(data[pos]) | UInt16(data[pos + 1]) << 8
    }

    private static func readU32(_ data: Data, _ pos: Int) -> UInt32 {
        UInt32(data[pos]) | UInt32(data[pos + 1]) << 8 | UInt32(data[pos + 2]) << 16 | UInt32(data[pos + 3]) << 24
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 != 0 ? 0xedb88320 : 0) }
        }
        return crc ^ 0xffffffff
    }
}
