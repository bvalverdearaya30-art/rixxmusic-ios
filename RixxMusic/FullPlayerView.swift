import SwiftUI

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var dragging: Double?
    @State private var showQueue = false
    @State private var showPlaylists = false
    @State private var editingSong: Song?

    private var song: Song? { player.currentSong }
    private var maxDuration: Double { max(1, player.duration > 0 ? player.duration : (song?.duration ?? 1)) }

    var body: some View {
        ZStack {
            backgroundArtwork
            VStack(spacing: 14) {
                HStack {
                    Button { player.showFullPlayer = false } label: {
                        Image(systemName: "chevron.down").font(.system(size: 22, weight: .semibold))
                    }
                    Spacer()
                    VStack(spacing: 1) {
                        Text(L("now_playing")).font(.caption2).foregroundColor(.white.opacity(0.65))
                        if !player.contextName.isEmpty {
                            Text(player.contextName).font(.caption.weight(.medium)).foregroundColor(.white.opacity(0.9)).lineLimit(1)
                        }
                    }
                    Spacer()
                    Button { showQueue = true } label: {
                        Image(systemName: "list.bullet").font(.system(size: 20))
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.top, safeInsets.top + 6)

                Spacer(minLength: 2)
                if let song {
                    ArtworkView(song.artworkData, cornerRadius: 22)
                        .frame(width: min(UIScreen.main.bounds.width - 64, 330),
                               height: min(UIScreen.main.bounds.width - 64, 330))
                        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                        .padding(.horizontal, 24)
                    VStack(spacing: 4) {
                        Text(song.displayTitle).font(.title2.weight(.bold)).foregroundColor(.white).lineLimit(1)
                        Text(song.displayArtist).font(.body).foregroundColor(.white.opacity(0.82)).lineLimit(1)
                        Text(song.displayAlbum).font(.caption).foregroundColor(.white.opacity(0.62)).lineLimit(1)
                    }
                    .padding(.horizontal, 24)

                    VStack(spacing: 2) {
                        Slider(value: Binding(get: { dragging ?? player.progress }, set: { dragging = $0 }),
                               in: 0...maxDuration,
                               onEditingChanged: { editing in
                                   if !editing, let value = dragging {
                                       player.seek(to: value)
                                       dragging = nil
                                   }
                               })
                        .accentColor(.petalPink)
                        HStack {
                            Text(formattedTime(dragging ?? player.progress)).font(.caption2.monospacedDigit())
                            Spacer()
                            Text(formattedTime(maxDuration)).font(.caption2.monospacedDigit())
                        }
                    }
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.horizontal, 24)

                    HStack(spacing: 22) {
                        Button { toggleShuffle() } label: {
                            Image(systemName: "shuffle").foregroundColor(player.shuffle ? .petalPink : .white.opacity(0.75))
                        }
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill").font(.system(size: 28)).foregroundColor(.white)
                        }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 62)).foregroundColor(.petalPink)
                        }
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill").font(.system(size: 28)).foregroundColor(.white)
                        }
                        Button { cycleRepeat() } label: {
                            Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                .foregroundColor(player.repeatMode == .off ? .white.opacity(0.75) : .petalPink)
                        }
                    }
                    .padding(.horizontal, 12)

                    HStack(spacing: 18) {
                        Button { store.toggleFavorite(song.id) } label: {
                            Image(systemName: store.isFavorite(song.id) ? "heart.fill" : "heart")
                                .font(.system(size: 22))
                                .foregroundColor(store.isFavorite(song.id) ? .petalPink : .white.opacity(0.8))
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "speaker.fill").foregroundColor(.white.opacity(0.7))
                            Slider(value: Binding(get: { player.volume }, set: { value in
                                player.volume = value
                                store.updateSettings { $0.volume = value }
                            }), in: 0...1).accentColor(.petalPink)
                            Image(systemName: "speaker.wave.3.fill").foregroundColor(.white.opacity(0.7))
                        }
                        Button { showPlaylists = true } label: {
                            Image(systemName: "text.badge.plus").foregroundColor(.white.opacity(0.85))
                        }
                        Button { editingSong = song } label: {
                            Image(systemName: "square.and.pencil").foregroundColor(.white.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, safeInsets.bottom + 14)
                } else {
                    Text(L("no_songs")).foregroundColor(.white)
                }
                Spacer(minLength: 0)
            }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showPlaylists) {
            if let song { PlaylistPickerView(songIDs: [song.id]) }
        }
        .sheet(item: $editingSong) { song in MetadataEditorView(song: song) }
    }

    private var safeInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first?.safeAreaInsets ?? .zero
    }

    private var backgroundArtwork: some View {
        ZStack {
            if let data = song?.artworkData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: UIScreen.main.bounds.width, height: UIScreen.main.bounds.height)
                    .blur(radius: 55).scaleEffect(1.4).opacity(0.55)
            } else {
                LinearGradient(colors: [.petalDeep, .black],
                               startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.85)
            }
            Color.black.opacity(0.35)
        }
    }

    private func toggleShuffle() {
        let value = !player.shuffle
        player.setShuffle(value)
        store.updateSettings { $0.shuffle = value }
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
                        ArtworkView(song.artworkData).frame(width: 40, height: 40)
                        VStack(alignment: .leading) {
                            Text(song.displayTitle).font(.subheadline)
                            Text(song.displayArtist).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if index == player.currentIndex {
                            Image(systemName: "waveform").foregroundColor(.petalPink)
                        } else {
                            Button { player.removeFromQueue(id: song.id) } label: {
                                Image(systemName: "xmark").foregroundColor(.secondary)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        player.currentIndex = index
                        player.play(song: song, context: player.queue)
                        presentation.wrappedValue.dismiss()
                    }
                }
            }
            .navigationTitle(L("queue"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("done")) { presentation.wrappedValue.dismiss() }
                }
            }
        }
    }
}
