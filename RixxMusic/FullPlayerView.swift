import SwiftUI
import UIKit
import MediaPlayer
import AVFoundation
import AVKit

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var showQueue = false
    @State private var showEqualizer = false
    @State private var playlistRequest: PlaylistAddRequest?
    @State private var editingSong: Song?
    @State private var albumDestination: AlbumGroup?

    private var song: Song? { player.currentSong }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backgroundArtwork
                if let song {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            Button { player.showFullPlayer = false } label: {
                                Capsule().fill(Color.white.opacity(0.40)).frame(width: 36, height: 4)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28, alignment: .top)
                                    .padding(.top, 7)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(Text("Cerrar reproductor"))
                            .simultaneousGesture(dismissDrag)
                            let side = max(100, min(geo.size.width * 0.86, geo.size.height * 0.43))
                            ArtworkView(song.artworkData, cornerRadius: 16)
                                .frame(width: side, height: side)
                                .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
                                .padding(.top, 2)
                                .padding(.bottom, 28)
                                .contentShape(Rectangle())
                                .simultaneousGesture(dismissDrag)
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    MarqueeSongTitle(text: song.displayTitle)
                                        .id(song.id)
                                    MarqueeArtistName(text: song.displayArtist)
                                        .id(song.id)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Button { store.toggleFavorite(song.id) } label: {
                                    Image(systemName: store.isFavorite(song.id) ? "star.fill" : "star")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 30, height: 30)
                                        .background(.white.opacity(0.14), in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }.accessibilityLabel(Text(L("favorites")))
                                Menu {
                                    Button { showEqualizer = true } label: { Label("Ecualizador", systemImage: "slider.vertical.3") }
                                    Button { editingSong = song } label: { Label(L("edit_metadata"), systemImage: "square.and.pencil") }
                                    Button { playlistRequest = PlaylistAddRequest(songIDs: [song.id]) } label: { Label(L("add_to_playlist"), systemImage: "music.note.list") }
                                    Button { player.playNext(song: song) } label: { Label(L("play_next"), systemImage: "text.insert") }
                                    if let album = store.albumGroup(containing: song.id) {
                                        Button { albumDestination = album } label: {
                                            Label(L("go_to_album"), systemImage: "square.stack")
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 30, height: 30)
                                        .background(.white.opacity(0.14), in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }.accessibilityLabel(Text("Más opciones"))
                            }
                            PlaybackProgressView(clock: player.clock, player: player).id(song.id).padding(.top, 28)
                            HStack(spacing: max(12, min(64, geo.size.width * 0.26 - 48))) {
                                Button { player.previous() } label: {
                                    Image(systemName: "backward.fill").font(.system(size: 24))
                                        .frame(width: 48, height: 48).contentShape(Rectangle())
                                }
                                .accessibilityLabel(Text("Anterior"))
                                Button { player.toggle() } label: {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 32))
                                        .frame(width: 48, height: 48).contentShape(Rectangle())
                                }
                                .accessibilityLabel(Text(player.isPlaying ? "Pausar" : "Reproducir"))
                                Button { player.next() } label: {
                                    Image(systemName: "forward.fill").font(.system(size: 24))
                                        .frame(width: 48, height: 48).contentShape(Rectangle())
                                }
                                .accessibilityLabel(Text("Siguiente"))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 88)
                            .padding(.top, 6)
                            PlaybackVolumeView().padding(.top, 12)
                            HStack {
                                Button { cycleRepeat() } label: {
                                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                        .foregroundColor(.white.opacity(player.repeatMode == .off ? 0.55 : 1))
                                        .frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text("Repetir"))
                                Button { toggleShuffle() } label: {
                                    Image(systemName: "shuffle").foregroundColor(.white.opacity(player.shuffle ? 1 : 0.55))
                                        .frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text("Aleatorio"))
                                Button { showQueue = true } label: {
                                    Image(systemName: "list.bullet").frame(width: 44, height: 44)
                                }.frame(maxWidth: .infinity).accessibilityLabel(Text(L("queue")))
                                AirPlayRoutePickerView()
                                    .frame(width: 44, height: 44)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(Text("AirPlay"))
                            }.font(.system(size: 23, weight: .medium))
                                .padding(.top, 32)
                        }
                        .padding(.horizontal, max(24, geo.size.width * 0.08)).padding(.bottom, 14)
                        .frame(minHeight: geo.size.height, alignment: .top)
                    }
                } else {
                    VStack(spacing: 16) {
                        Button { player.showFullPlayer = false } label: {
                            Capsule().fill(Color.white.opacity(0.48)).frame(width: 34, height: 5)
                                .frame(maxWidth: .infinity).frame(height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text("Cerrar reproductor"))
                        .simultaneousGesture(dismissDrag)
                        Text(L("no_songs"))
                        Spacer()
                    }
                }
            }
        }
        .foregroundColor(.white)
        .buttonStyle(.plain)
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showEqualizer) { NavigationView { EqualizerView().toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("done")) { showEqualizer = false } } } }.navigationViewStyle(.stack) }
        .sheet(item: $playlistRequest) { request in PlaylistPickerView(songIDs: request.songIDs) }
        .sheet(item: $editingSong) { song in MetadataEditorView(song: song) }
        .sheet(item: $albumDestination) { album in
            NavigationView {
                AlbumDetailView(album: album)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button(L("done")) { albumDestination = nil }
                        }
                    }
            }
            .navigationViewStyle(.stack)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.currentSong != nil {
                    MiniPlayer(onOpenFullPlayer: { albumDestination = nil })
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    // Only the header and artwork accept the dismissal gesture. Playback sliders
    // and buttons retain their original gestures, and audio is not stopped.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 15, coordinateSpace: .global)
            .onEnded { value in
                let y = value.translation.height
                let x = abs(value.translation.width)
                if y > 55 && y > x * 1.3 {
                    player.showFullPlayer = false
                }
            }
    }

    private var backgroundArtwork: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let data = song?.artworkData, let image = ArtworkCache.shared.image(data, pixels: 400) {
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

private struct MarqueeSongTitle: View {
    let text: String

    private let font = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private let swiftUIFont = Font.system(size: 18, weight: .semibold)

    var body: some View {
        MarqueeText(
            text: text,
            font: swiftUIFont,
            measurementFont: font,
            color: .white,
            lineLimit: 1,
            lineHeight: 23,
            scrollingHeight: 23
        )
    }
}

private struct MarqueeArtistName: View {
    let text: String

    private let font = UIFont.systemFont(ofSize: 17)

    var body: some View {
        MarqueeText(
            text: text,
            font: .system(size: 17),
            measurementFont: font,
            color: .white.opacity(0.65),
            lineLimit: 1,
            lineHeight: 22,
            scrollingHeight: 22
        )
        .frame(height: 22, alignment: .leading)
    }
}

private struct MarqueeText: View {
    let text: String
    let font: Font
    let measurementFont: UIFont
    let color: Color
    let lineLimit: Int
    let lineHeight: CGFloat
    let scrollingHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var availableWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private let gap: CGFloat = 36
    private let speed: CGFloat = 22
    private var textWidth: CGFloat {
        (text as NSString).size(withAttributes: [.font: measurementFont]).width
    }
    private var shouldScroll: Bool { !reduceMotion && availableWidth > 0 && textWidth > availableWidth }

    var body: some View {
        Group {
            if shouldScroll {
                MarqueeScrollingLabel(
                    text: text,
                    font: font,
                    color: color,
                    width: availableWidth,
                    height: lineHeight,
                    distance: textWidth + gap,
                    gap: gap,
                    speed: speed,
                    offset: $offset
                )
                .frame(height: scrollingHeight, alignment: .top)
            } else {
                Text(text)
                    .font(font)
                    .foregroundColor(color)
                    .lineLimit(lineLimit)
            }
        }
        .frame(height: scrollingHeight, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { availableWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { availableWidth = $0 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text))
    }
}

private struct MarqueeScrollingLabel: View {
    let text: String
    let font: Font
    let color: Color
    let width: CGFloat
    let height: CGFloat
    let distance: CGFloat
    let gap: CGFloat
    let speed: CGFloat
    @Binding var offset: CGFloat

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: gap) {
                label
                label
            }
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: offset)
            .frame(width: geometry.size.width, height: height, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .task(id: "\(text)-\(geometry.size.width)") {
                offset = 0
                let duration = Double(distance / speed)
                let movementNanoseconds = UInt64(duration * 1_000_000_000)
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 900_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.linear(duration: duration)) {
                            offset = -distance
                        }
                        try await Task.sleep(nanoseconds: movementNanoseconds)
                        guard !Task.isCancelled else { return }
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            offset = 0
                        }
                    } catch {
                        return
                    }
                }
            }
        }
        .frame(width: width)
    }

    private var label: some View {
        Text(text)
            .font(font)
            .foregroundColor(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityHidden(true)
    }
}

