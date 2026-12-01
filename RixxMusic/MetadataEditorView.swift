import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var showingOriginalImporter = false
    @State private var message = ""
    @State private var dismissAfterMessage = false
    @State private var detectedMetadata: [String: String]
    @State private var pendingUpdate: Song?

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
        _pendingUpdate = State(initialValue: nil)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(L("artwork")) {
                    HStack(spacing: 16) {
                        Button { pickerTarget = 0; showingPhotos = true } label: {
                            VStack {
                                ArtworkView(cover, cornerRadius: 10).frame(width: 84, height: 84)
                                Text(L("choose_photo")).font(.caption2)
                            }
                        }
                        Button { pickerTarget = 1; showingPhotos = true } label: {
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

                Section("Editar metadatos") {
                    MetadataFieldEditor(label: "Nombre de la canción", placeholder: L("title"), text: $title)
                    MetadataFieldEditor(label: "Artistas", placeholder: L("artist"), text: $artist)
                    MetadataFieldEditor(label: "Nombre del álbum", placeholder: L("album"), text: $album)
                    MetadataFieldEditor(label: "Género", placeholder: L("genre"), text: $genre)
                    MetadataFieldEditor(label: "Año", placeholder: L("year"), text: $year, keyboard: .numberPad)
                    MetadataFieldEditor(label: "Número de pista", placeholder: L("track"), text: $track, keyboard: .numberPad)
                }

                if song.fileName.lowercased().hasSuffix(".mp3"),
                   !store.hasOriginalMP3Access(for: song.id) {
                    Section {
                        Text(L("metadata_original_source_info"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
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
                    Text("Cada campo ahora indica claramente qué metadato estás editando.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(L("edit_metadata"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { presentation.wrappedValue.dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("save"), action: save) }
            }
            .sheet(isPresented: $showingPhotos) {
                PhotoPicker(imageData: pickerTarget == 1 ? $albumCover : $cover)
            }
            .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let scoped = url.startAccessingSecurityScopedResource()
                    let data = try? Data(contentsOf: url)
                    if scoped { url.stopAccessingSecurityScopedResource() }
                    if pickerTarget == 1 { albumCover = data } else { cover = data }
                }
            }
            .fileImporter(isPresented: $showingOriginalImporter, allowedContentTypes: sourceFileTypes,
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        try store.attachOriginalMP3(at: url, to: sourceSong)
                        if let pendingUpdate {
                            self.pendingUpdate = nil
                            save(pendingUpdate)
                        }
                    } catch {
                        dismissAfterMessage = false
                        message = "\(L("metadata_save_failed"))\n\(error.localizedDescription)"
                    }
                case .failure(let error):
                    dismissAfterMessage = false
                    message = error.localizedDescription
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
        var updated = sourceSong
        updated.title = title.trimmingCharacters(in: .whitespaces)
        updated.artist = artist.trimmingCharacters(in: .whitespaces)
        updated.album = album.trimmingCharacters(in: .whitespaces)
        updated.genre = genre.trimmingCharacters(in: .whitespaces)
        updated.year = year.trimmingCharacters(in: .whitespaces)
        updated.track = Int(track) ?? 0
        updated.artworkData = cover

        if updated.fileName.lowercased().hasSuffix(".mp3"),
           !store.hasOriginalMP3Access(for: updated.id) {
            pendingUpdate = updated
            showingOriginalImporter = true
            return
        }

        save(updated)
    }

    private func save(_ updated: Song) {
        do {
            if let tags = try store.update(song: updated) {
                detectedMetadata = tags.text
            }
        } catch let error as LibraryStoreError where error.requiresSourceSelection {
            pendingUpdate = updated
            showingOriginalImporter = true
            return
        } catch {
            dismissAfterMessage = false
            message = "\(L("metadata_save_failed"))\n\(error.localizedDescription)"
            return
        }
        sourceSong = store.song(withID: updated.id) ?? updated

        var albumFailures: [String] = []
        if applyToAlbum {
            for other in store.library.songs where other.album == song.album && other.id != song.id {
                var copy = other
                copy.artworkData = albumCover ?? cover
                do {
                    try store.update(song: copy)
                } catch {
                    albumFailures.append("\(other.displayTitle): \(error.localizedDescription)")
                }
            }
        }
        if player.currentSong?.id == song.id { player.currentSong = sourceSong }
        dismissAfterMessage = albumFailures.isEmpty
        message = albumFailures.isEmpty
            ? L("edited_note")
            : "\(L("edited_note"))\n\(L("metadata_album_partial_failure"))\n\(albumFailures.joined(separator: "\n"))"
    }

    private var sourceFileTypes: [UTType] {
        [UTType(filenameExtension: "mp3") ?? .audio]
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

struct MetadataFieldEditor: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.words)
        }
        .padding(.vertical, 4)
    }
}
