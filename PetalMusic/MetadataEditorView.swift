import SwiftUI

struct MetadataEditorView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: AudioEngine
    @Environment(\.presentationMode) private var presentation
    let song: Song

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
    @State private var message = ""

    init(song: Song) {
        self.song = song
        _title = State(initialValue: song.title)
        _artist = State(initialValue: song.artist)
        _album = State(initialValue: song.album)
        _genre = State(initialValue: song.genre)
        _year = State(initialValue: song.year)
        _track = State(initialValue: song.track > 0 ? String(song.track) : "")
        _cover = State(initialValue: song.artworkData)
        _albumCover = State(initialValue: song.artworkData)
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
                Section(L("edit_metadata")) {
                    TextField(L("title"), text: $title)
                    TextField(L("artist"), text: $artist)
                    TextField(L("album"), text: $album)
                    TextField(L("genre"), text: $genre)
                    TextField(L("year"), text: $year)
                        .keyboardType(.numberPad)
                    TextField(L("track"), text: $track)
                        .keyboardType(.numberPad)
                }
                Section {
                    Text(L("edited_note")).font(.caption).foregroundColor(.secondary)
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
            .alert(L("save"), isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
                Button(L("done")) { presentation.wrappedValue.dismiss() }
            } message: { Text(message) }
        }
    }

    private func save() {
        var updated = song
        updated.title = title.trimmingCharacters(in: .whitespaces)
        updated.artist = artist.trimmingCharacters(in: .whitespaces)
        updated.album = album.trimmingCharacters(in: .whitespaces)
        updated.genre = genre.trimmingCharacters(in: .whitespaces)
        updated.year = year.trimmingCharacters(in: .whitespaces)
        updated.track = Int(track) ?? 0
        updated.artworkData = cover
        store.update(song: updated)
        if applyToAlbum {
            for other in store.library.songs where other.album == song.album && other.id != song.id {
                var copy = other
                copy.artworkData = albumCover ?? cover
                store.update(song: copy)
            }
        }
        if player.currentSong?.id == song.id { player.currentSong = updated }
        message = L("edited_note")
    }
}
