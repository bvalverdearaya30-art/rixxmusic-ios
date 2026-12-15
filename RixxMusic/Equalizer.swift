import Foundation
import AVFoundation
import MediaToolbox
import SwiftUI

struct EQConfiguration: Codable, Equatable {
    var enabled = false
    var preset = "Flat"
    var gains: [Double] = Array(repeating: 0, count: 10)
    var preamp: Double = 0
}

final class Equalizer: ObservableObject {
    static let shared = Equalizer()
    static let frequencies: [Double] = [32,64,125,250,500,1000,2000,4000,8000,16000]
    static let labels = ["32","64","125","250","500","1K","2K","4K","8K","16K"]
    static let presets: [(String,[Double])] = [
        ("Acoustic",[5,4.9,4,1,2.2,1.8,3.5,4.1,3.5,2.2]),
        ("Bass Booster",[6,5,4,3,1,0,0,0,0,0]), ("Bass Reducer",[-6,-5,-4,-3,-1,0,0,0,0,0]),
        ("Classical",[4,3,2,1,0,0,1,2,3,4]), ("Dance",[5,4,2,0,0,2,3,4,3,1]),
        ("Deep",[5,4,3,2,1,0,-1,-2,-2,-3]), ("Electronic",[4,3,1,-1,-2,1,2,3,4,4]),
        ("Flat",Array(repeating: 0,count: 10)), ("Hip-Hop",[5,4,2,1,-1,-1,1,2,3,3]),
        ("Jazz",[3,2,1,2,-1,-1,0,2,3,4]), ("Latin",[4,3,0,0,-1,0,1,3,4,3]),
        ("Loudness",[5,4,2,0,-1,-1,0,2,4,5]), ("Lounge",[-2,-1,0,2,3,2,0,-1,1,2]),
        ("Piano",[2,1,0,2,3,3,2,1,2,3]), ("Pop",[-1,0,2,3,4,3,1,0,-1,-1]),
        ("R&B",[4,6,4,1,-2,-1,2,3,4,4]), ("Rock",[5,4,2,-1,-2,0,2,4,5,5]),
        ("Small Speakers",[-3,-2,0,3,4,3,2,0,-1,-2]), ("Spoken Word",[-4,-3,-1,2,4,4,3,1,-1,-3]),
        ("Treble Booster",[0,0,0,0,0,1,2,3,5,6]), ("Treble Reducer",[0,0,0,0,0,-1,-2,-3,-5,-6]),
        ("Vocal Booster",[-3,-2,-1,2,4,5,4,2,0,-1])]
    @Published private(set) var config = EQConfiguration()
    private let lock = NSLock()
    private var renderConfig = EQConfiguration()
    private init() {
        if let data = UserDefaults.standard.data(forKey: "rixx.eq.v1"), let saved = try? JSONDecoder().decode(EQConfiguration.self, from: data), saved.gains.count == 10, saved.gains.allSatisfy({ $0.isFinite && abs($0) <= 12 }), saved.preamp.isFinite, abs(saved.preamp) <= 12 { config = saved; renderConfig = saved }
    }
    func change(_ edit: (inout EQConfiguration) -> Void) {
        var next = config; edit(&next)
        lock.lock(); renderConfig = next; lock.unlock()
        config = next
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: "rixx.eq.v1") }
    }
    func select(_ preset: String, _ gains: [Double]) { change { $0.preset = preset; $0.gains = gains } }
    fileprivate func snapshot(or old: EQConfiguration) -> EQConfiguration {
        guard lock.try() else { return old }; defer { lock.unlock() }; return renderConfig
    }
    func makeTap(sing: Sing = Sing()) -> MTAudioProcessingTap? {
        let context = EQTapState(equalizer: self, sing: sing)
        var callbacks = MTAudioProcessingTapCallbacks(version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passUnretained(context).toOpaque(), init: { _, info, storage in
            if let info = info { _ = Unmanaged<EQTapState>.fromOpaque(info).retain(); storage.pointee = info }
        }, finalize: { tap in
            Unmanaged<EQTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
        }, prepare: { tap, _, format in
            Unmanaged<EQTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
        }, unprepare: nil, process: { tap, frames, _, buffers, actual, flags in
            var range = CMTimeRange.invalid
            let status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flags, &range, actual)
            guard status == noErr else { actual.pointee = 0; return }
            let state = Unmanaged<EQTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
            if state.supported {
                state.sing.render(buffers, frames: Int(actual.pointee), rate: state.rate, channels: state.channels, seconds: range.start.seconds)
            }
            state.process(buffers, frames: Int(actual.pointee), reset: flags.pointee & kMTAudioProcessingTapFlag_StartOfStream != 0)
        })
        var tap: MTAudioProcessingTap?
        let status = withExtendedLifetime(context) { MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) }
        return status == noErr ? tap : nil
    }
}

