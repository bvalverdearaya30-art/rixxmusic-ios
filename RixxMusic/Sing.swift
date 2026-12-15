import AVFoundation
import SwiftUI

final class Sing: ObservableObject {
    @Published private(set) var voice: Float = 1
    @Published private(set) var backing: Float = 1
    @Published private(set) var progress: Double?
    @Published private(set) var error: String?
    @Published private(set) var active = false
    private let lock = NSLock()
    private var gains: (Float,Float) = (1,1)
    private var chunks = [Int:Data]()
    private var applied = false
    private var complete = false
    private weak var item: AVPlayerItem?
    private var job: UUID?
    private var lastRender = 0
    private var misses = 0
    private var callbacks = 0
    #if targetEnvironment(simulator)
    private var differences = 0
    var changedSamples: Int {
        lock.lock(); defer { lock.unlock() }
        return differences
    }
    #endif

    init(_ item: AVPlayerItem? = nil) { self.item = item }

    func set(_ v: Float, _ b: Float) {
        voice = v; backing = b
        lock.lock()
        #if targetEnvironment(simulator)
        differences = 0
        #endif
        gains = (v,b)
        applied = false
        lastRender = callbacks
        lock.unlock()
        misses = 0
        active = false
        error = nil
        if v == 1 && b == 1 { cancel() }
        else if !complete && job == nil { prepare() }
    }

    func cancel() {
        lock.lock(); job = nil; lock.unlock()
        progress = nil
    }

    private func valid(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return job == id
    }

    private func prepare() {
        guard let item, let asset = item.asset as? AVURLAsset else { error = SingError.audio.localizedDescription; return }
        let id = UUID()
        lock.lock(); job = id; lock.unlock()
        progress = 0
        SingCache.queue.async { [self,item] in
            guard valid(id) else { return }
            do {
                try SingCache.prepare(asset.url, position:{ item.currentTime().seconds },
                                      cancelled:{ !self.valid(id) }) { index,data,value in
                    self.lock.lock()
                    if self.job == id { self.chunks[index] = data }
                    self.lock.unlock()
                    DispatchQueue.main.async { if self.valid(id) { self.progress = value } }
                }
                DispatchQueue.main.async {
                    guard self.valid(id) else { return }
                    self.complete = true
                    self.cancel()
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.valid(id) else { return }
                    self.cancel()
                    self.error = error.localizedDescription
                }
            }
        }
    }

    // The panel reflects actual render callbacks, not a requested preset.
    func poll(playing: Bool) {
        guard voice != 1 || backing != 1 else { return }
        lock.lock()
        let changed = callbacks != lastRender
        lastRender = callbacks
        let audible = applied
        lock.unlock()
        misses = playing && !changed ? misses+1 : 0
        let warning = "El reproductor no está aplicando Sing. Comprueba la salida de audio."
        if misses > 80 && error == nil { error = warning }
        if changed && error == warning { error = nil }
        let value = audible && misses <= 80
        if active != value { active = value }
    }

