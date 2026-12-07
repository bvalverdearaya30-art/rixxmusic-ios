import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import CryptoKit

// Display-only typography shared by song lists, search, album cards and players.
// Reference screenshot sampled at RGB (155, 139, 140). Never rewrite MP3 tags.
enum MusicTypography {
    // One identical typeface, point size and weight for all browsing metadata.
    static let listPointSize: CGFloat = 13
    static let listTitleFont = Font.system(size: listPointSize, weight: .regular, design: .default)
    static let listArtistFont = listTitleFont
    static let listBadgeFont = Font.system(size: 10, weight: .regular, design: .default)

    static func listTitle(_ value: String) -> Text {
        styledListText(value, color: .primary)
    }

    static func listArtist(_ value: String) -> Text {
        styledListText(value, color: secondaryGray)
    }

    private static func styledListText(_ value: String, color: Color) -> Text {
        guard value.unicodeScalars.contains(where: { $0.value == explicitScalar }) else {
            return Text(value).font(listTitleFont).foregroundColor(color)
        }
        var result = Text("")
        var buffer = ""
        for character in value {
            if isExplicit(character) {
                if !buffer.isEmpty {
                    result = result + Text(buffer).font(listTitleFont).foregroundColor(color)
                    buffer.removeAll(keepingCapacity: true)
                }
                result = result + Text(Image(systemName: "e.square.fill"))
                    .font(listBadgeFont).foregroundColor(secondaryGray).baselineOffset(1.5)
            } else {
                buffer.append(character)
            }
        }
        if !buffer.isEmpty {
            result = result + Text(buffer).font(listTitleFont).foregroundColor(color)
        }
        return result
    }

    static let secondaryGray = Color(red: 155.0 / 255, green: 139.0 / 255, blue: 140.0 / 255)
    private static let explicitScalar: UInt32 = 0x1F174

    private static func isExplicit(_ character: Character) -> Bool {
        character.unicodeScalars.first?.value == explicitScalar
    }

    // Render the existing enclosed E as a monochrome SF Symbol, rather than
    // letting the emoji font force its original colors. Leave normal E intact.
    static func title(_ value: String, badgeFont: Font? = nil) -> Text {
        guard value.unicodeScalars.contains(where: { $0.value == explicitScalar }) else {
            return Text(value)
        }
        var result = Text("")
        var buffer = ""
        for character in value {
            if isExplicit(character) {
                if !buffer.isEmpty {
                    result = result + Text(buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
                let badge = Text(Image(systemName: "e.square.fill")).foregroundColor(secondaryGray)
                result = result + (badgeFont.map { badge.font($0) } ?? badge)
            } else {
                buffer.append(character)
            }
        }
        if !buffer.isEmpty { result = result + Text(buffer) }
        return result
    }

    static func secondary(_ value: String) -> Text {
        title(value).foregroundColor(secondaryGray)
    }

    // Match the inline symbol's width for the full-player scrolling labels.
    static func measuredWidth(_ value: String, font: UIFont) -> CGFloat {
        guard value.unicodeScalars.contains(where: { $0.value == explicitScalar }) else {
            return (value as NSString).size(withAttributes: [.font: font]).width
        }
        var width: CGFloat = 0
        var buffer = ""
        let badgeWidth = UIImage(systemName: "e.square.fill",
            withConfiguration: UIImage.SymbolConfiguration(font: font))?.size.width ?? font.pointSize
        for character in value {
            if isExplicit(character) {
                width += (buffer as NSString).size(withAttributes: [.font: font]).width + badgeWidth
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(character)
            }
        }
        return width + (buffer as NSString).size(withAttributes: [.font: font]).width
    }
}

final class ArtworkCache {
    static let shared = ArtworkCache()
    private let cache = NSCache<NSString, UIImage>()
    private init() { cache.totalCostLimit = 48 * 1024 * 1024; cache.countLimit = 350 }
    static func fingerprint(_ data: Data?) -> String {
        guard let data = data else { return "none" }
        let sample = Data(data.prefix(4096)) + Data(data.suffix(4096))
        return "\(data.count)-\(SHA256.hash(data: sample))"
    }
    static func aspectRatio(_ data: Data?) -> CGFloat {
        guard let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return 1 }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let isRotated = (5...8).contains(orientation)
        return isRotated ? CGFloat(height / width) : CGFloat(width / height)
    }

    func cachedImage(_ data: Data?, pixels: Int) -> UIImage? {
        guard let data else { return nil }
        return cache.object(forKey: "\(Self.fingerprint(data))-\(pixels)" as NSString)
    }

    func image(_ data: Data?, pixels: Int = 900) -> UIImage? {
        guard let data = data else { return nil }
        let key = "\(Self.fingerprint(data))-\(pixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        return image
    }
}


struct ArtworkView: View {
    let data: Data?
    let cornerRadius: CGFloat
    let contentMode: ContentMode
    let thumbnailPixels: Int?
    @State private var cachedImage: UIImage?

