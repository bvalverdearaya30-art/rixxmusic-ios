import Foundation

@main
struct SingCheck {
    static func main() throws {
        guard #available(macOS 15, *) else { throw SingError.model }
        let model = try SingModel(url:URL(fileURLWithPath:"Sing.mlmodelc"))
        var signal = [Float](repeating:0,count:2*SingModel.length)
        for i in 0..<SingModel.length {
            let t = Float(i)/44100
            let f = 210*t + 0.12*sin(31*t)
            let x = 0.15*sin(2*Float.pi*f) + 0.08*sin(4*Float.pi*f)
            signal[i*2] = x
            signal[i*2+1] = x
        }
        let voice = try model.vocals(signal)
        let peak = voice.reduce(Float.zero) { max($0,abs($1)) }
        guard voice.count == signal.count, peak > 0, peak < 10, voice != signal else { throw SingError.model }
        print("HTDemucs inference OK, stereo frames:",voice.count/2,"peak:",peak)
    }
}