// Use the public system controls so iOS owns slider appearance and touch animations.
private struct PlaybackProgressView: View {
    @ObservedObject var clock: PlaybackClock
    let player: AudioEngine
    @State private var dragging: Double?
    @State private var isEditing = false

    private var maximum: Double { clock.duration.isFinite ? max(1, clock.duration) : 1 }
    private var elapsed: Double {
        let value = dragging ?? clock.progress
        return value.isFinite ? min(maximum, max(0, value)) : 0
    }

    var body: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { elapsed },
                    set: { value in
                        if isEditing {
                            dragging = value
                        } else {
                            // VoiceOver and other non-drag adjustments must seek too.
                            player.seek(to: value)
                        }
                    }
                ),
                in: 0...maximum,
                onEditingChanged: { editing in
                    if editing {
                        isEditing = true
                    } else {
                        if let target = dragging { player.seek(to: target) }
                        dragging = nil
                        isEditing = false
                    }
                }
            )
            .tint(.white)
            .frame(height: 28)
            .accessibilityLabel(Text("Progreso de reproducción"))
            HStack { Text(formattedTime(elapsed)); Spacer(); Text("-" + formattedTime(maximum - elapsed)) }
                .font(.caption2.monospacedDigit()).foregroundColor(.white.opacity(0.65))
        }
    }
}

