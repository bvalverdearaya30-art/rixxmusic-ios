import AVFoundation
import SwiftUI

final class Sing: ObservableObject {
    @Published private(set) var voice: Float = 1
    @Published private(set) var backing: Float = 1
    @Published private(set) var progress: Double?
    @Published private(set) var error: String?
    @Published private(set) var ready = false
    var active: Bool { ready && (voice != 1 || backing != 1) }
    private let lock = NSLock()
    private var mix: (Float,Float,Data?) = (1,1,nil)
    private weak var item: AVPlayerItem?
    private var job: UUID?

    init(_ item: AVPlayerItem? = nil) { self.item = item }

    func set(_ v: Float, _ b: Float) {
        voice = v; backing = b
        lock.lock()
        mix.0 = v; mix.1 = b
        lock.unlock()
        if v == 1 && b == 1 { cancel(); error = nil }
        else if !ready && job == nil { prepare() }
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
        error = nil; progress = 0
        SingCache.queue.async { [self,item] in
            defer { withExtendedLifetime(item) {} } // retain security-scoped file access
            guard valid(id) else { return }
            do {
                let data = try SingCache.prepare(asset.url, cancelled:{ !self.valid(id) }) { value in
                    DispatchQueue.main.async { if self.valid(id) { self.progress = value } }
                }
                DispatchQueue.main.async {
                    guard self.valid(id) else { return }
                    self.lock.lock(); self.mix.2 = data; self.lock.unlock()
                    self.ready = true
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

    // Source timestamps follow seeks and each deck's independent crossfade clock.
    func render(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int, rate: Double, channels: Int, seconds: Double) {
        guard seconds.isFinite, seconds >= 0, seconds < 2000, channels <= 2, lock.try() else { return }
        let (v,b,data) = mix
        lock.unlock()
        guard let data, v != 1 || b != 1 else { return }
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let vocals = raw.bindMemory(to:Float.self)
            let length = vocals.count/2
            var offset = 0
            for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                let count = Int(buffer.mNumberChannels)
                guard count > 0, offset+count <= channels, let ptr = buffer.mData else { return }
                let dst = ptr.assumingMemoryBound(to:Float.self)
                for i in 0..<min(frames,Int(buffer.mDataByteSize)/(4*count)) {
                    let position = seconds*44100 + Double(i)*44100/rate
                    let j = Int(position)
                    guard j < length else { break }
                    let fraction = Float(position-Double(j))
                    for c in 0..<count {
                        let index = 2*j+offset+c
                        let next = j+1 < length ? index+2 : index
                        var stem = vocals[index]*(1-fraction)+vocals[next]*fraction
                        if channels == 1 {
                            stem = (stem+vocals[index+1]*(1-fraction)+vocals[next+1]*fraction)*0.5
                        }
                        let p = count*i+c
                        dst[p] = b*dst[p]+(v-b)*stem
                    }
                }
                offset += count
            }
        }
    }
}

struct SingPanel: View {
    @ObservedObject var sing: Sing
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Form {
                Section {
                    level("Voz del artista",sing.voice) { sing.set($0,sing.backing) }
                    level("Pista instrumental",sing.backing) { sing.set(sing.voice,$0) }
                }
                Section {
                    mode("Original",1,1)
                    mode("Karaoke",0,1)
                    mode("A capela",1,0)
                }
                if let progress = sing.progress {
                    Section {
                        ProgressView(value:progress) { Text("Separando pistas · \(Int(progress*100)) %") }
                        Text("Mientras tanto se reproduce la mezcla original.").font(.footnote)
                        Button("Cancelar") { sing.set(1,1) }
                    }
                }
                if let error = sing.error {
                    Section {
                        Text(error)
                        Button("Reintentar") { sing.set(sing.voice,sing.backing) }
                    }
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
                if sing.voice == v && sing.backing == b { Image(systemName:"checkmark") }
            }
        }
    }
}