    init(_ data: Data?, cornerRadius: CGFloat = 8, contentMode: ContentMode = .fill,
         thumbnailPixels: Int? = nil) {
        self.data = data
        self.cornerRadius = cornerRadius
        self.contentMode = contentMode
        self.thumbnailPixels = thumbnailPixels
    }

    var body: some View {
        GeometryReader { geometry in
        let pixels = thumbnailPixels ?? (geometry.size.width <= 100 ? 180 : 1000)
        Group {
            if let image = cachedImage {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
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
        .frame(width: geometry.size.width, height: geometry.size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: ArtworkCache.fingerprint(data) + "-" + String(pixels)) {
            let source = data
            if let image = ArtworkCache.shared.cachedImage(source, pixels: pixels) {
                if !Task.isCancelled { cachedImage = image }
                return
            }
            cachedImage = nil
            let image = await Task.detached(priority: .utility) {
                guard source != nil else { return nil as UIImage? }
                return ArtworkCache.shared.image(source, pixels: pixels)
            }.value
            if !Task.isCancelled { cachedImage = image }
        }
        }
    }
}

private struct MiniPlayerProgress: View {
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject var clock: PlaybackClock
    private var progressFraction: CGFloat {
        guard clock.duration.isFinite, clock.duration > 0, clock.progress.isFinite else { return 0 }
        return CGFloat(min(1, max(0, clock.progress / clock.duration)))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(store.settings.accentColor.color)
                    .frame(width: geometry.size.width * progressFraction)
            }
        }
        .frame(height: 2)
    }
}

// Shared geometry for the persistent mini player and its full-player collapse.
// Reference: 1170px-wide iPhone capture (3x), tab glass inset ~21pt,
// Apple Music compact player height ~48pt. Keep the existing 4pt bottom gap.
enum MiniPlayerLayout {
    static let horizontalInset: CGFloat = 21
    static let height: CGFloat = 48
    static let contentHeight: CGFloat = 44
    static let cornerRadius: CGFloat = height / 2
    static let artworkSize: CGFloat = 30
    static let artworkLeading: CGFloat = 17
    static let artworkTop: CGFloat = (contentHeight - artworkSize) / 2
    static let artworkRadius: CGFloat = 8
    // Equal center-to-center spacing with extra clearance for the right capsule end.
    static let transportWidth: CGFloat = 40
    static let transportTrailing: CGFloat = 17
    static let skipSymbolSize: CGFloat = 15
}

struct MiniPlayer: View {
    @EnvironmentObject var player: AudioEngine
    var onOpenFullPlayer: (() -> Void)? = nil
    var usesSystemAccessoryGlass = false
    // Used only by the closing morph, which animates its own artwork into this slot.
    var transitionArtworkHidden = false

