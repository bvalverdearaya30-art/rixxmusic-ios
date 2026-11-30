import Foundation
func sync(_ n: Int) -> [UInt8] { [UInt8((n >> 21)&127),UInt8((n >> 14)&127),UInt8((n >> 7)&127),UInt8(n&127)] }
func frame(_ id: String, _ body: [UInt8], _ v: Int) -> [UInt8] {
    let n = body.count
    let size: [UInt8] = v == 2 ? [UInt8(n >> 16),UInt8((n >> 8)&255),UInt8(n&255)] : v == 4 ? sync(n) : [0,0,UInt8(n >> 8),UInt8(n&255)]
    return Array(id.utf8) + size + (v == 2 ? [] : [0,0]) + body
}
let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
defer { try? FileManager.default.removeItem(at: url) }
for v in 2...4 {
    let title = v == 2 ? "TT2" : "TIT2", artist = v == 2 ? "TP1" : "TPE1"
    let body = frame(title,[3]+Array("Canción de amor".utf8),v) + frame(artist,[1]+Array("Beyoncé".data(using:.utf16)!),v)
    try Data([73,68,51,UInt8(v),0,0]+sync(body.count)+body).write(to:url)
    let tags = MP3Tags.read(url)
    precondition(tags.text[title] == "Canción de amor")
    precondition(tags.text[artist] == "Beyoncé")
    print("ID3v2.\(v): OK")
}
var v1 = Array(repeating: UInt8(0),count:128); v1.replaceSubrange(0..<3,with:[84,65,71]); v1.replaceSubrange(3..<8,with:Array("Title".utf8)); v1[126]=7; v1[127]=13
try Data(v1).write(to:url)
let tags = MP3Tags.read(url); precondition(tags.text["v1title"] == "Title" && tags.text["v1track"] == "7" && tags.text["v1genre"] == "Pop")
print("ID3v1: OK")
