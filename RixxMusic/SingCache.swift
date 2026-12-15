import AVFoundation
import CryptoKit

enum SingCache {
    static let queue = DispatchQueue(label: "music.sing", qos: .utility)
    static let limit = 512 * 1024 * 1024

    static func prepare(_ url: URL, cancelled: () -> Bool, progress: (Double) -> Void) throws -> Data {
        guard #available(iOS 18, macOS 15, *),
              let modelURL = Bundle.main.url(forResource:"Sing", withExtension:"mlmodelc")
        else { throw SingError.model }
        let fm = FileManager.default
        let dir = try fm.url(for:.cachesDirectory, in:.userDomainMask, appropriateFor:nil, create:true)
            .appendingPathComponent("Sing-v1", isDirectory:true)
        try fm.createDirectory(at:dir, withIntermediateDirectories:true)
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
        let key = url.path + String(info.fileSize ?? 0) + String(info.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let name = SHA256.hash(data:Data(key.utf8)).map { String(format:"%02x",$0) }.joined()
        let file = dir.appendingPathComponent(name)
        if let data = try? Data(contentsOf:file, options:.alwaysMapped), data.count > 0, data.count % 8 == 0 {
            try? fm.setAttributes([.modificationDate:Date()], ofItemAtPath:file.path)
            return data
        }
        let asset = AVURLAsset(url:url)
        let seconds = asset.duration.seconds
        guard seconds.isFinite, seconds > 0, let track = asset.tracks(withMediaType:.audio).first else { throw SingError.audio }
        let budget = min(limit,Int(min(2000,seconds+2)*44100)*8)
        guard seconds*352800 <= Double(limit) else { throw SingError.space }
        let files = try fm.contentsOfDirectory(at:dir, includingPropertiesForKeys:[.contentModificationDateKey,.fileSizeKey])
        var used = budget
        let entries = try files.map { ($0, try $0.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey])) }
        for (path,attr) in entries.sorted(by:{ ($0.1.contentModificationDate ?? .distantPast) > ($1.1.contentModificationDate ?? .distantPast) }) {
            let size = attr.fileSize ?? 0
            if used+size > limit || path.pathExtension == "part" { try fm.removeItem(at:path) }
            else { used += size }
        }
        let temp = file.appendingPathExtension("part")
        guard fm.createFile(atPath:temp.path, contents:nil) else { throw SingError.space }
        defer { try? fm.removeItem(at:temp) }
        let handle = try FileHandle(forWritingTo:temp)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track, outputSettings:[
            AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:44100, AVNumberOfChannelsKey:2,
            AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true, AVLinearPCMIsNonInterleaved:false])
        guard reader.canAdd(output) else { throw SingError.audio }
        reader.add(output)
        guard reader.startReading() else { throw SingError.audio }
        defer { reader.cancelReading() }
        let model = try SingModel(url:modelURL)
        let n = SingModel.length, overlap = 22050
        var pcm = [Float](), tail = [Float](), written = 0
        var eof = false
        while !eof || !pcm.isEmpty {
            if cancelled() { throw CancellationError() }
            try autoreleasepool {
                while !eof && pcm.count <= 2*n {
                    guard let sample = output.copyNextSampleBuffer() else {
                        guard reader.status == .completed else { throw reader.error ?? SingError.audio }
                        eof = true
                        break
                    }
                    guard let block = CMSampleBufferGetDataBuffer(sample) else { throw SingError.audio }
                    let size = CMBlockBufferGetDataLength(block)
                    guard size > 0, size%8 == 0 else { throw SingError.audio }
                    let old = pcm.count
                    pcm.append(contentsOf:repeatElement(0,count:size/4))
                    let status = pcm.withUnsafeMutableBytes {
                        CMBlockBufferCopyDataBytes(block, atOffset:0, dataLength:size, destination:$0.baseAddress!.advanced(by:old*4))
                    }
                    guard status == noErr else { throw SingError.audio }
                }
                let count = min(n,pcm.count/2)
                guard count > 0 else { throw SingError.audio }
                var input = Array(pcm.prefix(n*2))
                input.append(contentsOf:repeatElement(0,count:(n-count)*2))
                var voice = try model.vocals(input)
                for i in tail.indices {
                    let t = Float(i/2)/Float(overlap)
                    voice[i] = tail[i]*(1-t)+voice[i]*t
                }
                let advance = eof ? count : n-overlap
                written += advance
                guard written*8 <= budget else { throw SingError.space }
                try voice.withUnsafeBytes { try handle.write(contentsOf:Data($0.prefix(advance*8))) }
                tail = Array(voice.suffix(overlap*2))
                pcm.removeFirst(advance*2)
                progress(min(0.999,Double(written)/44100/seconds))
            }
        }
        try handle.close()
        guard written > 0 else { throw SingError.audio }
        try fm.moveItem(at:temp,to:file)
        return try Data(contentsOf:file,options:.alwaysMapped)
    }
}