private struct PeakFilter {
    var b0: Double = 1, b1: Double = 0, b2: Double = 0, a1: Double = 0, a2: Double = 0
    var z1: Double = 0, z2: Double = 0
    init() {}
    init(frequency: Double, gain: Double, rate: Double) {
        guard frequency < rate * 0.48, gain != 0 else { return }
        let a = pow(10, gain / 40), w = 2 * Double.pi * frequency / rate, alpha = sin(w) / (2 * 1.4), denominator = 1 + alpha / a
        b0 = (1 + alpha*a)/denominator; b1 = -2*cos(w)/denominator; b2 = (1-alpha*a)/denominator
        a1 = b1; a2 = (1-alpha/a)/denominator
    }
    mutating func sample(_ x: Double) -> Double {
        let y = b0*x+z1; z1 = b1*x-a1*y+z2; z2 = b2*x-a2*y; return y
    }
}
private final class EQTapState {
    let equalizer: Equalizer
    var rate: Double = 0, channels = 0, supported = false
    var filters: [PeakFilter] = []
    var config = EQConfiguration()
    var multiplier = 1.0
    var needsUpdate = true
    let sing: Sing
    init(equalizer: Equalizer, sing: Sing) { self.equalizer = equalizer; self.sing = sing }
    func prepare(_ format: AudioStreamBasicDescription) {
        rate = format.mSampleRate; channels = Int(format.mChannelsPerFrame)
        supported = format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32 && channels > 0 && channels <= 32 && rate > 0
        filters = Array(repeating: PeakFilter(), count: supported ? channels*10 : 0); needsUpdate = true
    }
    func process(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int, reset: Bool) {
        guard supported, frames > 0 else { return }
        let next = equalizer.snapshot(or: config)
        if needsUpdate || next != config || reset {
            config = next; needsUpdate = false
            for channel in 0..<channels { for band in 0..<10 { filters[channel*10+band] = PeakFilter(frequency: Equalizer.frequencies[band], gain: config.gains[band], rate: rate) } }
            // Reserve headroom for boosts, while retaining the user's preamp control.
            multiplier = pow(10, (config.preamp - max(0, config.gains.max() ?? 0)) / 20)
        }
        guard config.enabled else { return }
        var offset = 0
        for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
            let count = Int(buffer.mNumberChannels)
            guard count > 0, offset+count <= channels, let data = buffer.mData else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            let available = min(frames, Int(buffer.mDataByteSize) / (count * MemoryLayout<Float>.size))
            for frame in 0..<available { for channel in 0..<count {
                let index = frame*count+channel, start = (offset+channel)*10
                var x = Double(samples[index])*multiplier
                for band in 0..<10 { x = filters[start+band].sample(x) }
                samples[index] = Float(x.isFinite ? max(-1,min(1,x)) : 0)
            } }
            offset += count
        }
    }
}

