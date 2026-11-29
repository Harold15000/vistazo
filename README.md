# Vistazo

<p align="center">
  <img src="docs/img/demo.gif" width="760" alt="Sobre una pregunta tipo test se pulsa ⌘⇧Espacio y la respuesta, «b) Júpiter», aparece en una cápsula discreta abajo a la derecha; otra pulsación la oculta">
</p>
<p align="center"><sub>Pulsas <b>⌘⇧Espacio</b> sobre la pregunta → la respuesta aparece abajo a la derecha. Otra pulsación la oculta.</sub></p>

App de menú para macOS que, con un atajo, mira la ventana que tienes delante, se la pasa a la IA que ya usas (**Claude**, **ChatGPT**, **Antigravity/Gemini** o **Grok**) y te enseña la respuesta en una cápsula pequeña y casi transparente. El mismo atajo la oculta.

- Sin icono en el Dock. Arranca con el Mac.
- Ventana de **Ajustes** sencilla, con **Primeros pasos** guiados y botones directos para todo: permisos, conectar tu IA, atajos, apariencia y bases de conocimiento.
- No guarda capturas ni conversaciones. El registro (`~/Library/Logs/vistazo.log`) solo anota tiempos.
- Usa **tu propia** suscripción a través de la app oficial de cada servicio. Vistazo no incluye ninguna IA ni pide claves de API.

> Herramienta de uso personal: estudiar, repasar o leer más rápido lo que tienes en pantalla. Úsala de forma honesta y respeta las normas de tu examen, tu empresa o tu universidad.