    func render(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int, rate: Double, channels: Int, seconds: Double) {
        guard seconds.isFinite, seconds >= 0, seconds < 2000, (1...2).contains(channels), rate > 0, frames > 0 else { return }
        let stride = SingCache.stride
        var first = 0
        var didMix = false
        #if targetEnvironment(simulator)
        var changes = 0
        #endif
        while first < frames {
            let pos = seconds*44100 + Double(first)*44100/rate
            let index = Int(pos)/stride
            let stop = min(frames,first+max(1,Int(ceil((Double((index+1)*stride)-pos)*rate/44100))))
            guard lock.try() else { return }
            let (v,b) = gains
            let data = chunks[index]
            let previous = Int(pos)%stride < SingCache.blend ? chunks[index-1] : nil
            lock.unlock()
            defer { first = stop }
            if v == 1 && b == 1 { return }
            if v != b && data == nil { continue }
            let current = data ?? Data()
            let prior = previous ?? Data()
            current.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                prior.withUnsafeBytes { (old: UnsafeRawBufferPointer) in
                    let vocals = raw.bindMemory(to:Float.self)
                    let tail = old.bindMemory(to:Float.self)
                    var offset = 0
                    for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                        let count = Int(buffer.mNumberChannels)
                        guard count > 0, offset+count <= channels, let ptr = buffer.mData else { return }
                        let dst = ptr.assumingMemoryBound(to:Float.self)
                        let last = min(stop,Int(buffer.mDataByteSize)/(4*count))
                        guard first < last else { return }
                        for i in first..<last {
                            let x = max(0,pos-Double(index*stride)+Double(i-first)*44100/rate)
                            let j = Int(x)
                            let fraction = Float(x-Double(j))
                            func stem(_ channel:Int) -> Float {
                                if v == b { return 0 }
                                let k = 2*j+channel
                                let sample = vocals[k]*(1-fraction)+vocals[k+2]*fraction
                                let p = 2*stride+k
                                if p+2 >= tail.count { return sample }
                                let t = Float(x)/Float(SingCache.blend)
                                return sample*t+(tail[p]*(1-fraction)+tail[p+2]*fraction)*(1-t)
                            }
                            for c in 0..<count {
                                let vocal = channels == 1 ? (stem(0)+stem(1))*0.5 : stem(offset+c)
                                let p = count*i+c
                                let mixed = b*dst[p]+(v-b)*vocal
                                #if targetEnvironment(simulator)
                                if abs(mixed-dst[p]) > 0.005 { changes += 1 }
                                #endif
                                dst[p] = mixed
                            }
                        }
                        offset += count
                    }
                    didMix = offset == channels
                }
            }
        }
        if lock.try() {
            #if targetEnvironment(simulator)
            differences += changes
            #endif
            callbacks &+= 1
            applied = didMix && (gains.0 != 1 || gains.1 != 1)
            lock.unlock()
        }
    }
}

#if os(iOS)
struct SingPanel: View {
    @ObservedObject var sing: Sing
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Form {
                Section {
                    if let error = sing.error {
                        Text(error).foregroundColor(.red)
                        Button("Reintentar") { sing.set(sing.voice,sing.backing) }
                    } else if sing.active {
                        Label("Mezcla aplicada", systemImage:"waveform")
                    } else if sing.voice != 1 || sing.backing != 1 {
                        Text("Sonando original · esperando el fragmento actual")
                    }
                    if let progress = sing.progress {
                        ProgressView(value:progress) { Text("Separando pistas · \(Int(progress*100)) %") }
                        Button("Cancelar y volver al original") { sing.set(1,1) }
                    }
                    level("Voz del artista",sing.voice) { sing.set($0,sing.backing) }
                    level("Pista instrumental",sing.backing) { sing.set(sing.voice,$0) }
                }
                Section {
                    mode("Original",1,1)
                    mode("Karaoke",0,1)
                    mode("A capela",1,0)
                }
            }
            .navigationTitle("RixxMusic Sing")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(L("done")) { dismiss() } } }
        }.navigationViewStyle(.stack)
    }
    private func level(_ title:String,_ value:Float,_ update:@escaping (Float)->Void) -> some View {
        VStack {
            HStack { Text(title); Spacer(); Text("\(Int((value*100).rounded())) %").monospacedDigit() }
            Slider(value:Binding(get:{ value },set:update),in:0...1,step:0.01).accessibilityLabel(Text(title))
        }
    }
    private func mode(_ title:String,_ v:Float,_ b:Float) -> some View {
        Button { sing.set(v,b) } label: {
            HStack {
                Text(title)
                Spacer()
                if sing.voice == v && sing.backing == b && (sing.active || (v == 1 && b == 1)) { Image(systemName:"checkmark") }
            }
        }
    }
}
#endif
