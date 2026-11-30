# RixxMusic 1.0.8

Reproductor de música iOS nativo, escrito desde cero en Swift + SwiftUI + AVFoundation.
Bundle ID: `com.wiwyxuper.rixxmusic`. Sin suscripciones, compras, publicidad ni dependencias de terceros.

## Funciones implementadas

- Reproducción local de MP3, M4A, AAC, FLAC y WAV (AVFoundation; FLAC lee además etiquetas Vorbis y portadas PICTURE).
- Crossfade de hasta 30 s mediante dos `AVPlayer` simultáneos, exclusivamente en transiciones automáticas al final de una canción.
- Fade In y Fade Out independientes, activables y ajustables por separado.
- Cola de reproducción, aleatorio y repetición (desactivado / todo / una canción).
- Reproductor a pantalla completa con portada grande, fondo difuminado, título, artista, álbum, progreso interactivo, tiempos, volumen, corazón de favoritos, cola y acceso a metadatos.
- Minirreproductor persistente; volver a la biblioteca no interrumpe la música; tocar el minirreproductor reabre el reproductor completo.
- Metadatos sincronizados en biblioteca, reproductor, minirreproductor, favoritos, playlists y pantalla de bloqueo (`MPNowPlayingInfoCenter`).
- Importación desde Archivos (múltiples canciones y carpetas), detección de duplicados por SHA256 parcial + tamaño, lectura de metadatos y portadas, y guardado local dentro del contenedor de la app.
- Editor de metadatos: nombre, artista, álbum, género, año, pista y portadas (Fotos o Archivos), con opción de aplicar la portada a todo el álbum.
- Favoritos y playlists persistentes con portada personalizada, creación, renombrado, borrado, adición múltiple, reordenación y reproducción ordenada o aleatoria.
- Navegación con `TabView` nativo de SwiftUI; Liquid Glass lo proporciona el sistema operativo en las versiones compatibles.
- Menú: Canciones, Artistas, Álbumes, Carpetas, Playlists, Favoritos, Buscar y Ajustes. Orden persistente por fecha de alta/modificación, nombre, artista, álbum o duración, ascendente o descendente; orden manual dentro de cada playlist.
- Buscador de canciones, artistas, álbumes y playlists.
- Menú contextual por canción: editar, favorito, añadir a playlist, reproducir a continuación y eliminar.
- Temas claro / oscuro / sistema, español / inglés / sistema, crossfade, fundidos, idioma, ordenación persistentes y volumen multimedia del sistema mediante `MPVolumeView`.
- Copia de seguridad y restauración en ZIP con canciones, metadatos, favoritos, playlists y ajustes.
- Controles remotos de pantalla de bloqueo y Centro de control; categoría de audio `playback` con Bluetooth/A2DP y AirPlay del sistema.
- Diseño propio en tonos rosados, SF Symbols, esquinas redondeadas, animaciones y Material de iOS 15.

## Compilación

El IPA sin firmar se genera en GitHub Actions (`Build RixxMusic unsigned IPA`, `macos-latest`) porque el entorno local de desarrollo es Windows y no dispone de Xcode.

```bash
brew install xcodegen
xcodegen generate --spec project.yml
chmod +x Scripts/build_unsigned_ipa.sh
./Scripts/build_unsigned_ipa.sh
```

Resultado: `build/RixxMusic_1.0.8_unsigned.ipa` (sin `_CodeSignature`).

## Pruebas

El repositorio incluye tres pruebas unitarias en `Tests/`: escritura ID3 (cabecera, frames y conservación del audio), lectura de etiquetas Vorbis de FLAC y ciclo completo de copia/restauración ZIP. El workflow de lanzamiento las omite para no bloquear la generación del IPA; pueden ejecutarse manualmente en Xcode. La compilación de liberación se valida con `xcodebuild` para `generic/platform=iOS`.

## Instalación y firma

El IPA se entrega **sin firmar**. Para instalarlo:

1. **SideStore o AltStore**: añade el IPA, selecciona tu Apple ID de desarrollador gratuito y deja que la app lo firme y lo instale por Wi-Fi.
2. **LiveContainer**: importa el IPA desde la pestaña de apps de LiveContainer y ábrelo dentro de LiveContainer. La app usa solo APIs UIKit/AVFoundation públicas y no depende de entitlements de App Store, por lo que es compatible con el entorno de LiveContainer.
3. También se puede firmar con `ldid -S` / `codesign` en un Mac o con un certificado de desarrollador propio.

No se han usado APIs privadas ni parches de terceros.

## Limitaciones técnicas documentadas

- **No he podido probar la app en un iPhone real**: el entorno disponible es Windows sin Xcode ni simulador. La compilación se verifica en GitHub Actions con `xcodebuild`; la imagen, el audio, los gestos y la sincronización en pantalla de bloqueo requieren la comprobación del usuario en el dispositivo.
- **Escritura de metadatos dentro del archivo**: implementada para MP3 (ID3v2.4, incluida portada APIC). En M4A/AAC/FLAC/WAV los cambios se guardan en la biblioteca de la app y se reflejan en todas las pantallas y en la pantalla de bloqueo, pero no se reescribe el archivo original. No se ha implementado iCloud; las copias de seguridad se exportan como archivo ZIP compartible y se restauran desde Archivos.
- El ZIP de respaldo usa almacenamiento sin compresión, por lo que ocupa aproximadamente lo mismo que las canciones.
- Los cambios manuales no aplican crossfade; las transiciones automáticas, el volumen del dispositivo y el comportamiento dentro de LiveContainer deben verificarse en un iPhone real.

## Código fuente

`https://github.com/bvalverdearaya30-art/rixxmusic-ios`
