import SwiftUI
import PhotosUI
import UIKit

struct ArtworkView: View {
    let data: Data?
    let cornerRadius: CGFloat

    init(_ data: Data?, cornerRadius: CGFloat = 8) {
        self.data = data
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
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
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: AudioEngine

    var body: some View {
        Group {
            if let song = player.currentSong {
                HStack(spacing: 12) {
                    Button { player.showFullPlayer = true } label: {
                        ArtworkView(song.artworkData, cornerRadius: 12)
                            .frame(width: 54, height: 54)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(song.displayArtist)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 16) {
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill")
                                .font(.title3)
                                .foregroundColor(.primary)
                        }
                        Button { player.playPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.petalPink, in: Circle())
                        }
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                                .foregroundColor(.primary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial).opacity(0.72) }
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                .transition(.move(edge: .bottom))
            }
        }
        .animation(.easeInOut, value: player.currentSong?.id)
    }
}

struct SongRow: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    let song: Song
    let context: [Song]
    @State private var editing = false
    @State private var showingPlaylists = false

    var body: some View {
        HStack(spacing: 12) {
            Button { player.play(song: song, context: context) } label: {
                HStack(spacing: 12) {
                    ArtworkView(song.artworkData).frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.displayTitle).font(.body.weight(.medium)).lineLimit(1)
                        Text("\(song.displayArtist) · \(song.displayAlbum)").font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            Menu {
                Button { player.playNext(song: song) } label: { Label(L("play_next"), systemImage: "text.insert") }
                Button { store.toggleFavorite(song.id) } label: {
                    Label(store.isFavorite(song.id) ? L("remove_from_favorites") : L("add_to_favorites"),
                          systemImage: store.isFavorite(song.id) ? "heart.fill" : "heart")
                }
                Button { showingPlaylists = true } label: { Label(L("add_to_playlist"), systemImage: "music.note.list") }
                Button { editing = true } label: { Label(L("edit_metadata"), systemImage: "square.and.pencil") }
                Button(role: .destructive) { store.delete(song: song) } label: {
                    Label(L("remove_from_library"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(.petalPink)
                    .padding(.leading, 4)
            }
        }
        .sheet(isPresented: $editing) { MetadataEditorView(song: song) }
        .sheet(isPresented: $showingPlaylists) { PlaylistPickerView(songIDs: [song.id]) }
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
