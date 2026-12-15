import SwiftUI
import UIKit
import MediaPlayer
import AVFoundation
import AVKit

struct FullPlayerView: View {
    @EnvironmentObject var player: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var showSing = false
    @State private var showQueue = false
    var miniPlayerBounds: CGRect = .zero
    @State private var dismissOffset: CGFloat = 0
    @State private var panelBounds: CGRect = .zero
    @State private var artworkBounds: CGRect = .zero
    @State private var collapse: PlayerCollapseGeometry?
    @State private var collapseProgress: CGFloat = 0
    @Environment(\.colorScheme) private var underlyingColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showEqualizer = false
    @State private var playlistRequest: PlaylistAddRequest?
    @State private var editingSong: Song?
    @State private var albumDestination: AlbumGroup?

    private var song: Song? { player.currentSong }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ZStack {
                backgroundArtwork
                if let song {
                    let layout = FullPlayerReferenceLayout(
                        width: geo.size.width, availableHeight: geo.size.height,
                        top: max(0, geo.frame(in: .global).minY), bottom: geo.safeAreaInsets.bottom)
                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .topLeading) {
                            Button { beginDismiss() } label: {
                                Capsule().fill(Color.white.opacity(0.50))
                                    .frame(width: layout.x(103), height: 4)
                                    .frame(width: max(100, layout.x(150)), height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(Text("Cerrar reproductor"))
                            .highPriorityGesture(dismissDrag)
                            .position(x: layout.x(355), y: layout.y(97))

                            ArtworkView(song.artworkData, cornerRadius: 9)
                                .frame(width: layout.artworkSide, height: layout.artworkSide)
                                .shadow(color: .black.opacity(0.20), radius: 14, y: 7)
                                .background {
                                    GeometryReader { artworkGeo in
                                        Color.clear.preference(key: FullPlayerArtworkBoundsKey.self,
                                            value: artworkGeo.frame(in: .named("rixx-full-player-artwork")))
                                    }
                                }
                                .opacity(collapse == nil ? 1 : 0)
                                .contentShape(Rectangle())
                                .highPriorityGesture(dismissDrag)
                                .position(x: layout.x(355), y: layout.y(485))

                            HStack(alignment: .center, spacing: 2) {
                                VStack(alignment: .leading, spacing: 1) {
                                    MarqueeSongTitle(text: song.displayTitle).id(song.id)
                                    MarqueeArtistName(text: song.displayArtist).id(song.id)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Button { store.toggleFavorite(song.id) } label: {
                                    Image(systemName: store.isFavorite(song.id) ? "star.fill" : "star")
                                        .font(.system(size: 18, weight: .regular))
                                        .foregroundStyle(.white)
                                        .frame(width: 30, height: 30)
                                        .background(Color.white.opacity(0.16), in: Circle())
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
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 30, height: 30)
                                        .background(Color.white.opacity(0.16), in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }.accessibilityLabel(Text("Más opciones"))
                            }
                            .frame(width: layout.x(613))
                            .position(x: layout.x(361.5), y: layout.y(918))

                            PlaybackProgressView(clock: player.clock, player: player)
                                .id(song.id)
                                .frame(width: layout.x(600), height: 48, alignment: .top)
                                .position(x: layout.x(355), y: layout.y(1024) + 10)

                            Button { player.previous() } label: {
                                Image(systemName: "backward.fill").font(.system(size: 26))
                                    .frame(width: 60, height: 60).contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: .white.opacity(0.92)))
                            .accessibilityLabel(Text("Anterior"))
                            .position(x: layout.x(172), y: layout.y(1189))
                            Button { player.toggle() } label: {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 40))
                                    .frame(width: 60, height: 60).contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: .white.opacity(0.92)))
                            .accessibilityLabel(Text(player.isPlaying ? "Pausar" : "Reproducir"))
                            .position(x: layout.x(355), y: layout.y(1189))
                            Button { player.next() } label: {
                                Image(systemName: "forward.fill").font(.system(size: 26))
                                    .frame(width: 60, height: 60).contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: .white.opacity(0.92)))
                            .accessibilityLabel(Text("Siguiente"))
                            .position(x: layout.x(538), y: layout.y(1189))

