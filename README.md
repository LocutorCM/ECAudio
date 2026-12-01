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


## Flujo integrado y estado funcional

1. La app muestra el logotipo EC Audio y después abre la pantalla de proyectos.
2. Crear un proyecto guarda su nombre, plantilla y tempo durante la sesión y abre la selección de tipo de pista.
3. Crear la pista guarda tipo, cantidad, formato, entrada y monitoreo y abre la interfaz principal.
4. En Pistas, el botón **Mixer** y la tecla **X** abren/cierran el Mixer. En Mixer hay un botón **Cerrar Mixer** y la tecla **X** también vuelve a Pistas.
5. El botón de engranaje abre Ajustes; Guardar vuelve a Pistas. Escape también vuelve desde Ajustes.
6. El Mixer refleja la plantilla/configuración inicial y conserva el número de pistas añadido al volver a abrirlo.

**Alcance real:** las pantallas, navegación, selectores, controles visuales, medidores y tonos de demostración funcionan como prototipo. Esto todavía no es un motor DAW multipista: no graba entradas físicas, no reproduce clips de audio importados, no ofrece edición de regiones real, ni exportación/mezcla de proyectos. Los ajustes de búfer y dispositivos son de interfaz y aún no configuran CoreAudio.

## Validación realizada

- Sintaxis de todos los archivos JavaScript: verificada con Node.js.
- Estructura HTML y rutas locales de CSS/JS: verificadas.
- Sintaxis Swift: verificada con el parser de Swift.
- Compilación nativa macOS: no se puede ejecutar en este entorno Linux; debe validarse en el runner macOS Intel de GitHub Actions.