#if os(iOS)
struct EqualizerView: View {
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var eq = Equalizer.shared
    @State private var showBands = false
    var body: some View {
        VStack(spacing: 12) {
            if showBands {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(Equalizer.presets, id: \.0) { preset in
                        Button { eq.select(preset.0,preset.1) } label: {
                            Text(preset.0).font(.subheadline.weight(.semibold)).padding(.horizontal,16).padding(.vertical,10)
                                .background(eq.config.preset == preset.0 ? Color.accentColor : Color.clear, in: Capsule())
                                .foregroundColor(eq.config.preset == preset.0 ? store.settings.accentColor.contrastingForeground : .primary)
                        }.buttonStyle(.plain)
                    } }.padding(6)
                }.background(.ultraThinMaterial,in: Capsule()).padding(.horizontal)
                GeometryReader { geo in
                    HStack(spacing: 0) { ForEach(0..<10, id: \.self) { index in
                        VStack(spacing: 8) {
                            Text(String(format: "%+.1f",eq.config.gains[index])).font(.system(size: 10,weight: .semibold)).monospacedDigit().foregroundColor(.secondary)
                            EQBand(value: Binding(get: { eq.config.gains[index] },set: { v in eq.change { $0.gains[index] = v; $0.preset = "Custom" } }), name: Equalizer.labels[index])
                            Text(Equalizer.labels[index]).font(.system(size: 11,weight: .semibold)).foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity)
                    } }.padding(.horizontal,4)
                }.frame(minHeight: 180, maxHeight: 360)
                VStack(spacing: 12) {
                    HStack { Text("Preamplificador").fontWeight(.semibold); Spacer(); Text(String(format: "%+.1f dB",eq.config.preamp)).monospacedDigit() }
                    HStack {
                        Button { eq.change { $0.preamp = max(-12,$0.preamp-1) } } label: { Image(systemName: "minus.circle.fill").font(.title2) }
                        Slider(value: Binding(get: {eq.config.preamp},set: {v in eq.change {$0.preamp = v}}),in: -12...12,step: 0.5).tint(.accentColor)
                        Button { eq.change { $0.preamp = min(12,$0.preamp+1) } } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    }.foregroundColor(.primary)
                }.padding(.horizontal,20)
                Spacer(minLength: 0)
            } else {
                List {
                    if eq.config.preset == "Custom" { Button { showBands = true } label: { HStack { Text("Personalizado"); Spacer(); Image(systemName: "checkmark") } }.foregroundColor(.primary) }
                    ForEach(Equalizer.presets,id: \.0) { preset in
                        Button { eq.select(preset.0,preset.1) } label: {
                            HStack { Text(preset.0).font(.body.weight(.semibold)); Spacer(); if eq.config.preset == preset.0 { Image(systemName: "checkmark").foregroundColor(.accentColor) } }.padding(.vertical,10)
                        }.foregroundColor(.primary)
                    }
                }.listStyle(.plain)
            }
        }.navigationTitle("Ecualizador").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { showBands.toggle() } label: { Image(systemName: showBands ? "list.bullet" : "slider.horizontal.3") }.accessibilityLabel(showBands ? "Preajustes" : "Bandas")
                Toggle("Activar ecualizador",isOn: Binding(get: {eq.config.enabled},set: {v in eq.change {$0.enabled = v}})).labelsHidden()
            }
            ToolbarItem(placement: .navigationBarLeading) {
                Menu { Button("Restablecer") { eq.change { $0 = EQConfiguration(enabled: $0.enabled) } } } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }
}
private struct EQBand: View {
    @Binding var value: Double
    let name: String
    var body: some View {
        GeometryReader { geo in
            let h = max(1,geo.size.height-24), y = h * CGFloat((12-value)/24)
            ZStack(alignment: .top) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 4,height: h).offset(y:12)
                Capsule().fill(Color.primary.opacity(0.9)).frame(width:4,height:max(0,h-y)).offset(y:y+12)
                Circle().fill(Color.primary).frame(width:18,height:18).offset(y:y+3)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged { g in value = (max(-12,min(12,12-Double((g.location.y-12)/h)*24))*2).rounded()/2 })
        }.accessibilityElement().accessibilityLabel("\(name) Hz").accessibilityValue(String(format:"%.1f dB",value)).accessibilityAdjustableAction { d in
            switch d { case .increment: value = min(12,value+0.5); case .decrement: value = max(-12,value-0.5); @unknown default: break }
        }
    }
}
#endif
