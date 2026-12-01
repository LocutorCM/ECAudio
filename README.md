# EC Audio 29 — proyecto fuente organizado

Este paquete reúne las seis pantallas HTML entregadas para EC Audio 29 y las prepara para el contenedor nativo de macOS basado en Swift + WebKit.

## Pantallas incluidas
- `logo.html`: pantalla de inicio.
- `proyecto.html`: creación/selección de proyecto.
- `tipo-pista.html`: selector de tipo de pista.
- `interfaz.html`: ventana principal de pistas (se usa la versión más reciente enviada por separado).
- `mixer.html`: mixer (se usa la versión más reciente enviada por separado; se elimina únicamente el texto introductorio que no era HTML).
- `ajustes.html`: ajustes de audio (se usa la versión más reciente enviada por separado; se elimina únicamente el texto final ajeno al HTML).

Cada pantalla conserva su propio HTML y tiene sus estilos en `Resources/Web/css/` y su JavaScript en `Resources/Web/js/`. La navegación nativa y el atajo `X` para alternar Pistas/Mixer están en `Sources/ECAudio29/main.swift`.

## Estructura
```
Package.swift
Sources/ECAudio29/main.swift
Resources/Web/
  index.html
  logo.html
  proyecto.html
  tipo-pista.html
  interfaz.html
  mixer.html
  ajustes.html
  css/*.css
  js/*.js
.github/workflows/macos-intel.yml
packaging/Info.plist
References/ (HTML originales y diseño alternativo de referencia)
```

## Compilación
El workflow de GitHub Actions está preparado para compilar en `macos-15-intel` cuando se ejecute manualmente o cuando haya cambios en `main`. El workflow copia directamente `Resources/Web` al bundle de macOS; no depende de un ZIP base64 inexistente.

**Importante:** el repositorio se compila mediante GitHub Actions y genera un DMG Intel como artefacto. Una compilación exitosa no equivale a una prueba de ejecución en un Mac físico.

## Nota sobre funcionalidad
Se preserva el código HTML/CSS/JavaScript recibido. Algunas acciones de la interfaz son prototipos visuales o demostraciones y todavía no equivalen a un DAW completo con motor de audio multipista, grabación real, plugins o guardado de sesiones.


## Flujo integrado y funciones conectadas

1. La app muestra el logotipo y abre la pantalla de proyectos.
2. **Crear proyecto** guarda nombre, plantilla, tempo y tonalidad, y abre el selector de pista.
3. **Crear pista** guarda tipo, entrada, formato, monitoreo y color, y abre la interfaz de pistas.
4. **Mixer** y la tecla **X** alternan entre Pistas y Mixer.
5. En Pistas y Mixer, **Importar audio** abre el selector de archivos de macOS y carga el archivo en la pista elegida.
6. **Play/Stop** controla la reproducción de los archivos importados mediante AVAudioEngine.
7. **Rec** graba la entrada de audio del Mac/interfaz en formato CAF y carga la toma en la pista armada.
8. Volumen, panorama, mute, solo, volumen master, panorama master y mute master envían sus valores al motor nativo.
9. El Mixer puede activar/desactivar el EQ de tres bandas y el procesador Dynamics/compresor por pista.
10. Las rutas de audio importadas y grabadas se guardan en las preferencias locales y se intentan restaurar al volver a abrir la app.

## Funciones nuevas en desarrollo

- Editor visual de regiones: selección con clic, menú de doble clic, Delete, cortar, copiar, pegar y dividir visualmente.
- Control de tono nativo por pista mediante AVAudioUnitTimePitch, de -12 a +12 semitonos.
- Selección de loop en la regla y reproducción repetida de ese segmento mediante AVAudioPlayerNode.
- Metrónomo audible basado en BPM, con selección básica de compás 3/4, 4/4 y 6/4.
- Navegador de efectos Audio Unit del sistema, agrupado por identificador de fabricante, con inserción de AU en la cadena de la pista.
- Puntos básicos de automatización de volumen por pista.

## Limitaciones importantes

Esta compilación **no es todavía un DAW completo ni una réplica funcional de Logic Pro**. Las operaciones de cortar, copiar, pegar, dividir y eliminar modifican actualmente las regiones visuales, pero todavía no reconstruyen ni recortan los archivos PCM originales. La transposición se aplica a la pista completa, no de manera independiente a cada región. El loop se programa en el motor, pero la selección está basada en la escala visual de la regla y necesita pruebas de sincronía con archivos de diferentes duraciones. El metrónomo usa un reloj propio del navegador y todavía no está bloqueado al reloj de transporte del motor nativo.

El navegador carga **Audio Units (AU)** del sistema. No carga VST2 ni VST3: para eso hace falta integrar un host compatible, por ejemplo JUCE, y gestionar ventanas de interfaz, escaneo, arquitectura Intel/Apple Silicon y validación de plugins. El navegador actual no ofrece todavía la ventana de edición gráfica de cada plugin.

No están implementados todavía el ruteo real de entradas y salidas por dispositivo/canal, buses y envíos AUX con ganancia, grupos de pistas, automatización completa con curvas/interpolación y lanes por parámetro, edición de audio no destructiva por regiones, exportación/bounce ni un formato de proyecto portable con todos los recursos. La automatización actual permite colocar puntos de volumen y aplicar el último punto anterior al cursor; no es todavía automatización interpolada al estilo Logic.

Las nuevas funciones requieren pruebas manuales en macOS con archivos de audio y una interfaz real. La compilación correcta valida la compilación del código, no la precisión de sincronización ni el comportamiento de todos los plugins instalados.

## Validación

El workflow Build EC Audio 29 — macOS Intel ejecuta validaciones de JavaScript, HTML y sintaxis Swift, compila la aplicación para Intel y genera un DMG como artefacto. La compilación de GitHub Actions debe terminar correctamente antes de distribuir el instalador; una compilación exitosa no sustituye la prueba manual con una interfaz de audio real.
