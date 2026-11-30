# RixxMusic 1.0.1 — revisión de código

- Lectura ID3 directa, además de AVFoundation; migración de campos faltantes conservando IDs, favoritos y playlists. Campos adicionales consultables en el editor. No hay una etiqueta universal de featuring: se conserva el texto del artista y se leen campos personalizados comunes.
- Crossfade: dos AVPlayer simultáneos, sin reemplazar la pista saliente, control de volumen según tiempo de reproducción, preparación de siguiente pista y observadores retirados del reproductor propietario. Si la pista siguiente no está lista, se usa el final normal.
- Corrección de cabecera ID3v2.4 del escritor y tamaños synchsafe. El escritor conserva campos textuales reconocidos, no todos los marcos binarios o personalizados desconocidos.
- Se conserva identificador de aplicación y estructura de almacenamiento. Hacer respaldo antes de actualizar; usar misma firma y contenedor de instalación.

## Validación realizada
En Linux: compilación y ejecución de pruebas sintéticas ID3v1/v2.2/v2.3/v2.4; análisis sintáctico de Swift. No se ha compilado con SDK iOS ni probado audio real. Los fundidos, bloqueo de pantalla, interrupciones y migración necesitan pruebas en iPhone. El flujo GitHub Actions existente genera IPA sin firma.

## Compilar
Subir el contenido de esta carpeta al repositorio, incluyendo `.github`, y ejecutar Actions > Build RixxMusic unsigned IPA > Run workflow. Descargar el artefacto 1.0.1 y firmarlo con el método habitual. No desinstalar la versión existente antes de respaldar.
