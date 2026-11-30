# RixxMusic 1.0.8

- Selección individual y múltiple en Canciones: botón superior y menú por pulsación prolongada. Seleccionar todas abarca la lista completa, incluso con búsqueda activa; las selecciones se conservan al filtrar. Añadir a una playlist existente o crear una nueva, en una sola operación de guardado, sin duplicados.
- Crossfade de hasta 30 segundos únicamente desde el observador de final de canción. Siguiente, anterior y elección directa de una pista no superponen canciones; la opción anterior conserva el comportamiento previo de reiniciar la pista actual si ya transcurrieron más de tres segundos. Se conservan los ajustes independientes de Fade In y Fade Out.
- Control multimedia del sistema con MPVolumeView visible, usando APIs públicas. El motor mantiene ganancia unitaria fuera de fundidos y ya no restaura el volumen interno antiguo. El ajuste legado se conserva en el esquema para leer copias anteriores. El aspecto exacto de la barra nativa depende de iOS.
- Conserva las optimizaciones y cola reordenable de 1.0.7, el identificador de la app y los demás ajustes.

## Verificación

Se ha comprobado la sintaxis Swift con swiftc -frontend -parse en Linux. No se ha ejecutado Xcode, ni compilado el IPA, ni probado en iPhone o LiveContainer. La persistencia JSON continúa siendo la existente; la adición múltiple guarda una vez, pero su rendimiento con bibliotecas muy grandes requiere pruebas. Validar selección de 3 canciones y de toda la biblioteca, creación y adición sin duplicados, cancelación, búsqueda, siguiente durante un crossfade, transición natural, volumen del sistema y botones físicos en iPhone.

## Corrección adicional (misma versión 1.0.8)

- Favoritos: actualización inmediata en memoria, sin invalidar índices de canciones; escritura de JSON en cola serial de fondo, agrupando pulsaciones rápidas. Las demás escrituras usan la misma cola para conservar el orden. Al abandonar la pantalla activa se encola cualquier guardado pendiente.
- Reproductor completo: se puede cerrar tocando la barra superior o deslizando hacia abajo sobre ella o la portada. Se conserva el fondo a pantalla completa, la barra de estado y la reproducción en el minirreproductor. Los controles de progreso y volumen no reciben el gesto de cierre.
- Pendiente verificar la respuesta real, persistencia al cerrar/reabrir y gesto en iPhone; la sintaxis se verifica en Linux, no sustituye una compilación iOS.

### Corrección de playlists (misma versión 1.0.8)

- Presentación del selector con una solicitud identificable que contiene los IDs de canciones; se evita depender de dos estados separados.
- Botones de renombrar, portada y selección independientes (`.borderless`), con presentación de editores mediante un único estado enumerado.
- Selección individual, múltiple o completa desde la biblioteca y desde dentro de una playlist; se indican las canciones ya añadidas.
- Las playlists almacenan solo IDs válidos y únicos, sin duplicar archivos de audio. El guardado se agrupa en la cola de persistencia en segundo plano y no invalida las cachés de canciones.
- Cambiar la portada no modifica el nombre.
- Prueba de referencias de 10 000 canciones, duplicados y persistencia JSON. Pendiente validar interfaz y compilación en iOS/Xcode.

### Búsqueda desde la cola (misma versión 1.0.8)

- Se reemplaza Editar por la lupa. La edición de la cola sigue activa para conservar los controles de arrastre y eliminación.
- Busca por título, artista, álbum o nombre original en toda la biblioteca. Tocar un resultado lo inserta justo después de la pista actual mediante el método existente playNext y vuelve a la cola sin saltar la reproducción. Se conserva el comportamiento existente de repetición y crossfade.
- Pendiente compilar y probar en iOS.
