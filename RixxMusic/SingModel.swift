import Accelerate
import CoreML
import Foundation

enum SingError: LocalizedError {
    case model, audio, space
    var errorDescription: String? {
        switch self {
        case .model: return "No se pudo usar HTDemucs. Sing requiere iOS 18 o posterior y el modelo incluido."
        case .audio: return "No se pudo separar esta canción."
        case .space: return "No hay espacio suficiente para la pista vocal."
        }
    }
}

// HTDemucs v4, complex-as-channels. Use complex FFTs to avoid the packed
// DC/Nyquist and factor-of-two conventions of vDSP's real transforms.
final class SingModel {
    static let length = 343980
    private let model: MLModel
    private let fft: FFTSetup
    private let window = (0..<4096).map { 0.5 - 0.5 * cosf(Float($0) * .pi / 2048) }

    init(url: URL) throws {
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        // The simulator does not provide a device Neural Engine or reliable Metal backend.
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        model = try MLModel(contentsOf: url, configuration: config)
        guard let setup = vDSP_create_fftsetup(12, FFTRadix(kFFTRadix2)) else { throw SingError.model }
        fft = setup
    }
    deinit { vDSP_destroy_fftsetup(fft) }

    @available(iOS 18, macOS 15, *)
    func vocals(_ samples: [Float]) throws -> [Float] {
        let n = Self.length
        guard samples.count == n*2 else { throw SingError.audio }
        let wave = try MLMultiArray(shape: [1,2,NSNumber(value:n)], dataType: .float32)
        let spec = try MLMultiArray(shape: [1,4,2048,336], dataType: .float32)
        let w = wave.dataPointer.assumingMemoryBound(to: Float.self)
        let s = spec.dataPointer.assumingMemoryBound(to: Float.self)
        let re = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
        let im = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
        defer { re.deallocate(); im.deallocate() }
        var z = DSPSplitComplex(realp: re, imagp: im)
        let plane = 2048*336
        for c in 0..<2 {
            for i in 0..<n { w[c*n+i] = samples[2*i+c] }
            for t in 0..<336 {
                let start = t*1024-1536
                for i in 0..<4096 {
                    let p = abs(start+i)
                    re[i] = w[c*n + (p < n ? p : 2*n-2-p)] * window[i]
                    im[i] = 0
                }
                vDSP_fft_zip(fft, &z, 1, 12, FFTDirection(FFT_FORWARD))
                for k in 0..<2048 {
                    let j = c*2*plane+k*336+t
                    s[j] = re[k]/64
                    s[j+plane] = im[k]/64
                }
            }
        }
        func cast(_ x: MLMultiArray, _ type: MLMultiArrayDataType) throws -> MLMultiArray {
            if x.dataType == type { return x }
            let y = try MLMultiArray(shape: x.shape, dataType: type)
            x.transfer(to: y)
            return y
        }
        let input = try MLDictionaryFeatureProvider(dictionary: ["audio_waveform":cast(wave,.float16), "spectral_magnitude":cast(spec,.float16)])
        let result = try model.prediction(from: input)
        guard let rawF = result.featureValue(for:"freq_output")?.multiArrayValue,
              let rawA = result.featureValue(for:"time_output")?.multiArrayValue else { throw SingError.model }
        let f = try cast(rawF,.float32), a = try cast(rawA,.float32)
        guard f.dataType == .float32, a.dataType == .float32,
              f.shape.map({$0.intValue}) == [1,16,2048,336],
              a.shape.map({$0.intValue}) == [1,8,n] else { throw SingError.model }
        let freq = f.dataPointer.assumingMemoryBound(to: Float.self)
        let time = a.dataPointer.assumingMemoryBound(to: Float.self)
        let fs = f.strides.map { $0.intValue }, ts = a.strides.map { $0.intValue }
        var out = [Float](repeating:0,count:n*2)
        // Source 3 = vocals. Padded inverse STFT has a constant sum of
        // squared periodic Hann windows of 1.5 (four overlapping frames).
        for c in 0..<2 {
            for i in 0..<n { out[2*i+c] = time[(6+c)*ts[1]+i*ts[2]] }
            for t in 0..<336 {
                for k in 0..<2048 {
                    let j = (12+2*c)*fs[1]+k*fs[2]+t*fs[3]
                    re[k] = freq[j]
                    im[k] = freq[j+fs[1]]
                    if k > 0 { re[4096-k] = re[k]; im[4096-k] = -im[k] }
                }
                im[0] = 0; re[2048] = 0; im[2048] = 0
                vDSP_fft_zip(fft, &z, 1, 12, FFTDirection(FFT_INVERSE))
                let start = t*1024-1536
                for i in max(0,-start)..<min(4096,n-start) {
                    out[2*(start+i)+c] += re[i]*window[i]/96
                }
            }
        }
        guard out.allSatisfy({ $0.isFinite }) else { throw SingError.model }
        return out
    }
}
