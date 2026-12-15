import AVFoundation
import CryptoKit

enum SingCache {
    static let queue = DispatchQueue(label: "music.sing", qos: .utility)
    static let limit = 512 * 1024 * 1024
    static let margin = 22050
    static let stride = SingModel.length - 2*margin
    static let blend = 4410

    // Each independent window includes context on both sides. A seek can
    // promote any window without processing the intervening minutes first.
    static func prepare(_ url: URL, position: () -> Double, cancelled: () -> Bool,
                        publish: (Int, Data, Double) -> Void) throws {
        guard #available(iOS 18, macOS 15, *),
              let modelURL = Bundle.main.url(forResource:"Sing", withExtension:"mlmodelc")
        else { throw SingError.model }
        let fm = FileManager.default
        let dir = try fm.url(for:.cachesDirectory, in:.userDomainMask, appropriateFor:nil, create:true)
            .appendingPathComponent("Sing-v2", isDirectory:true)
        try fm.createDirectory(at:dir, withIntermediateDirectories:true)
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
        let key = url.lastPathComponent + String(info.fileSize ?? 0) + String(info.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let name = SHA256.hash(data:Data(key.utf8)).map { String(format:"%02x",$0) }.joined()
        let asset = AVURLAsset(url:url)
        let seconds = asset.duration.seconds
        guard seconds.isFinite, seconds > 0, let track = asset.tracks(withMediaType:.audio).first else { throw SingError.audio }
        let bytes = 8*(stride+blend)
        guard seconds < 2000 else { throw SingError.space }
        let count = Int(ceil(seconds*44100/Double(stride)))
        guard count*bytes <= limit else { throw SingError.space }
        var used = count*bytes
        let files = try fm.contentsOfDirectory(at:dir, includingPropertiesForKeys:[.contentModificationDateKey,.fileSizeKey])
        let entries = try files.filter { !$0.lastPathComponent.hasPrefix(name) }.map {
            ($0, try $0.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]))
        }
        for (path,attr) in entries.sorted(by:{ ($0.1.contentModificationDate ?? .distantPast) > ($1.1.contentModificationDate ?? .distantPast) }) {
            let size = attr.fileSize ?? 0
            if used+size > limit { try fm.removeItem(at:path) }
            else { used += size }
        }
        var model: SingModel?
        var pending = Set(0..<count)
        func preferred() -> Int {
            let time = position()
            let index = Int(max(0,min(seconds,time.isFinite ? time : 0))*44100)/stride
            return pending.filter { $0 >= index }.min() ?? pending.min()!
        }
        func file(_ i:Int) -> URL { dir.appendingPathComponent(name+"-\(i)") }
        func finish(_ i:Int,_ data:Data) {
            pending.remove(i)
            publish(i,data,1-Double(pending.count)/Double(count))
        }
        let first = preferred()
        for index in [first] + (0..<count).filter({ $0 != first }) {
            if cancelled() { throw CancellationError() }
            let path = file(index)
            if let data = try? Data(contentsOf:path, options:.alwaysMapped), data.count == bytes {
                try? fm.setAttributes([.modificationDate:Date()], ofItemAtPath:path.path)
                finish(index,data)
            }
        }
        while !pending.isEmpty {
            if cancelled() { throw CancellationError() }
            if model == nil { model = try SingModel(url:modelURL) }
            try autoreleasepool {
                let index = preferred()
                let start = index*stride-margin
                let reader = try AVAssetReader(asset:asset)
                let output = AVAssetReaderTrackOutput(track:track, outputSettings:[
                    AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:44100, AVNumberOfChannelsKey:2,
                    AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true, AVLinearPCMIsNonInterleaved:false])
                guard reader.canAdd(output) else { throw SingError.audio }
                reader.add(output)
                let from = max(0,start)
                let end = start+SingModel.length
                reader.timeRange = CMTimeRange(start:CMTime(value:Int64(from),timescale:44100),
                                               duration:CMTime(value:Int64(end-from),timescale:44100))
                guard reader.startReading() else { throw reader.error ?? SingError.audio }
                defer { reader.cancelReading() }
                var input = [Float](repeating:0,count:SingModel.length*2)
                var copied = 0
                while let sample = output.copyNextSampleBuffer() {
                    guard let block = CMSampleBufferGetDataBuffer(sample),
                          let format = CMSampleBufferGetFormatDescription(sample),
                          let desc = CMAudioFormatDescriptionGetStreamBasicDescription(format),
                          desc.pointee.mSampleRate == 44100, desc.pointee.mBytesPerFrame == 8
                    else { throw SingError.audio }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                    guard pts.isFinite else { throw SingError.audio }
                    let offset = Int((pts*44100).rounded())-start
                    let skip = max(0,-offset)
                    let length = min(CMBlockBufferGetDataLength(block)/8-skip,SingModel.length-max(0,offset))
                    if length <= 0 { continue }
                    let status = input.withUnsafeMutableBytes {
                        CMBlockBufferCopyDataBytes(block, atOffset:skip*8, dataLength:length*8,
                                                   destination:$0.baseAddress!.advanced(by:max(0,offset)*8))
                    }
                    guard status == noErr else { throw SingError.audio }
                    copied += length
                }
                guard reader.status == .completed, copied > 0, let model else { throw reader.error ?? SingError.audio }
                let voice = try model.vocals(input)
                let path = file(index)
                try voice.withUnsafeBytes { try Data($0[(margin*8)..<(margin*8+bytes)]).write(to:path,options:.atomic) }
                finish(index,try Data(contentsOf:path,options:.alwaysMapped))
            }
        }
    }
}