                            PlaybackVolumeView()
                                .frame(width: layout.x(600), height: 28)
                                .position(x: layout.x(355), y: layout.y(1345))

                            // Five equally spaced centers, symmetric about the screen center.
                            Button { cycleRepeat() } label: {
                                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                    .font(.system(size: 20, weight: .regular))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: FullPlayerFooterStyle.iconTint,
                                selected: player.repeatMode != .off))
                            .accessibilityLabel(Text("Repetir"))
                            .position(x: layout.x(115), y: layout.y(1420))
                            Button { toggleShuffle() } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 20, weight: .regular))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: FullPlayerFooterStyle.iconTint,
                                selected: player.shuffle))
                            .accessibilityLabel(Text("Aleatorio"))
                            .position(x: layout.x(235), y: layout.y(1420))
                            SingButton(sing: player.sing, tint: store.settings.accentColor.color) { showSing = true }
                                .position(x: layout.x(355), y: layout.y(1420))
                            AirPlayRoutePickerView()
                                .frame(width: 44, height: 44)
                                .accessibilityLabel(Text("AirPlay"))
                                .position(x: layout.x(475), y: layout.y(1420))
                            Button { showQueue = true } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 21, weight: .regular))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FullPlayerIconButtonStyle(restingColor: FullPlayerFooterStyle.iconTint,
                                selected: showQueue))
                            .accessibilityLabel(Text(L("queue")))
                            .position(x: layout.x(595), y: layout.y(1420))
                        }
                        .frame(width: layout.width, height: layout.canvasHeight)
                    }
                } else {
                    VStack(spacing: 16) {
                        Button { beginDismiss() } label: {
                            Capsule().fill(Color.white.opacity(0.48)).frame(width: 34, height: 5)
                                .frame(maxWidth: .infinity).frame(height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text("Cerrar reproductor"))
                        .highPriorityGesture(dismissDrag)
                        Text(L("no_songs"))
                        Spacer()
                    }
                }
                }
                .coordinateSpace(name: "rixx-full-player-artwork")
                .onPreferenceChange(FullPlayerArtworkBoundsKey.self) { bounds in
                    if !bounds.isEmpty { artworkBounds = bounds }
                }
                .foregroundColor(.white)
                .buttonStyle(.plain)
                .environment(\.colorScheme, .dark)
                .mask {
                    RoundedRectangle(cornerRadius: min(38, dismissOffset * 0.45), style: .continuous)
                        .ignoresSafeArea()
                }
                .offset(y: collapse.map { $0.card(at: collapseProgress).minY } ?? dismissOffset)
                .opacity(collapse == nil ? 1 : max(0, 1 - collapseProgress * 2.5))

                if let collapse {
                    PlayerCollapseOverlay(geometry: collapse, progress: collapseProgress,
                        underlyingColorScheme: underlyingColorScheme)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onAppear { panelBounds = geo.frame(in: .global) }
            .onChange(of: geo.frame(in: .global)) { panelBounds = $0 }
        }
        .allowsHitTesting(collapse == nil)
        .statusBarHidden(false)
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showSing) {
            SingPanel(sing: player.sing).tint(store.settings.accentColor.color)
        }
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
                        .padding(.horizontal, MiniPlayerLayout.horizontalInset)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    // Track the artwork/header drag interactively, regardless of velocity.
    // Keep the sliders and transport buttons independent of this gesture.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let y = value.translation.height
                let x = abs(value.translation.width)
                guard collapse == nil, dismissOffset > 0 || (y > 0 && y > x) else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    dismissOffset = max(0, y)
                }
            }
            .onEnded { value in
                let y = value.translation.height
                let x = abs(value.translation.width)
                let committed = y >= 55 && y > x
                let flicked = y >= 18 && y > x && value.predictedEndTranslation.height >= 110
                if committed || flicked {
                    beginDismiss()
                } else {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) {
                        dismissOffset = 0
                    }
                }
            }
    }

    private func beginDismiss() {
        guard collapse == nil else { return }
        guard !reduceMotion, let song, !panelBounds.isEmpty, !miniPlayerBounds.isEmpty else {
            player.showFullPlayer = false
            return
        }

        let destination = miniPlayerBounds.offsetBy(dx: -panelBounds.minX, dy: -panelBounds.minY)
        let startY = min(dismissOffset, destination.minY)
        let fallbackLayout = FullPlayerReferenceLayout(
            width: panelBounds.width, availableHeight: panelBounds.height,
            top: max(0, panelBounds.minY), bottom: 0)
        let artSide = fallbackLayout.artworkSide
        let fallbackArtwork = CGRect(x: (panelBounds.width - artSide) / 2,
            y: fallbackLayout.y(485) - artSide / 2, width: artSide, height: artSide)
        let geometry = PlayerCollapseGeometry(
            startCard: CGRect(x: 0, y: startY, width: panelBounds.width, height: panelBounds.height),
            endCard: destination,
            startArtwork: artworkBounds.isEmpty ? fallbackArtwork : artworkBounds,
            artwork: ArtworkCache.shared.image(song.artworkData, pixels: 1000),
            backdrop: ArtworkCache.shared.image(song.artworkData, pixels: 400),
            startRadius: min(38, startY * 0.45)
        )
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            collapseProgress = 0
            collapse = geometry
        }
        // The same short, responsive settling animation is used for slow drags,
        // quick flicks and the close button, independent of gesture velocity.
        let closeDuration: Double = 0.24
        let closeAnimation = Animation.timingCurve(0.18, 0.72, 0.28, 1, duration: closeDuration)
        // Let the morph's initial geometry mount before animating its endpoint.
        DispatchQueue.main.async {
            guard collapse != nil, player.showFullPlayer else { return }
            if #available(iOS 17.0, *) {
                withAnimation(closeAnimation, completionCriteria: .logicallyComplete) {
                    collapseProgress = 1
                } completion: {
                    finishDismiss()
                }
            } else {
                withAnimation(closeAnimation) { collapseProgress = 1 }
                DispatchQueue.main.asyncAfter(deadline: .now() + closeDuration) { finishDismiss() }
            }
        }
    }

    private func finishDismiss() {
        // Swap the morph for the actual Liquid Glass mini player in one frame,
        // without the root's usual slide-out transition.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            player.showFullPlayer = false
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

// The two user-supplied screenshots are 710 x 1536. Normalize the reference
// coordinates to the actual player area, including its safe-area origin.
private struct FullPlayerReferenceLayout {
    let width: CGFloat
    let availableHeight: CGFloat
    let top: CGFloat
    let bottom: CGFloat

    private var fullHeight: CGFloat {
        max(availableHeight + top + bottom, width * 1536 / 710)
    }
    var canvasHeight: CGFloat { max(availableHeight, fullHeight - top - bottom) }
    var artworkSide: CGFloat { min(x(626), fullHeight * 626 / 1536) }
    func x(_ coordinate: CGFloat) -> CGFloat { coordinate * width / 710 }
    func y(_ coordinate: CGFloat) -> CGFloat { coordinate * fullHeight / 1536 - top }
}

private struct FullPlayerArtworkBoundsKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

private struct PlayerCollapseGeometry {
    let startCard: CGRect
    let endCard: CGRect
    let startArtwork: CGRect
    let artwork: UIImage?
    let backdrop: UIImage?
    let startRadius: CGFloat

    private func interpolate(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func interpolate(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: interpolate(a.minX, b.minX, t), y: interpolate(a.minY, b.minY, t),
            width: interpolate(a.width, b.width, t), height: interpolate(a.height, b.height, t))
    }

    func card(at t: CGFloat) -> CGRect { interpolate(startCard, endCard, t) }
    func artwork(at t: CGFloat) -> CGRect {
        interpolate(startArtwork, CGRect(x: MiniPlayerLayout.artworkLeading, y: MiniPlayerLayout.artworkTop,
            width: MiniPlayerLayout.artworkSize, height: MiniPlayerLayout.artworkSize), t)
    }
    func radius(at t: CGFloat) -> CGFloat { interpolate(startRadius, MiniPlayerLayout.cornerRadius, t) }
}

// Animate the actual artwork and card toward the measured mini-player frame.
// The compact controls use the same MiniPlayer component, not a redesigned bar.
private struct PlayerCollapseOverlay: View, Animatable {
    let geometry: PlayerCollapseGeometry
    var progress: CGFloat
    let underlyingColorScheme: ColorScheme

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let t = min(1, max(0, progress))
        let card = geometry.card(at: t)
        let art = geometry.artwork(at: t)
        let backdropOpacity = Double(min(1, t * 5) * min(1, (1 - t) * 3))
        ZStack(alignment: .topLeading) {
            ZStack {
                Color.black
                if let image = geometry.backdrop {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.startCard.width, height: geometry.startCard.height)
                        .clipped().blur(radius: 55).scaleEffect(1.35).opacity(0.85)
                } else {
                    LinearGradient(colors: [.petalDeep, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                LinearGradient(colors: [
                    Color(red: 0.19, green: 0.20, blue: 0.29).opacity(0.40),
                    .black.opacity(0.30),
                    Color(red: 0.08, green: 0.13, blue: 0.24).opacity(0.65)
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: card.width, height: card.height, alignment: .top)
            .clipped()
            .opacity(backdropOpacity)

            MiniPlayer(transitionArtworkHidden: true)
                .environment(\.colorScheme, underlyingColorScheme)
                .frame(width: card.width, height: geometry.endCard.height, alignment: .top)
                .opacity(Double(min(1, t * 2.5)))

            Group {
                if let image = geometry.artwork {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        LinearGradient(colors: [.petalPink.opacity(0.9), .petalDeep.opacity(0.95)],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note")
                            .font(.system(size: 26, weight: .light))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: art.width, height: art.height)
            .clipShape(RoundedRectangle(cornerRadius: 16 + (MiniPlayerLayout.artworkRadius - 16) * t, style: .continuous))
            .position(x: art.midX, y: art.midY)
        }
        .frame(width: card.width, height: card.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: geometry.radius(at: t), style: .continuous))
        .position(x: card.midX, y: card.midY)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private enum FullPlayerMetadataStyle {
    // Sampled from the supplied Apple Music screenshot, full player only.
    static let artistTint = Color(red: 182.0 / 255, green: 190.0 / 255, blue: 167.0 / 255)
    static let badgeTint = Color(red: 205.0 / 255, green: 212.0 / 255, blue: 194.0 / 255)
    static let badgeSize: CGFloat = 14
    static func text(_ value: String, font: Font, color: Color) -> Text {
        guard value.unicodeScalars.contains(where: { $0.value == 0x1F174 }) else {
            return Text(value).font(font).foregroundColor(color)
        }
        var result = Text("")
        var buffer = ""
        for character in value {
            if character.unicodeScalars.first?.value == 0x1F174 {
                if !buffer.isEmpty {
                    result = result + Text(buffer).font(font).foregroundColor(color)
                    buffer.removeAll(keepingCapacity: true)
                }
                result = result + Text(Image(systemName: "e.square.fill"))
                    .font(.system(size: badgeSize, weight: .regular))
                    .foregroundColor(badgeTint)
                    .baselineOffset(1.25)
            } else {
                buffer.append(character)
            }
        }
        if !buffer.isEmpty { result = result + Text(buffer).font(font).foregroundColor(color) }
        return result
    }

    static func measuredWidth(_ value: String, font: UIFont) -> CGFloat {
        guard value.unicodeScalars.contains(where: { $0.value == 0x1F174 }) else {
            return (value as NSString).size(withAttributes: [.font: font]).width
        }
        let badgeWidth = UIImage(systemName: "e.square.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: badgeSize, weight: .regular))?.size.width ?? badgeSize
        var width: CGFloat = 0
        var buffer = ""
        for character in value {
            if character.unicodeScalars.first?.value == 0x1F174 {
                width += (buffer as NSString).size(withAttributes: [.font: font]).width + badgeWidth
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(character)
            }
        }
        return width + (buffer as NSString).size(withAttributes: [.font: font]).width
    }
}

private struct MarqueeSongTitle: View {
    let text: String

    private let font = UIFont.systemFont(ofSize: 19, weight: .regular)

    var body: some View {
        MarqueeText(
            text: text,
            font: .system(size: 19, weight: .regular, design: .default),
            measurementFont: font,
            color: .white,
            lineLimit: 1,
            lineHeight: 22,
            scrollingHeight: 22
        )
        .frame(height: 22, alignment: .leading)
    }
}

private struct MarqueeArtistName: View {
    let text: String

    private let font = UIFont.systemFont(ofSize: 19, weight: .light)

    var body: some View {
        MarqueeText(
            text: text,
            font: .system(size: 19, weight: .light, design: .default),
            measurementFont: font,
            color: FullPlayerMetadataStyle.artistTint,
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
        FullPlayerMetadataStyle.measuredWidth(text, font: measurementFont)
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
                FullPlayerMetadataStyle.text(text, font: font, color: color)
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
        FullPlayerMetadataStyle.text(text, font: font, color: color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityHidden(true)
    }
}

private enum PlaybackBarStyle {
    static let restingHeight: CGFloat = 6
    static let activeHeight: CGFloat = 12
    static let spring = Animation.spring(response: 0.28, dampingFraction: 0.85, blendDuration: 0.12)
    static func track(_ active: Bool) -> Color { Color.white.opacity(0.16) }
    static func fill(_ active: Bool) -> Color { active ? .white : Color.white.opacity(0.55) }
}

private struct PlaybackCapsuleTrack: View {
    let width: CGFloat
    let fraction: CGFloat
    let active: Bool
    var body: some View {
        let w = max(0, width)
        let f = min(1, max(0, fraction))
        ZStack(alignment: .leading) {
            Capsule().fill(PlaybackBarStyle.track(active))
            Capsule().fill(PlaybackBarStyle.fill(active)).frame(width: w * f)
        }
        .frame(width: w, height: active ? PlaybackBarStyle.activeHeight : PlaybackBarStyle.restingHeight)
        .animation(PlaybackBarStyle.spring, value: active)
    }
}

private struct PlaybackProgressView: View {
    @ObservedObject var clock: PlaybackClock
    let player: AudioEngine
    @State private var dragging: Double?
    private var maximum: Double { max(1, clock.duration) }
    private var elapsed: Double { min(maximum, max(0, dragging ?? clock.progress)) }
    var body: some View {
        VStack(spacing: 2) {
            PlayerTrackSlider(value: Binding(get: { elapsed }, set: { dragging = $0 }), maximum: maximum, onEditingChanged: { editing in
                if !editing, let value = dragging { player.seek(to: value); dragging = nil }
            })
            HStack { Text(formattedTime(elapsed)); Spacer(); Text("-" + formattedTime(maximum - elapsed)) }
                .font(.system(size: 10, weight: .regular).monospacedDigit()).foregroundColor(.white.opacity(0.45))
                .overlay(alignment: .center) {
                    HStack(spacing: 2) {
                        Path { p in
                            // Double-D silhouette, traced from the supplied reference.
                            let w: CGFloat = 12.5
                            let h: CGFloat = 8.9
                            let shoulder: CGFloat = w * 0.101
                            let tip: CGFloat = w * 0.455
                            let k: CGFloat = 0.55228475
                            for mirrored in [false, true] {
                                func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                                    CGPoint(x: mirrored ? w - x : x, y: y)
                                }
                                p.move(to: pt(0, 0))
                                p.addLine(to: pt(shoulder, 0))
                                p.addCurve(to: pt(tip, h / 2),
                                    control1: pt(shoulder + (tip - shoulder) * k, 0),
                                    control2: pt(tip, h / 2 * (1 - k)))
                                p.addCurve(to: pt(shoulder, h),
                                    control1: pt(tip, h / 2 * (1 + k)),
                                    control2: pt(shoulder + (tip - shoulder) * k, h))
                                p.addLine(to: pt(0, h))
                                p.closeSubpath()
                            }
                        }
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 12.5, height: 8.9)
                        .accessibilityHidden(true)
                        Text("Dolby Atmos")
                            .font(.system(size: 11.5, weight: .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                    }
                    .foregroundColor(.white.opacity(0.45))
                    .frame(width: 88, height: 13, alignment: .center)
                    .accessibilityLabel("Dolby Atmos, etiqueta visual")
                    .allowsHitTesting(false)
                }
        }
    }
}

private struct PlaybackVolumeView: View {
    @State private var level: Float = AVAudioSession.sharedInstance().outputVolume
    @State private var active = false
    @State private var volumeController = SystemVolumeController()

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(active ? .white : .white.opacity(0.55))
                .frame(width: 18, height: 28, alignment: .center)
                .padding(.trailing, 6)
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                ZStack {
                    PlaybackCapsuleTrack(width: width, fraction: CGFloat(Double(level)), active: active)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                    if !active { active = true }
                    let next = Float(min(1, max(0, gesture.location.x / width)))
                    if level != next { level = next }
                    volumeController.setVolume(next)
                }.onEnded { _ in active = false })
            }
            .frame(height: 28)
            .background {
                HiddenSystemVolumeSlider(controller: volumeController, level: $level, active: $active)
                    // Keep the native volume control in the actual player window
                    // at a normal size and opacity, even in a hosted multitasking scene.
                    // Its track and thumb are transparent; the SwiftUI design stays on top.
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .allowsHitTesting(false)
            }
            .accessibilityLabel(Text(L("device_volume")))
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(active ? .white : .white.opacity(0.55))
                .frame(width: 22, height: 28, alignment: .center)
                .padding(.leading, 10)
        }
        .foregroundColor(.white.opacity(0.55))
    }
}

// Colors sampled from the Apple Music reference's lower controls.
// Explicit style prevents the system's pressed gray overlay or circle.
private struct FullPlayerIconButtonStyle: ButtonStyle {
    let restingColor: Color
    var selected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(configuration.isPressed || selected ? .white : restingColor)
    }
}

private enum FullPlayerFooterStyle {
    static let iconTint = Color(red: 143.0 / 255, green: 143.0 / 255, blue: 131.0 / 255)
    static let airPlayTint = UIColor(red: 165.0 / 255, green: 167.0 / 255, blue: 162.0 / 255, alpha: 1)
}

private struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView(frame: .zero)
        view.backgroundColor = .clear
        view.tintColor = FullPlayerFooterStyle.airPlayTint
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        view.delegate = context.coordinator
        DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
            if let view { coordinator?.attach(to: view) }
        }
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.activeTintColor = .white
        context.coordinator.attach(to: uiView)
    }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        private weak var picker: AVRoutePickerView?
        private weak var button: UIButton?
        private var presenting = false

        private func findButton(in view: UIView) -> UIButton? {
            if let button = view as? UIButton { return button }
            for child in view.subviews {
                if let found = findButton(in: child) { return found }
            }
            return nil
        }

        func attach(to view: AVRoutePickerView) {
            picker = view
            guard let candidate = findButton(in: view), button !== candidate else { return }
            button = candidate
            candidate.adjustsImageWhenHighlighted = false
            candidate.showsTouchWhenHighlighted = false
            candidate.addTarget(self, action: #selector(press), for: [.touchDown, .touchDragEnter])
            candidate.addTarget(self, action: #selector(restoreRouteTint), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        }

        @objc private func press() {
            picker?.tintColor = .white
        }

        @objc private func restoreRouteTint() {
            if !presenting { picker?.tintColor = FullPlayerFooterStyle.airPlayTint }
        }

        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            presenting = true
            routePickerView.tintColor = .white
        }

        func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            presenting = false
            routePickerView.tintColor = FullPlayerFooterStyle.airPlayTint
        }
    }
}

// System volume still routes through MPVolumeView/UISlider so hardware and route
// behavior remain native. Touch handling lives in SwiftUI for smooth tracking;
// KVO updates are ignored while dragging to avoid feedback lag.
private final class SystemVolumeController {
    weak var volumeView: MPVolumeView?
    weak var slider: UISlider?

    func capture(from view: MPVolumeView) {
        volumeView = view
        if let found = view.embeddedVolumeSlider() {
            slider = found
        }
    }

    func refreshSlider() {
        guard let view = volumeView else { return }
        if let found = view.embeddedVolumeSlider() {
            slider = found
        }
    }

    func setVolume(_ value: Float) {
        let clamped = min(1, max(0, value))
        refreshSlider()
        guard let slider else { return }
        if abs(slider.value - clamped) > 0.0001 {
            slider.value = clamped
            slider.sendActions(for: .valueChanged)
        }
    }
}

private extension UIView {
    func embeddedVolumeSlider() -> UISlider? {
        if let slider = self as? UISlider { return slider }
        for subview in subviews {
            if let found = subview.embeddedVolumeSlider() { return found }
        }
        return nil
    }
}

private struct HiddenSystemVolumeSlider: UIViewRepresentable {
    let controller: SystemVolumeController
    @Binding var level: Float
    @Binding var active: Bool
    func makeCoordinator() -> Coordinator { Coordinator(controller: controller, level: $level, active: $active) }

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 160, height: 28))
        view.showsVolumeSlider = true
        view.showsRouteButton = false
        view.alpha = 1
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        let clearTrack = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
            .resizableImage(withCapInsets: .zero, resizingMode: .stretch)
        let clearThumb = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
        for state in [UIControl.State.normal, .highlighted, .selected, .disabled] {
            view.setVolumeThumbImage(clearThumb, for: state)
            view.setMinimumVolumeSliderImage(clearTrack, for: state)
            view.setMaximumVolumeSliderImage(clearTrack, for: state)
        }
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        context.coordinator.attach(uiView)
    }

    static func dismantleUIView(_ uiView: MPVolumeView, coordinator: Coordinator) { coordinator.stopObserving() }

    final class Coordinator: NSObject {
        let controller: SystemVolumeController
        @Binding var level: Float
        @Binding var active: Bool
        private weak var volumeView: MPVolumeView?
        private var observation: NSKeyValueObservation?
        private var foregroundObserver: NSObjectProtocol?

        init(controller: SystemVolumeController, level: Binding<Float>, active: Binding<Bool>) {
            self.controller = controller
            _level = level
            _active = active
        }

        func attach(_ view: MPVolumeView) {
            volumeView = view
            controller.capture(from: view)
            if observation == nil { startObserving() }
            // MPVolumeView may create its internal slider asynchronously.
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                self.controller.capture(from: view)
            }
        }

        private func startObserving() {
            observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.initial, .new]) { [weak self] session, _ in
                DispatchQueue.main.async {
                    guard let self, !self.active else { return }
                    let v = session.outputVolume
                    if self.level != v { self.level = v }
                }
            }
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                if let view = self.volumeView { self.controller.capture(from: view) }
                let v = AVAudioSession.sharedInstance().outputVolume
                if !self.active, self.level != v { self.level = v }
                // Re-capture after return from background in case MPVolumeView rebuilt its slider.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self, let view = self.volumeView else { return }
                    self.controller.capture(from: view)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, let view = self.volumeView else { return }
                    self.controller.capture(from: view)
                }
            }
        }

        func stopObserving() {
            observation?.invalidate(); observation = nil
            if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
            foregroundObserver = nil
        }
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
                        Button {
                            guard player.queue.indices.contains(index), index > player.currentIndex else { return }
                            player.selectQueueIndex(index)
                        } label: {
                            queueRow(player.queue[index], current: false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                MusicTypography.listTitle(song.displayTitle)
                MusicTypography.listArtist(song.displayArtist)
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
                                    MusicTypography.listTitle(song.displayTitle).foregroundColor(.primary)
                                    MusicTypography.listArtist(song.displayArtist)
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

// Slim glass-style track with touch and VoiceOver adjustment.
private struct PlayerTrackSlider: View {
    @Binding var value: Double
    let maximum: Double
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var editing = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fraction = min(1, max(0, value / max(maximum, 0.001)))
            PlaybackCapsuleTrack(width: width, fraction: CGFloat(fraction), active: editing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                    if !editing { editing = true; onEditingChanged(true) }
                    value = Double(min(1, max(0, gesture.location.x / width))) * maximum
                }.onEnded { _ in editing = false; onEditingChanged(false) })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel(Text("Progreso de reproducción"))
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

private struct SingButton: View {
    @ObservedObject var sing: Sing
    let tint: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: sing.active ? "mic.fill" : "mic")
                .font(.system(size:20,weight:.regular))
                .frame(width:44,height:44)
                .contentShape(Rectangle())
                .overlay {
                    if let progress = sing.progress {
                        Circle().trim(from:0,to:CGFloat(progress)).stroke(tint,lineWidth:2)
                            .frame(width:34,height:34).rotationEffect(.degrees(-90))
                    }
                }
        }
        .buttonStyle(FullPlayerIconButtonStyle(restingColor: sing.active ? tint : FullPlayerFooterStyle.iconTint))
        .accessibilityLabel(Text("RixxMusic Sing"))
    }
}
