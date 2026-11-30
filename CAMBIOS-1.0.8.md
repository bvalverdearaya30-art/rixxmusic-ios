# RixxMusic 1.0.8

- Selección individual y múltiple en Canciones: botón superior y menú por pulsación prolongada. Seleccionar todas abarca la lista completa, incluso con búsqueda activa; las selecciones se conservan al filtrar. Añadir a una playlist existente o crear una nueva, en una sola operación de guardado, sin duplicados.
- Crossfade de hasta 30 segundos únicamente desde el observador de final de canción. Siguiente, anterior y elección directa de una pista no superponen canciones; la opción anterior conserva el comportamiento previo de reiniciar la pista actual si ya transcurrieron más de tres segundos. Se conservan los ajustes independientes de Fade In y Fade Out.
- Control multimedia del sistema con MPVolumeView visible, usando APIs públicas. El motor mantiene ganancia unitaria fuera de fundidos y ya no restaura el volumen interno antiguo. El ajuste legado se conserva en el esquema para leer copias anteriores. El aspecto exacto de la barra nativa depende de iOS.
- Conserva las optimizaciones y cola reordenable de 1.0.7, el identificador de la app y los demás ajustes.

## Verificación

Se ha comprobado la sintaxis Swift con swiftc -frontend -parse en Linux. No se ha ejecutado Xcode, ni compilado el IPA, ni probado en iPhone o LiveContainer. La persistencia JSON continúa siendo la existente; la adición múltiple guarda una vez, pero su rendimiento con bibliotecas muy grandes requiere pruebas. Validar selección de 3 canciones y de toda la biblioteca, creación y adición sin duplicados, cancelación, búsqueda, siguiente durante un crossfade, transición natural, volumen del sistema y botones físicos en iPhone.