private struct PlaybackVolumeView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .frame(width: 18, height: 28, alignment: .center)
            NativeSystemVolumeSlider()
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .accessibilityLabel(Text(L("device_volume")))
            Image(systemName: "speaker.wave.3.fill")
                .frame(width: 22, height: 28, alignment: .center)
        }
        .foregroundColor(.white.opacity(0.75))
    }
}

private struct NativeSystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsVolumeSlider = true
        view.showsRouteButton = false
        view.tintColor = .white
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

private struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView(frame: .zero)
        view.backgroundColor = .clear
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .white
        uiView.activeTintColor = .white
    }
}

struct QueueView: View {
    @EnvironmentObject var player: AudioEngine
    @Environment(\.presentationMode) private var presentation
    @State private var editing: EditMode = .active
    @State private var showSongSearch = false

    var body: some View {
        NavigationView {
            List {
                if let song = player.currentSong {
                    Section("Reproduciendo ahora") { queueRow(song, current: true) }
                }
                Section("A continuación") {
                    ForEach((min(player.currentIndex + 1, player.queue.count))..<player.queue.count, id: \.self) { index in
                        queueRow(player.queue[index], current: false)
                            .contentShape(Rectangle())
                            .onTapGesture { if !editing.isEditing { player.selectQueueIndex(index); presentation.wrappedValue.dismiss() } }
                    }
                    .onMove { offsets, destination in player.moveUpcoming(from: offsets, to: destination) }
                    .onDelete { offsets in
                        let first = player.currentIndex + 1
                        for index in offsets.sorted(by: >) { player.removeUpcoming(at: first + index) }
                    }
                }
            }
            .environment(\.editMode, $editing)
            .navigationTitle(L("queue"))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showSongSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel(Text(L("queue_search")))
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("done")) { presentation.wrappedValue.dismiss() } }
            }
        }.navigationViewStyle(.stack)
        .sheet(isPresented: $showSongSearch) { QueueSongSearchView() }
    }
    private func queueRow(_ song: Song, current: Bool) -> some View {
        HStack(spacing: 10) {
            ArtworkView(song.artworkData).frame(width: 40, height: 40)
            VStack(alignment: .leading) {
                Text(song.displayTitle).font(.subheadline)
                Text(song.displayArtist).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if current { Image(systemName: "waveform").foregroundColor(.white) }
        }
    }
}

// Search the complete library without leaving the queue or changing playback.
private struct QueueSongSearchView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioEngine
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var query = ""

    private var results: [Song] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        return store.sortedSongs().filter { song in
            [song.displayTitle, song.displayArtist, song.displayAlbum, song.originalName]
                .contains { $0.localizedStandardContains(term) }
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(L("search_songs"), text: $query)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }.accessibilityLabel(Text(L("clear_search")))
                    }
                }
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding()
                let matches = results
                if matches.isEmpty {
                    Text(L(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "queue_search_hint" : "no_results"))
                        .foregroundColor(.secondary).padding()
                    Spacer()
                } else {
                    List(matches) { song in
                        Button {
                            player.playNext(song: song)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                ArtworkView(song.artworkData).frame(width: 40, height: 40)
                                VStack(alignment: .leading) {
                                    Text(song.displayTitle).font(.subheadline).foregroundColor(.primary)
                                    Text(song.displayArtist).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "text.insert").foregroundColor(.white)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text(L("play_next")))
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(L("queue_search"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("cancel")) { dismiss() }
                }
            }
            .onAppear { searchFocused = true }
        }
        .navigationViewStyle(.stack)
    }
}