    var body: some View {
        Group {
            if let song = player.currentSong {
                HStack(spacing: 0) {
                    Button {
                        if let onOpenFullPlayer { onOpenFullPlayer() }
                        else { player.showFullPlayer = true }
                    } label: {
                        HStack(spacing: 8) {
                            ArtworkView(song.artworkData, cornerRadius: MiniPlayerLayout.artworkRadius)
                                .frame(width: MiniPlayerLayout.artworkSize, height: MiniPlayerLayout.artworkSize)
                                .overlay(RoundedRectangle(cornerRadius: MiniPlayerLayout.artworkRadius).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                                .opacity(transitionArtworkHidden ? 0 : 1)

                            VStack(alignment: .leading, spacing: 2) {
                                MusicTypography.title(song.displayTitle, badgeFont: .system(size: 11, weight: .regular))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                MusicTypography.secondary(song.displayArtist)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .layoutPriority(1)

                            Spacer(minLength: 2)
                        }
                        .padding(.leading, MiniPlayerLayout.artworkLeading)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: MiniPlayerLayout.contentHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L("now_playing")))

                    HStack(spacing: 0) {
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: MiniPlayerLayout.skipSymbolSize, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: MiniPlayerLayout.transportWidth, height: MiniPlayerLayout.contentHeight, alignment: .center)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(L("previous")))

                        Button { player.playPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: MiniPlayerLayout.transportWidth, height: MiniPlayerLayout.contentHeight, alignment: .center)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(L(player.isPlaying ? "pause" : "play")))

                        Button { player.next() } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: MiniPlayerLayout.skipSymbolSize, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: MiniPlayerLayout.transportWidth, height: MiniPlayerLayout.contentHeight, alignment: .center)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(L("next")))
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, MiniPlayerLayout.transportTrailing)
                }
                .frame(height: MiniPlayerLayout.height, alignment: .top)
                .overlay(alignment: .bottom) {
                    MiniPlayerProgress(clock: player.clock)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 4)
                        .allowsHitTesting(false)
                }
                .transition(.move(edge: .bottom))
            }
        }
        .animation(.easeInOut, value: player.currentSong?.id)
        .modifier(MiniPlayerGlass(usesSystemAccessoryGlass: usesSystemAccessoryGlass))
    }
}

private struct MiniPlayerGlass: ViewModifier {
    let usesSystemAccessoryGlass: Bool
    private let shape = Capsule()

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if usesSystemAccessoryGlass {
                // The native tab accessory supplies its own Liquid Glass material.
                content
            } else {
                content.glassEffect(.clear, in: shape)
            }
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

struct CollectionDetailHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    let artworkData: Data?
    let title: String
    let subtitle: String
    let isDisabled: Bool
    let isAddDisabled: Bool
    let onShuffle: () -> Void
    let onPlay: () -> Void
    let onAdd: () -> Void
    var usesAlbumLayout = false

    var body: some View {
        VStack(spacing: 0) {
            if usesAlbumLayout {
                let side = UIScreen.main.bounds.width * (463.0 / 710.0)
                ArtworkView(artworkData, cornerRadius: 9, contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipped()
            } else {
                ArtworkView(artworkData, cornerRadius: 4, contentMode: .fit)
                    .aspectRatio(ArtworkCache.aspectRatio(artworkData), contentMode: .fit)
                    .frame(maxWidth: .infinity)
            }

            MusicTypography.title(title)
                .font(usesAlbumLayout ? .system(size: 19, weight: .bold) : .title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, usesAlbumLayout ? 22 : 46)

            (usesAlbumLayout ? Text(subtitle).foregroundColor(.white) : MusicTypography.secondary(subtitle))
                .font(.system(size: usesAlbumLayout ? 16 : 17, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .padding(.top, usesAlbumLayout ? 5 : 4)

            HStack(spacing: 14) {
                circularAction("shuffle", label: L("shuffle"), disabled: isDisabled, action: onShuffle)

                Button(action: onPlay) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(L("play"))
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(width: 160, height: 48)
                    .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)

                circularAction("plus", label: L("add_to_playlist"), disabled: isAddDisabled, action: onAdd)
            }
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func circularAction(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.10), in: Circle())
                .foregroundColor(colorScheme == .light ? .black : .white)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(Text(label))
    }
}

private extension View {
    @ViewBuilder
    func musicRowSeparatorLeading() -> some View {
        if #available(iOS 16.0, *) {
            self.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        } else {
            self
        }
    }
}

struct SongRow: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    let song: Song
    let context: [Song]
    var onPlay: ((Song) -> Void)? = nil
    // Set only for album track lists. Other lists retain their artwork.
    var albumTrackNumber: Int? = nil
    var albumPrimaryArtist: String? = nil
    @State private var editing = false
    @State private var playlistRequest: PlaylistAddRequest?
    @State private var albumDestination: AlbumGroup?

