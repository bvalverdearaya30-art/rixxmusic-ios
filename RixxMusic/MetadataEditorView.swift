import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum MetadataEditorSheet: String, Identifiable {
    case photos
    case originalMP3

    var id: String { rawValue }
}

struct MetadataEditorView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @Environment(\.presentationMode) private var presentation
    let song: Song
    @State private var sourceSong: Song

    @State private var title: String
    @State private var artist: String
    @State private var album: String
    @State private var genre: String
    @State private var year: String
    @State private var track: String
    @State private var cover: Data?
    @State private var albumCover: Data?
    @State private var applyToAlbum = false
    @State private var pickerTarget = 0
    @State private var showingFiles = false
    @State private var activeSheet: MetadataEditorSheet?
    @State private var showOriginalRelinkButton = false
    @State private var message = ""
    @Simport SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum MetadataEditorSheet: String, Identifiable {
    case photos
    case originalMP3

    var id: String { rawValue }
}

struct MetadataEditorView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @Environment(\.presentationMode) private var presentation
    let song: Song
    @State private var sourceSong: Song

    @State private var title: String
    @State private var artist: String
    @State private var album: String
    @State private var genre: String
    @State private var year: String
    @State private var track: String
    @State private var cover: Data?
    @State private var albumCover: Data?
    @State private var applyToAlbum = false
    @State private var pickerTarget = 0
    @State private var showingFiles = false
    @State private var activeSheet: MetadataEditorSheet?
    @State private var showOriginalRelinkButton = false
    @State private var message = ""
    @State private var dismissAfterMessage = false
    @State private var isSaving = false
    @State private var detectedMetadata: [String: String]

    init(song: Song) {
        self.song = song
        _sourceSong = State(initialValue: song)
        _title = State(initialValue: song.title)
        _artist = State(initialValue: song.artist)
        _album = State(initialValue: song.album)
        _genre = State(initialValue: song.genre)
        _year = State(initialValue: song.year)
        _track = State(initialValue: song.track > 0 ? String(song.track) : "")
        _cover = State(initialValue: song.artworkData)
        _albumCover = State(initialValue: song.artworkData)
        _detectedMetadata = State(initialValue: song.extraMetadata ?? [:])
    }

    var body: some View {
        NavigationView {
            Form {
                Section(L("artwork")) {
                    HStack(spacing: 16) {
                        Button { pickerTarget = 0; activeSheet = .photos } label: {
                            VStack {
                                ArtworkView(cover, cornerRadius: 10).frame(width: 84, height: 84)
                                Text(L("choose_photo")).font(.caption2)
                            }
                        }
                        Button { pickerTarget = 1; activeSheet = .photos } label: {
                            VStack {
                                ArtworkView(albumCover, cornerRadius: 10).frame(width: 84, height: 84)
                                Text(L("album_artwork")).font(.caption2)
                            }
                        }
                    }
                    Button(L("choose_file")) { pickerTarget = 2; showingFiles = true }
                    Toggle("Aplicar portada a todo el álbum", isOn: $applyToAlbum)
                        .font(.caption)
                }

                if sourceSong.fileName.lowercased().hasSuffix(".mp3"),
                   showOriginalRelinkButton || !store.hasOriginalMP3Access(for: sourceSong.id) {
                    Section {
                        Button(L("link_original_mp3")) { activeSheet = .originalMP3 }
                        Text(L("link_original_mp3_note"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Editar metadatos") {
                    MetadataFieldEditor(label: "Nombre de la canción", placeholder: L("title"), text: $title)
                    MetadataFieldEditor(label: "Artistas", placeholder: L("artist"), text: $artist)
                    MetadataFieldEditor(label: "Nombre del álbum", placeholder: L("album"), text: $album)
                    MetadataFieldEditor(label: "Género", placeholder: L("genre"), text: $genre)
                    MetadataFieldEditor(label: "Año", placeholder: L("year"), text: $year, keyboard: .numberPad)
                    MetadataFieldEditor(label: "Número de pista", placeholder: L("track"), text: $track, keyboard: .numberPad)
                }

                if !detectedMetadata.isEmpty {
                    Section("Metadatos ID3 detectados") {
                        ForEach(detectedMetadata.keys.sorted(), id: \.self) { key in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(prettyID3Name(for: key))
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Text(detectedMetadata[key] ?? "")
                                    .font(.body)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    Text("Los metadatos mostrados se leen del archivo MP3 guardado.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(L("edit_metadata"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { presentation.wrappedValue.dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button(L("save"), action: save) }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .photos:
                    PhotoPicker(imageData: pickerTarget == 1 ? $albumCover : $cover)
                case .originalMP3:
                    OpenInPlaceDocumentPicker(
                        contentTypes: [UTType(filenameExtension: "mp3") ?? .audio],
                        allowsMultipleSelection: false,
                        onPick: { urls in
                            activeSheet = nil
                            guard let url = urls.first else { return }
                            do {
                                try store.attachOriginalMP3(at: url, to: sourceSong)
                                showOriginalRelinkButton = false
                                dismissAfterMessage = false
                                message = L("metadata_original_linked")
                            } catch {
                                dismissAfterMessage = false
                                message = error.localizedDescription
                            }
                        },
                        onCancel: { activeSheet = nil }
                    )
                }
            }
            .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let scoped = url.startAccessingSecurityScopedResource()
                    let data = try? Data(contentsOf: url)
                    if scoped { url.stopAccessingSecurityScopedResource() }
                    if pickerTarget == 1 { albumCover = data } else { cover = data }
                }
            }
            .alert(L("save"), isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
                Button(L("done")) {
                    if dismissAfterMessage { presentation.wrappedValue.dismiss() }
                }
            } message: { Text(message) }
        }
    }

    private func save() {
        isSaving = true
        defer { isSaving = false }

        var updated = sourceSong
        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.album = album.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.genre = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.year = year.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.track = Int(track.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        updated.artworkData = cover

        let result: MetadataUpdateResult
        do {
            result = try store.update(song: updated)
        } catch {
            dismissAfterMessage = false
            message = "\(L("metadata_save_failed"))\n\(error.localizedDescription)"
            return
        }

        // Refresh from independent readback / store state.
        let refreshed = store.song(withID: updated.id) ?? updated
        sourceSong = refreshed
        detectedMetadata = MP3Tags.read(refreshed.fileURL(store.musicDirectory)).text

        var albumFailures: [String] = []
        var albumSourceWarnings: [String] = []
        if applyToAlbum {
            let art = albumCover ?? cover
            let originalAlbum = song.album
            for other in store.library.songs where other.album == originalAlbum && other.id != song.id {
                var copy = other
                copy.artworkData = art
                do {
                    let r = try store.update(song: copy)
                    if let err = r.sourceWriteError {
                        albumSourceWarnings.append("\(other.displayTitle): \(err.localizedDescription)")
                    }
                } catch {
                    albumFailures.append("\(other.displayTitle): \(error.localizedDescription)")
                }
            }
        }

        if player.currentSong?.id == song.id { player.currentSong = store.song(withID: song.id) ?? refreshed }
        dismissAfterMessage = result.sourceWriteError == nil && albumFailures.isEmpty
        if let sourceWriteError = result.sourceWriteError {
            showOriginalRelinkButton = true
            message = "\(L("metadata_saved_local_only"))\n\(sourceWriteError.localizedDescription)"
        } else {
            message = result.updatedExternalOriginal ? L("edited_note") : L("metadata_saved_managed_file")
        }
        if !albumSourceWarnings.isEmpty {
            message += "\n\n\(L("metadata_album_source_partial_failure"))\n\(albumSourceWarnings.joined(separator: "\n"))"
        }
        if !albumFailures.isEmpty {
            dismissAfterMessage = false
            message += "\n\n\(L("metadata_album_partial_failure"))\n\(albumFailures.joined(separator: "\n"))"
        }
    }

    private func refreshDetectedMetadataFromFile() {
        let current = store.song(withID: song.id) ?? sourceSong
        let url = current.fileURL(store.musicDirectory)
        let tags = MP3Tags.read(url)
        if !tags.text.isEmpty {
            detectedMetadata = tags.text
        } else {
            detectedMetadata = current.extraMetadata ?? [:]
        }
        sourceSong = current
    }

    private func prettyID3Name(for key: String) -> String {
        switch key {
        case "TIT2", "v1title": return "Nombre de la canción"
        case "TPE1", "v1artist": return "Artistas"
        case "TPE2", "albumArtist": return "Artista del álbum"
        case "TALB", "v1album": return "Nombre del álbum"
        case "TCON", "v1genre": return "Género"
        case "TDRC", "TYER", "v1year": return "Año"
        case "TRCK", "v1track": return "Número de pista"
        case "TPOS", "disc": return "Disco"
        case "TCOM", "composer": return "Compositor"
        case "featuring": return "Featuring"
        case "lyrics": return "Letra"
        default: return key
        }
    }
}

private struct MetadataFieldEditor: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 4)
    }
}