**Instalar en un paso: [vistazo.nexos.im](https://vistazo.nexos.im)** · o [descargar el .dmg](https://github.com/Harold15000/vistazo/releases/latest) · macOS 14 o posterior · Intel y Apple Silicon

## Requisitos

macOS 14 o posterior y **al menos uno** de estos proveedores con la sesión iniciada. En *Ajustes → Proveedores* se instalan y se conectan con un botón (ver [Conectar tu IA](#conectar-tu-ia)).

| | Proveedor | Herramienta oficial | Cuenta |
|---|---|---|---|
| <img src="docs/img/logos/claude.png" width="28" alt="Claude"> | **Claude** | [`claude`](https://docs.claude.com/en/docs/claude-code/overview) (Claude Code) | Claude Pro o Max |
| <img src="docs/img/logos/openai.png" width="28" alt="ChatGPT"> | **ChatGPT** | `codex` (viene con la [app de ChatGPT](https://chatgpt.com/download) o se instala aparte) | ChatGPT Plus o Pro |
| <img src="docs/img/logos/antigravity.png" width="28" alt="Antigravity"> | **Antigravity** (Gemini) | [`agy`](https://antigravity.google/docs/cli) | Cuenta de Google |
| <img src="docs/img/logos/grok.png" width="28" alt="Grok"> | **Grok** | [`grok`](https://docs.x.ai/build/overview) | SuperGrok o X Premium+ |

Claude y ChatGPT reciben la captura como imagen directamente. Antigravity y Grok la reciben como imagen por su protocolo de agente (ACP).

## Instalar

### En un paso (recomendado)

Abre **Terminal** (pulsa cmd + espacio, escribe «Terminal» y pulsa Intro), pega esta línea y pulsa Intro:

```bash
curl -fsSL https://vistazo.nexos.im/instalar | bash
```

O entra en **[vistazo.nexos.im](https://vistazo.nexos.im)** y pulsa *Copiar la línea*. El instalador ([`web/instalar.sh`](web/instalar.sh)):

- descarga la última versión de Releases y la instala en Aplicaciones, encima de la que tengas, sin perder ajustes, temario ni el permiso de pantalla (la firma con un certificado propio de ese Mac, «Vistazo Local», para que macOS la reconozca al actualizar);
- si no tienes ninguna IA conectada, te pregunta cuál usas, la instala con su instalador oficial y abre su inicio de sesión;
- la deja lista para abrirse al encender el Mac y la abre.

Solo queda activar el permiso de **Grabación de pantalla** cuando Vistazo lo pida. Para actualizar, se vuelve a pegar la misma línea. Con un .dmg privado (por ejemplo, uno con temario) en Descargas: `curl -fsSL https://vistazo.nexos.im/instalar | bash -s -- --descargas`.

### Con el .dmg

1. Descárgalo de [Releases](https://github.com/Harold15000/vistazo/releases/latest), ábrelo y arrastra **Vistazo** a **Aplicaciones**.
2. En Aplicaciones, haz **clic derecho sobre Vistazo → Abrir → Abrir**. Solo hace falta la primera vez, porque es una app sin firmar por la App Store. Si no te deja, ve a *Ajustes del sistema → Privacidad y seguridad* y pulsa *Abrir igualmente*.
3. Concede el permiso en *Ajustes del sistema → Privacidad y seguridad → Grabación de pantalla y audio* y activa **Vistazo**. Si te lo pide, elige *Salir y volver a abrir*.
4. La primera vez se abre **Primeros pasos**: sigue la lista, cada paso tiene su botón. Con **Probar ahora** ves una respuesta de ejemplo.

<p align="center"><img src="docs/img/ajustes-primeros-pasos.png" width="640" alt="Primeros pasos: permiso de pantalla, conectar una IA, probar Vistazo, atajo principal, temario y abrir al iniciar sesión, cada uno con su estado y su botón"></p>

Si instalas una versión nueva encima de otra abierta, la sustituye sola.

### Desde el código

Necesitas Xcode. En una terminal:

```bash
git clone https://github.com/Harold15000/vistazo.git
cd vistazo
scripts/setup-signing.sh   # una vez: certificado local (conserva el permiso de pantalla entre compilaciones)
scripts/build.sh           # compila, firma, instala en Aplicaciones y arranca
```

`scripts/dist.sh` genera el `.dmg` (binario universal Intel + Apple Silicon).

## Uso

1. Deja la pregunta en la ventana que tengas delante.
2. Pulsa **cmd + mayúsculas + espacio** (⌘⇧Espacio): la respuesta aparece abajo a la derecha.
3. Vuelve a pulsar **cmd + mayúsculas + espacio** para ocultarla.

<p align="center"><img src="docs/img/teclas.png" width="560" alt="Teclado de Mac: cmd, mayúsculas y espacio resaltados para responder; control, cmd, mayúsculas y espacio para la respuesta con explicación"></p>

Los símbolos de Mac: **⌘ = cmd**, **⇧ = mayúsculas**, **⌃ = control**, **⌥ = alt** (opción). Mantén pulsadas las primeras teclas y pulsa la última.

Con **control + cmd + mayúsculas + espacio** (⌃⌘⇧Espacio), la respuesta trae una breve explicación:

<p align="center"><img src="docs/img/a-fondo.png" width="530" alt="Cápsula con «b) Júpiter» y dos líneas de explicación"></p>

### Atajos (se cambian en *Ajustes → Atajos*)

<p align="center"><img src="docs/img/atajos.png" width="620" alt="Chuleta de atajos: cada atajo con sus teclas dibujadas (cmd, mayúsculas, control, alt, espacio) y lo que hace en palabras sencillas"></p>

| Atajo por defecto | Teclas | Qué hace |
|---|---|---|
| ⌘⇧Espacio | cmd + mayúsculas + espacio | Responder / ocultar |
| ⌃⌘⇧Espacio | control + cmd + mayúsculas + espacio | Respuesta con una breve explicación |
| ⌥⌘⇧Espacio | alt + cmd + mayúsculas + espacio | Elegir una zona con el ratón |
| ⌃⌘⇧C | control + cmd + mayúsculas + C | Copiar la última respuesta |
| ⌃⌘⇧M | control + cmd + mayúsculas + M | Cambiar de modelo |
| ⌃⌘⇧V | control + cmd + mayúsculas + V | Mostrar u ocultar el icono de la barra de menús |
| — | — | Abrir Ajustes (asígnale el que quieras; también se abre abriendo Vistazo desde Spotlight o Aplicaciones) |

## Conectar tu IA

Dentro de la app lo tienes todo con botones: *Ajustes → Proveedores → **Cómo conectar***. Cada proveedor tiene sus pasos, y el botón principal cambia solo: **Instalar**, luego **Conectar** y por último **Probar**. Al terminar, Vistazo detecta la sesión sin que hagas nada.

<p align="center"><img src="docs/img/ajustes-como-conectar.png" width="640" alt="Guía «Cómo conectar» de Antigravity: cuenta de Google, instalar, iniciar sesión y probar, cada paso con su botón"></p>

Si prefieres hacerlo a mano, estos son los comandos oficiales:

| | Proveedor | 1. Cuenta | 2. Instalar | 3. Iniciar sesión |
|---|---|---|---|---|
| <img src="docs/img/logos/claude.png" width="22" alt=""> | Claude | [Planes](https://claude.com/pricing) | `curl -fsSL https://claude.ai/install.sh \| bash` | `claude auth login --claudeai` |
| <img src="docs/img/logos/openai.png" width="22" alt=""> | ChatGPT | [Planes](https://chatgpt.com/pricing) | [App de ChatGPT](https://chatgpt.com/download) (trae `codex`), o `brew install --cask codex` | `codex login` |
| <img src="docs/img/logos/antigravity.png" width="22" alt=""> | Antigravity | [Antigravity](https://antigravity.google) | `curl -fsSL https://antigravity.google/cli/install.sh \| bash` | `agy acp --login` |
| <img src="docs/img/logos/grok.png" width="22" alt=""> | Grok | [Planes](https://grok.com/plans) | `curl -fsSL https://x.ai/cli/install.sh \| bash` | `grok login` |

Para iniciar sesión se abre el navegador y entras con tu cuenta; no hace falta ninguna clave de API. Después, **Probar** resuelve una pregunta de ejemplo con esa IA.

## Ajustes

Desde el icono del ojo → **Ajustes…**:

<table>
  <tr>
    <td width="50%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/img/ajustes-proveedores-oscuro.png"><img src="docs/img/ajustes-proveedores.png" alt="Proveedores: Claude y ChatGPT conectados, Antigravity y Grok con el botón Conectar; modelos por defecto, a fondo y de respaldo"></picture><br><sub><b>Proveedores</b>: estado de cada IA, guía para conectarla y modelos.</sub></td>
    <td width="50%"><img src="docs/img/ajustes-conocimiento.png" alt="Conocimiento: colecciones Biología, Historia e Inglés B2 con sus documentos procesados"><br><sub><b>Conocimiento</b>: tus apuntes por colecciones.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/img/ajustes-atajos.png" alt="Atajos configurables"><br><sub><b>Atajos</b>: graba la combinación que quieras.</sub></td>
    <td width="50%"><img src="docs/img/ajustes-apariencia.png" alt="Apariencia de la cápsula con vista previa"><br><sub><b>Apariencia</b>: transparencia, letra, ancho y posición.</sub></td>
  </tr>
</table>

- **Primeros pasos**: lista de comprobación con el estado real y un botón directo en cada paso, incluida una pregunta de ejemplo para ver la cápsula.
- **General**: activar o desactivar Vistazo, abrir al iniciar sesión, icono de la barra, ventana activa o pantalla entera y estado del permiso de pantalla.
- **Atajos**: graba la combinación que quieras para cada acción. Avisa si está repetida.
- **Apariencia**: transparencia, tamaño de letra, ancho, posición, ocultar sola y vista previa.
- **Instrucciones**: las instrucciones (*system prompt*) de cada modo y tu memoria (contexto fijo).
- **Proveedores**: estado de cada IA, Instalar / Conectar / Probar y la guía «Cómo conectar». Aquí eliges el modelo por defecto, el modelo a fondo y el de respaldo si se agota el cupo.
- **Conocimiento**: tus colecciones de documentos (ver abajo).

Todo se guarda en `~/.config/vistazo/` (`config.json`, `instrucciones.md`, `instrucciones-a-fondo.md`, `memoria.md`, `conocimiento/`).

## Base de conocimiento

Dale a Vistazo tu propio material (apuntes, temario, manuales), organizado en **colecciones por tema**, para que responda según él:

- En *Ajustes → Conocimiento*, crea una colección y arrastra los documentos, o pulsa **Añadir documentos…** (archivos, carpetas o un `.zip`). Cada colección se activa o desactiva con su casilla.
- El **normalizador** convierte cada documento, en tu Mac, a texto limpio por diapositiva, página o sección:
  - **PDF**: respeta el orden de lectura, quita pies y números de página, repara las ecuaciones de PowerPoint (contrasta las cifras con OCR) y aplica OCR a las páginas escaneadas.
  - **PowerPoint (.pptx)**: diapositivas en orden, títulos, viñetas, tablas, notas del orador y OCR de las diapositivas que son imagen. Los `.ppt` y `.key` se convierten con Keynote, si lo tienes.
  - **Word (.docx, .doc)**, RTF, ODT, HTML (títulos y tablas), **Excel (.xlsx)**, imágenes (OCR), Markdown y texto. Los `.pages`, con Pages.
- En cada pregunta, Vistazo lee el texto de la pantalla **en tu Mac** (OCR de Apple), busca los fragmentos más relacionados (BM25) y se los pasa a la IA junto con la captura. Con **Probar búsqueda** ves qué fragmentos se mandarían.
- `scripts/dist.sh --kb <carpeta> --suffix <nombre>` genera un `.dmg` que trae esos documentos dentro y los carga en una colección «Temario» la primera vez. Ese `.dmg` es para uso privado: no lo publiques si el material no es tuyo.

## Modelos

Por defecto usa **Claude Fable**, el más rápido (~0,5 s). Puedes elegir Sonnet, Opus, Haiku, ChatGPT (y los modelos de Codex), Gemini (Antigravity) o Grok en *Ajustes → Proveedores*, en el menú o con ⌃⌘⇧M. Si se agota el cupo, pasa solo al modelo de respaldo, aunque sea de otro proveedor.

## Línea de órdenes (pruebas)

El binario tiene modos sin ventana:

- `Vistazo --help`, `--providers`
- `--ask <proveedor:modelo> <imagen|demo>`
- `--render-settings <pestaña|all> <salida> [dark] [--wait N] [--expand <proveedor>]`
- `--render-demo <salida.png> ["respuesta"]`: la pregunta de ejemplo con la cápsula encima, para fotos.
- `--normalize <archivo|carpeta> <salida>`, `--kb-add <colección> <archivos…>`, `--kb-list`, `--kb-search "<pregunta>"`

Con `VISTAZO_HOME=/ruta` usan una configuración aislada. Las fotos de este README se generan con `scripts/readme/`: `sample_kb.py` crea apuntes de ejemplo, `frame.py` pone el marco de ventana y `demo_gif.py` hace la animación.

## Privacidad

- La captura se envía solo a la IA que elijas y no se guarda en disco, salvo un archivo temporal mínimo para ChatGPT que se borra al terminar.
- Los documentos de la base de conocimiento se procesan en tu Mac. Solo viajan los fragmentos relevantes, junto con la pregunta.
- No hay telemetría ni servidores propios. Todo ocurre en tu Mac y con tu cuenta.

## Licencia

MIT. Ver [LICENSE](LICENSE). Los logos de Claude, ChatGPT/OpenAI, Antigravity y Grok son marcas de sus dueños. Se usan solo para identificar cada servicio.
