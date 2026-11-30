# RixxMusic 1.0.7

- El reloj de progreso tiene su propio objeto observable, limitado aproximadamente a 5 actualizaciones de interfaz por segundo; el motor conserva su temporizador de 50 ms para Crossfade.
- El deslizador de volumen no publica cambios globales por cada movimiento; persiste al terminar. Guardar ajustes ya no serializa la biblioteca.
- Caché acotada de miniaturas, decodificación de portadas en tareas de fondo, reutilización de portada de pantalla bloqueada.
- Importación y extracción de metadatos fuera del hilo principal, publicación por lote; el guardado final de biblioteca todavía es síncrono.
- Caché de ordenación e índice por ID; filtro de canciones calculado una vez por evaluación de vista; favoritos y adición a playlists con Set.
- Cola con sección de pista actual y pendientes, reordenación nativa con tres líneas, eliminación y actualización de precarga. Durante un fundido iniciado se conserva la transición actual.
- Se conserva el almacenamiento JSON original, portadas originales, identificador y demás funciones. No se ha realizado migración a SQLite.
- Validación: análisis sintáctico Swift en Linux; no equivale a compilación iOS, pruebas de carga ni perfilado en dispositivo. Es necesario compilar con Xcode y probar 100/1000/5000/10000 canciones en iPhone, reordenación y Crossfade, segundo plano, ecualizador y persistencia. No se garantiza rendimiento medido ni coincidencia visual exacta.
