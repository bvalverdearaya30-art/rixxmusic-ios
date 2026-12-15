import AVFoundation
import MediaToolbox

@main
struct SingCheck {
    static func main() throws {
        for ext in ["mp3","flac"] {
            let url = URL(fileURLWithPath:"../../Scripts/Fixtures/sing."+ext)
            let asset = AVURLAsset(url:url)
            let item = AVPlayerItem(asset:asset)
            let session = Sing(item)
            session.set(0,1)
            let deadline = Date().addingTimeInterval(180)
            while session.progress != nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            if let error = session.error { fatalError(error) }
            precondition(session.progress == nil)
            let track = asset.tracks(withMediaType:.audio)[0]
            // Offline AVFoundation render using the same tap as the two decks.
            func render(_ voice:Float,_ backing:Float) throws -> [Float] {
                session.set(voice,backing)
                let reader = try AVAssetReader(asset:asset)
                let output = AVAssetReaderAudioMixOutput(audioTracks:[track],audioSettings:[
                    AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:44100, AVNumberOfChannelsKey:2,
                    AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true, AVLinearPCMIsNonInterleaved:false])
                let params = AVMutableAudioMixInputParameters(track:track)
                params.audioTapProcessor = Equalizer.shared.makeTap(sing:session)
                let mix = AVMutableAudioMix()
                mix.inputParameters = [params]
                output.audioMix = mix
                reader.add(output)
                guard reader.startReading() else { throw reader.error ?? SingError.audio }
                var result = [Float]()
                while let sample = output.copyNextSampleBuffer() {
                    let block = CMSampleBufferGetDataBuffer(sample)!
                    let bytes = CMBlockBufferGetDataLength(block)
                    var samples = [Float](repeating:0,count:bytes/4)
                    let status = samples.withUnsafeMutableBytes {
                        CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:bytes,destination:$0.baseAddress!)
                    }
                    precondition(status == noErr)
                    for i in stride(from:0,to:samples.count,by:2) { result.append(samples[i]) }
                }
                guard reader.status == .completed else { throw reader.error ?? SingError.audio }
                session.poll(playing:true)
                precondition(session.active == (voice != 1 || backing != 1), "Missing tap")
                return result
            }
            let karaoke = try render(0,1)
            let solo = try render(1,0)
            let original = try render(1,1)
            precondition(original.count > 200000 && original.count == karaoke.count && original.count == solo.count)
            // Compare the 110 Hz accompaniment and the speech band independently.
            func metrics(_ x:[Float]) -> (Double,Double) {
                var re = 0.0, im = 0.0, high = 0.0
                for i in 1..<190000 {
                    let phase = 2*Double.pi*110*Double(i)/44100
                    re += Double(x[i])*cos(phase)
                    im += Double(x[i])*sin(phase)
                    let diff = Double(x[i]-x[i-1])
                    high += diff*diff
                }
                return (hypot(re,im),sqrt(high))
            }
            let o = metrics(original), k = metrics(karaoke), v = metrics(solo)
            print("Sing",ext,"relative tone and speech-band energy: karaoke",k.0/o.0,k.1/o.1,"solo",v.0/o.0,v.1/o.1)
            fflush(stdout)
            precondition(k.0 > o.0*0.65 && v.0 < o.0*0.35 && k.1 < o.1*0.7 && v.1 > o.1*0.5,"Insufficient separation")
            for i in original.indices {
                precondition(abs(original[i]-karaoke[i]-solo[i]) < 0.001)
            }
        }
    }
}