    private var currentSong: Song { store.song(withID: song.id) ?? song }
    private var titleLineHeight: CGFloat {
        ceil(UIFont.systemFont(ofSize: MusicTypography.listPointSize, weight: .regular).lineHeight)
    }
    // As in an album track list, omit only a redundant sole album artist.
    // Guest credits and a different artist must still appear underneath.
    private var showsArtistLine: Bool {
        guard albumTrackNumber != nil, let albumPrimaryArtist,
              !albumPrimaryArtist.isEmpty else { return true }
        let names = SongArtistCredits.names(in: currentSong.displayArtist)
        return names.count != 1 ||
            SongArtistCredits.normalized(names[0]) != SongArtistCredits.normalized(albumPrimaryArtist)
    }
    private var albumNavigationActive: Binding<Bool> {
        Binding(
            get: { albumDestination != nil },
            set: { if !$0 { albumDestination = nil } }
        )
    }

    var body: some View {
        HStack(alignment: albumTrackNumber == nil ? .center : .top, spacing: 12) {
            Button {
                if let onPlay { onPlay(currentSong) }
                else { player.play(song: currentSong, context: context) }
            } label: {
                HStack(alignment: albumTrackNumber == nil ? .center : .top,
                       spacing: albumTrackNumber == nil ? 12 : 6) {
                    if let albumTrackNumber {
                        // Center the dot and number within precisely the same
                        // title-height band, whether the subtitle exists or not.
                        HStack(alignment: .center, spacing: 12) {
                            Circle()
                                .fill(MusicTypography.secondaryGray)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(String(currentSong.track > 0 ? currentSong.track : albumTrackNumber))
                                .font(MusicTypography.listTitleFont)
                                .monospacedDigit()
                                .foregroundColor(MusicTypography.secondaryGray)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: 18, alignment: .leading)
                        }
                        .frame(height: titleLineHeight, alignment: .center)
                    } else {
                        ArtworkView(currentSong.artworkData).frame(width: 48, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        MusicTypography.listTitle(currentSong.displayTitle)
                            .lineLimit(1)
                            .frame(height: albumTrackNumber == nil ? nil : titleLineHeight, alignment: .center)
                        if showsArtistLine {
                            MusicTypography.listArtist(albumTrackNumber != nil ? currentSong.displayArtist : "\(currentSong.displayArtist) · \(currentSong.displayAlbum)")
                                .lineLimit(1)
                        }
                    }
                    .musicRowSeparatorLeading()
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button { player.playNext(song: currentSong) } label: { Label(L("play_next"), systemImage: "text.insert") }
                Button { store.toggleFavorite(currentSong.id) } label: {
                    Label(store.isFavorite(currentSong.id) ? L("remove_from_favorites") : L("add_to_favorites"),
                          systemImage: store.isFavorite(currentSong.id) ? "heart.fill" : "heart")
                }
                Button { playlistRequest = PlaylistAddRequest(songIDs: [currentSong.id]) } label: { Label(L("add_to_playlist"), systemImage: "music.note.list") }
                Button { editing = true } label: { Label(L("edit_metadata"), systemImage: "square.and.pencil") }
                Button(role: .destructive) { store.delete(song: currentSong) } label: {
                    Label(L("remove_from_library"), systemImage: "trash")
                }
                if let album = store.albumGroup(containing: currentSong.id) {
                    Button { albumDestination = album } label: {
                        Label(L("go_to_album"), systemImage: "square.stack")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(albumTrackNumber != nil ? MusicTypography.secondaryGray : .accentColor)
                    .frame(height: albumTrackNumber != nil ? titleLineHeight : nil)
                    .padding(.leading, 4)
            }
        }
        .background {
            NavigationLink(
                destination: Group {
                    if let albumDestination {
                        AlbumDetailView(album: albumDestination)
                    } else {
                        EmptyView()
                    }
                },
                isActive: albumNavigationActive
            ) {
                EmptyView()
            }
            .hidden()
        }
        .sheet(isPresented: $editing) { MetadataEditorView(song: currentSong) }
        .sheet(item: $playlistRequest) { request in PlaylistPickerView(songIDs: request.songIDs) }
    }
}

struct SongSortMenu: View {
    let mode: SortMode
    let direction: SortDirection
    var includesManual = false
    let onChange: (SortMode, SortDirection) -> Void

    var body: some View {
        Menu {
            Section {
                option(L("sort_recently_added"), selected: mode == .dateAdded && direction == .descending) {
                    onChange(.dateAdded, .descending)
                }
                option(L("sort_last_modified"), selected: mode == .dateModified && direction == .descending) {
                    onChange(.dateModified, .descending)
                }
                option(L("sort_oldest_first"), selected: mode == .dateAdded && direction == .ascending) {
                    onChange(.dateAdded, .ascending)
                }
                option(L("sort_title"), selected: mode == .title && direction == .ascending) {
                    onChange(.title, .ascending)
                }
                option(L("sort_artist"), selected: mode == .artist && direction == .ascending) {
                    onChange(.artist, .ascending)
                }
                option(L("sort_album"), selected: mode == .album && direction == .ascending) {
                    onChange(.album, .ascending)
                }
                option(L("sort_duration"), selected: mode == .duration && direction == .descending) {
                    onChange(.duration, .descending)
                }
                if includesManual {
                    option(L("sort_manual"), selected: mode == .manual) {
                        onChange(.manual, .ascending)
                    }
                }
            } header: {
                Text(L("sort_by"))
            }
            if mode != .manual {
                Menu {
                    directionOption(.ascending)
                    directionOption(.descending)
                } label: {
                    Text(L("sort_direction"))
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .foregroundColor(.accentColor)
        }
        .accessibilityLabel(Text(L("sort_by")))
    }

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                MusicTypography.title(title)
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }
        }
    }

    private func directionOption(_ value: SortDirection) -> some View {
        Button {
            onChange(mode, value)
        } label: {
            HStack {
                Text(value.label)
                Spacer()
                if direction == value { Image(systemName: "checkmark") }
            }
        }
    }
}

struct PlaylistSortMenu: View {
    let mode: PlaylistListSortMode
    let direction: SortDirection
    let onChange: (PlaylistListSortMode, SortDirection) -> Void

    var body: some View {
        Menu {
            Section {
                option(L("sort_recent_playlists"), selected: mode == .dateCreated && direction == .descending) {
                    onChange(.dateCreated, .descending)
                }
                option(L("sort_last_modified"), selected: mode == .dateModified && direction == .descending) {
                    onChange(.dateModified, .descending)
                }
                option(L("sort_oldest_playlists"), selected: mode == .dateCreated && direction == .ascending) {
                    onChange(.dateCreated, .ascending)
                }
                option(L("sort_playlist_name"), selected: mode == .name && direction == .ascending) {
                    onChange(.name, .ascending)
                }
            } header: {
                Text(L("sort_by"))
            }
            Menu {
                directionOption(.ascending)
                directionOption(.descending)
            } label: {
                Text(L("sort_direction"))
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .foregroundColor(.accentColor)
        }
        .accessibilityLabel(Text(L("sort_by")))
    }

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                MusicTypography.title(title)
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }
        }
    }

    private func directionOption(_ value: SortDirection) -> some View {
        Button {
            onChange(mode, value)
        } label: {
            HStack {
                Text(value.label)
                Spacer()
                if direction == value { Image(systemName: "checkmark") }
            }
        }
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    @Binding var imageData: Data?
    @Environment(\.presentationMode) private var presentation

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoPicker
        init(_ parent: PhotoPicker) { self.parent = parent }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            if let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        let target = self.parent
                        DispatchQueue.main.async { target.imageData = image.jpegData(compressionQuality: 0.9) }
                    }
                }
            }
            parent.presentation.wrappedValue.dismiss()
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

func formattedTime(_ value: Double) -> String {
    guard value.isFinite, value >= 0 else { return "0:00" }
    let total = Int(value)
    return String(format: "%d:%02d", total / 60, total % 60)
}
