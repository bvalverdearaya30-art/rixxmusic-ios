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
- Importación desde Archivos con `UIDocumentPicker` en modo Open in Place, selección múltiple y carpetas; RixxMusic conserva una copia administrada y, para MP3, el acceso autorizado al original mediante bookmarks con ámbito de seguridad.
- Editor de metadatos: nombre, artista, álbum, género, año, pista y portadas (Fotos o Archivos), con opción de aplicar la portada a todo el álbum. Al guardar un MP3, escribe y relee las etiquetas ID3 de la copia administrada y actualiza también el original si iOS conserva el permiso.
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

La suite de `Tests/` cubre escritura y lectura ID3 v2.3/v2.4, portada, eliminación de etiquetas ID3v1 antiguas y conservación de los bytes de audio, además de lectura Vorbis de FLAC y copia/restauración ZIP. GitHub Actions ejecuta `xcodebuild test` en un simulador iOS antes de generar el IPA; si las pruebas fallan, la generación se detiene.

## Instalación y firma

El IPA se entrega **sin firmar**. Para instalarlo:

1. **SideStore o AltStore**: añade el IPA, selecciona tu Apple ID de desarrollador gratuito y deja que la app lo firme y lo instale por Wi-Fi.
2. **LiveContainer**: importa el IPA desde la pestaña de apps de LiveContainer y ábrelo dentro de LiveContainer. La app usa solo APIs UIKit/AVFoundation públicas y no depende de entitlements de App Store, por lo que es compatible con el entorno de LiveContainer.
3. También se puede firmar con `ldid -S` / `codesign` en un Mac o con un certificado de desarrollador propio.

No se han usado APIs privadas ni parches de terceros.

## Limitaciones técnicas documentadas

- **No he podido probar la app en un iPhone real**: el entorno disponible es Windows sin Xcode ni simulador. La compilación se verifica en GitHub Actions con `xcodebuild`; la imagen, el audio, los gestos y la sincronización en pantalla de bloqueo requieren la comprobación del usuario en el dispositivo.
- **Escritura de metadatos dentro del archivo**: implementada para MP3. El escritor emite ID3v2.4, lee ID3v2.3/v2.4, vuelve a leer las etiquetas tras escribir y conserva los bytes de audio; elimina etiquetas ID3v1 obsoletas. Los cambios del original externo solo se confirman si el bookmark de seguridad sigue autorizado y la escritura coordinada se verifica. Si no se conserva el permiso, se guarda la copia administrada y se informa que el original no se modificó; no se abre Archivos al guardar. Las importaciones antiguas sin bookmark deben reimportarse para volver a autorizar el original. En M4A/AAC/FLAC/WAV los cambios solo se guardan en la biblioteca de la app. No se ha implementado iCloud; las copias de seguridad se exportan como ZIP y se restauran desde Archivos.
- **Validación de dispositivo y terceros**: aún requiere comprobarse en un iPhone real y en un lector ID3 independiente. El entorno de desarrollo actual es Windows, sin Xcode ni simulador, por lo que esas comprobaciones no se afirman como realizadas.
- El ZIP de respaldo usa almacenamiento sin compresión, por lo que ocupa aproximadamente lo mismo que las canciones.
- Los cambios manuales no aplican crossfade; las transiciones automáticas, el volumen del dispositivo y el comportamiento dentro de LiveContainer deben verificarse en un iPhone real.

## Código fuente

`https://github.com/bvalverdearaya30-art/rixxmusic-ios`
