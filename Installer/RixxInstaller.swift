import SwiftUI
import UniformTypeIdentifiers
@main struct RixxInstaller: App {
 var body: some Scene { WindowGroup { InstallerView() } }
}
struct InstallerView: View {
 @State private var manifest = ""
 @State private var status = ""
 @State private var picker = false
 @Environment(\.openURL) private var openURL
 var body: some View {
  NavigationStack {
   Form {
    Section("Instalación nativa OTA") {
     TextField("URL HTTPS del manifiesto plist", text: $manifest).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
     Button("Instalar") { install() }.disabled(manifest.isEmpty)
    }
    Section("Archivo local") {
     Button("Seleccionar IPA") { picker = true }
     Text("Un IPA local necesita firma válida y alojamiento HTTPS con manifiesto OTA. Este prototipo no firma ni aloja archivos.")
    }
    Section("Estado") { Text(status.isEmpty ? "Listo" : status) }
   }.navigationTitle("Rixx Installer")
    .fileImporter(isPresented: $picker, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]) { result in
     switch result {
     case .success(let url): status = "Seleccionado: " + url.lastPathComponent + ". Requiere publicación OTA firmada."
     case .failure(let error): status = error.localizedDescription
     }
    }
  }
 }
 func install() {
  guard let source = URL(string: manifest.trimmingCharacters(in: .whitespacesAndNewlines)), source.scheme == "https", source.host != nil else { status = "URL HTTPS inválida"; return }
  var components = URLComponents()
  components.scheme = "itms-services"
  components.host = ""
  components.queryItems = [URLQueryItem(name: "action", value: "download-manifest"), URLQueryItem(name: "url", value: source.absoluteString)]
  guard let url = components.url else { status = "No se pudo construir la solicitud"; return }
  openURL(url) { accepted in status = accepted ? "Solicitud enviada a iOS. Comprueba la pantalla de inicio." : "iOS rechazó la solicitud." }
 }
}
