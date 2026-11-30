import SwiftUI
import UIKit

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var dragging: Double?
    @State private var showQueue = false
    @State private var showEqualizer = false
    @State private var showPlaylists = false
    @State private var editingSong: Song?

    private var song: Song? { player.currentSong }
    private var maxDuration: Double { max(1, player.duration > 0 ? player.duration : (song?.duration ?? 1)) }
    private var elapsed: Double { min(maxDuration, max(0, dragging ?? player.progress)) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backgroundArtwork
                if let song {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            Button { player.showFullPlayer = false } label: {
                                Capsule().fill(Color.white.opacity(0.48)).frame(width: 34, height: 5)
                                    .frame(width: 70, height: 25)
                            }.accessibilityLabel(Text("Cerrar reproductor"))
                            let side = max(100, min(geo.size.width * 0.80, geo.size.height * 0.43))
                            ArtworkView(song.artworkKey, cornerRadius: 16)
                                .frame(width: side, height: side)
                                .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
                                .padding(.top, 8)
                                .padding(.bottom, 20)
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(song.displayTitle).font(.system(size: 23, weight: .bold)).lineLimit(2)
                                    Text(song.displayArtist).font(.system(size: 19)).foregroundColor(.white.opacity(0.75)).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Button { store.toggleFavorite(song.id) } label: {
                                    Image(systemName: store.isFavorite(song.id) ? "star.fill" : "star")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundColor(store.isFavorite(song.id) ? .petalPink : .white)
                                        .frame(width: 36, height: 36).background(.white.opacity(0.17), in: Circle())
                                }.accessibilityLabel(Text(L("favorites")))
                                Menu {
                                    Button { showEqualizer = true } label: { Label("Ecualizador", systemImage: "slider.vertical.3") }
                                    Button { editingSong = song } label: { Label(L("edit_metadata"), systemImage: "square.and.pencil") }
                                    Button { showPlaylists = true } label: { Label(L("add_to_playlist"), systemImage: "music.note.list") }
                                    Button { player.playNext(song: song) } label: { Label(L("play_next"), systemImage: "text.insert") }
                                } label: {
                                    Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold))
                                        .frame(width: 36, height: 36).background(.white.opacity(0.17), in: Circle())
                                }.accessibilityLabel(Text("Más opciones"))
                            }
                            VStack(spacing: 2) {
                                PlayerTrackSlider(value: Binding(get: { elapsed }, set: { dragging = $0 }), maximum: maxDuration, thumb: false, onEditingChanged: { editing in
                                    if !editing, let value = dragging { player.seek(to: value); dragging = nil }
                                })
                                HStack {
                                    Text(formattedTime(elapsed))
                                    Spacer()
                                    Text("-" + formattedTime(maxDuration - elapsed))
                                }.font(.caption2.monospacedDigit()).foregroundColor(.white.opacity(0.65))
                            }.padding(.top, 19)
                            HStack {
                                Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 34)) }
                                    .frame(maxWidth: .infinity).accessibilityLabel(Text("Anterior"))
                                Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 48)) }
                                    .frame(maxWidth: .infinity).accessibilityLabel(Text(player.isPlaying ? "Pausar" : "Reproducir"))
                                Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 34)) }
                                    .frame(maxWidth: .infinity).accessibilityLabel(Text("Siguiente"))
                            }.frame(height: 100)
                            HStack(spacing: 10) {
                                Image(systemName: "speaker.fill")
                                PlayerTrackSlider(value: Binding(get: { Double(player.volume) }, set: { value in
                                    player.volume = Float(value)
                                    store.updateSettings { $0.volume = Float(value) }
                                }), maximum: 1, thumb: true).accessibilityLabel(Text("Volumen"))
                                Image(systemName: "speaker.wave.3.fill")
                            }.foregroundColor(.white.opacity(0.75))
                            HStack {
                                Button { cycleRepeat() } label: {
                                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                        .foregroundColor(player.repeatMode == .off ? .white.opacity(0.75) : .petalPink)
                                        .frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text("Repetir"))
                                Button { toggleShuffle() } label: {
                                    Image(systemName: "shuffle").foregroundColor(player.shuffle ? .petalPink : .white.opacity(0.75))
                                        .frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text("Aleatorio"))
                                Button { showQueue = true } label: {
                                    Image(systemName: "list.bullet").frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text(L("queue")))
                            }.font(.system(size: 23, weight: .medium)).padding(.top, 14)
                        }
                        .padding(.horizontal, max(24, geo.size.width * 0.08)).padding(.bottom, 14)
                        .frame(minHeight: geo.size.height, alignment: .center)
                    }
                } else { Text(L("no_songs")) }
            }
        }
        .foregroundColor(.white)
        .buttonStyle(.plain)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showEqualizer) { NavigationView { EqualizerView().toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("done")) { showEqualizer = false } } } }.navigationViewStyle(.stack) }
        .sheet(isPresented: $showPlaylists) { if let song { PlaylistPickerView(songIDs: [song.id]) } }
        .sheet(item: $editingSong) { song in MetadataEditorView(song: song) }
    }

    private var backgroundArtwork: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let key = song?.artworkKey, let image = ArtworkStore.shared.image(for: key, pointSize: max(geo.size.width, geo.size.height) / 6) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped().blur(radius: 55).scaleEffect(1.35).opacity(0.85)
                } else {
                    LinearGradient(colors: [.petalDeep, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                LinearGradient(colors: [Color(red: 0.19, green: 0.20, blue: 0.29).opacity(0.40), .black.opacity(0.30), Color(red: 0.08, green: 0.13, blue: 0.24).opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }.clipped()
        }.ignoresSafeArea()
    }

    private func toggleShuffle() {
        player.setShuffle(!player.shuffle)
    }

    private func cycleRepeat() {
        let next: RepeatMode = player.repeatMode == .off ? .all : (player.repeatMode == .all ? .one : .off)
        player.repeatMode = next
        store.updateSettings { $0.repeatMode = next }
    }
}

struct QueueView: View {
    @EnvironmentObject var player: AudioEngine
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, song in
                    HStack(spacing: 10) {
                        ArtworkView(song.artworkKey).frame(width: 40, height: 40)
                        VStack(alignment: .leading) {
                            Text(song.displayTitle).font(.subheadline).lineLimit(1)
                            Text(song.displayArtist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if index == player.currentIndex {
                            Image(systemName: "waveform").foregroundColor(.petalPink)
                                .frame(width: 28)
                        } else {
                            Button { player.removeFromQueue(id: song.id) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                        }
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 30, height: 34)
                            .contentShape(Rectangle())
                            .accessibilityLabel(Text("Reordenar"))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let selected = song
                        player.currentIndex = index
                        player.play(song: selected, context: player.queue)
                        presentation.wrappedValue.dismiss()
                    }
                }
                .onMove(perform: move)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(L("queue"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("clear_upcoming")) { player.clearUpcoming() }
                        .disabled(player.currentIndex + 1 >= player.queue.count)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("done")) { presentation.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func move(from source: IndexSet, to destination: Int) {
        player.moveQueue(from: source, to: destination)
    }
}

// Slim glass-style track with touch and VoiceOver adjustment.
private struct PlayerTrackSlider: View {
    @Binding var value: Double
    let maximum: Double
    let thumb: Bool
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var editing = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fraction = min(1, max(0, value / max(maximum, 0.001)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.23)).frame(height: 6)
                Capsule().fill(Color.white.opacity(0.84)).frame(width: width * CGFloat(fraction), height: 6)
                if thumb {
                    Circle().fill(Color.white.opacity(0.92)).frame(width: 12, height: 12)
                        .offset(x: min(width - 12, max(0, width * CGFloat(fraction) - 6)))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                if !editing { editing = true; onEditingChanged(true) }
                value = Double(min(1, max(0, gesture.location.x / width))) * maximum
            }.onEnded { _ in editing = false; onEditingChanged(false) })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel(Text(thumb ? "Volumen" : "Progreso de reproducción"))
        .accessibilityValue(Text("\(Int(value / max(maximum, 0.001) * 100))%"))
        .accessibilityAdjustableAction { direction in
            onEditingChanged(true)
            switch direction {
            case .increment: value = min(maximum, value + maximum / 20)
            case .decrement: value = max(0, value - maximum / 20)
            @unknown default: break
            }
            onEditingChanged(false)
        }
    }
}
