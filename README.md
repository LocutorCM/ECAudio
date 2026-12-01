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

**Importante:** este paquete solo organiza y prepara los archivos fuente. No se ha compilado, ejecutado ni publicado, y no se ha modificado ningún repositorio de GitHub.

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

## Alcance actual y límites

Esta versión es una primera base DAW funcional, no un reemplazo completo de Logic Pro. La reproducción mezcla las pistas importadas desde el inicio; el cursor visual todavía no hace seek ni edición de regiones. No están implementados todavía el editor de formas de onda/regiones, cortar/mover/duplicar clips, automatización, MIDI/instrumentos virtuales, buses Aux reales, cadena de plugins completa, exportación/bounce ni un sistema de proyectos portable con todos los archivos y ajustes. Los parámetros avanzados de EQ/compresor y los dispositivos/búfer todavía necesitan una interfaz y configuración dedicada.

La creación de pistas adicionales desde la interfaz crea canales visuales y los controles nativos crean su canal de audio al usarlos. Las pistas se pueden importar y grabar por ID desde el Mixer.

## Validación

El workflow Build EC Audio 29 — macOS Intel ejecuta validaciones de JavaScript, HTML y sintaxis Swift, compila la aplicación para Intel y genera un DMG como artefacto. La compilación de GitHub Actions debe terminar correctamente antes de distribuir el instalador; una compilación exitosa no sustituye la prueba manual con una interfaz de audio real.
