# Vistazo

App de menú para macOS que, con un atajo, mira la ventana que tienes delante, se la pasa a la IA que ya usas (**Claude**, **ChatGPT**, **Antigravity/Gemini** o **Grok**) y te enseña la respuesta en una cápsula pequeña y casi transparente. El mismo atajo la oculta.

- Sin icono en el Dock. Arranca con el Mac.
- Ventana de **Ajustes** sencilla: activar o desactivar, atajos, apariencia, instrucciones, proveedores y bases de conocimiento.
- No guarda capturas ni conversaciones. El registro (`~/Library/Logs/vistazo.log`) solo anota tiempos.
- Usa **tu propia** suscripción a través del CLI oficial de cada servicio; Vistazo no incluye ninguna IA ni pide claves de API.

> Herramienta de uso personal (estudiar, repasar, leer más rápido lo que tienes en pantalla). Úsala de forma honesta y respeta las normas de tu examen, tu empresa o tu universidad.

## Requisitos

macOS 14 o posterior, y **al menos uno** de estos proveedores con sesión iniciada (en *Ajustes → Proveedores* puedes instalarlos y conectarlos con un botón):

| Proveedor | CLI | Cuenta |
|---|---|---|
| Claude | [`claude`](https://docs.claude.com/en/docs/claude-code/overview) | Claude de pago |
| ChatGPT / OpenAI | `codex` (viene con la app de ChatGPT, o independiente) | ChatGPT, con inicio de sesión OAuth |
| Antigravity (Gemini) | [`agy`](https://antigravity.google/docs/cli) | Cuenta de Google |
| Grok | [`grok`](https://docs.x.ai/build/overview) | SuperGrok o X Premium+ |

Claude y ChatGPT reciben la captura como imagen directamente. Antigravity y Grok la reciben como imagen por su protocolo de agente (ACP).

## Instalar

### Opción A — desde el código (recomendada)

Necesitas Xcode. En una terminal:

```bash
git clone https://github.com/Harold15000/vistazo.git
cd vistazo
scripts/setup-signing.sh   # una vez: certificado local (mantiene el permiso de pantalla entre compilaciones)
scripts/build.sh           # compila, firma, instala en ~/Applications y arranca
```

### Opción B — con el .dmg

Descárgalo de [Releases](https://github.com/Harold15000/vistazo/releases) o genéralo con `scripts/dist.sh` (binario universal Intel + Apple Silicon). Luego:

1. Abre el `.dmg` y arrastra **Vistazo** a **Aplicaciones**.
2. En Aplicaciones, **clic derecho sobre Vistazo → Abrir → Abrir** (solo la primera vez; es una app sin firmar por la App Store). Si no te deja, ve a *Ajustes del sistema → Privacidad y seguridad* y pulsa *Abrir igualmente*.
3. Concede el permiso en *Ajustes del sistema → Privacidad y seguridad → Grabación de pantalla y audio* → activa **Vistazo**. Si te lo pide, elige *Salir y volver a abrir*.
4. La primera vez se abre la ventana de Ajustes en *Primeros pasos*: cada paso (permiso, conectar tu IA, probar con una pregunta de ejemplo…) tiene su botón.

Si instalas una versión nueva encima de una abierta, la sustituye sola.

## Uso

1. Deja la pregunta en la ventana que tengas delante.
2. Pulsa **⌘⇧Espacio** → la respuesta aparece abajo a la derecha.
3. Vuelve a pulsar **⌘⇧Espacio** → se oculta.

### Atajos (se cambian en *Ajustes → Atajos*)

| Atajo por defecto | Qué hace |
|---|---|
| ⌘⇧Espacio | Responder / ocultar |
| ⌃⌘⇧Espacio | Respuesta con una breve explicación |
| ⌥⌘⇧Espacio | Elegir una zona con el ratón |
| ⌃⌘⇧C | Copiar la última respuesta |
| ⌃⌘⇧M | Cambiar de modelo |
| ⌃⌘⇧V | Mostrar u ocultar el icono de la barra de menús |
| — | Abrir Ajustes (asígnale el que quieras) |

## Ajustes

Desde el icono del ojo → **Ajustes…**:

- **Primeros pasos**: lista de comprobación con el estado real y un botón directo en cada paso, incluida una pregunta de ejemplo para ver la cápsula.
- **General**: activar o desactivar Vistazo, abrir al iniciar sesión, icono de la barra, ventana activa o pantalla entera, estado del permiso de pantalla.
- **Atajos**: graba la combinación que quieras para cada acción; avisa de duplicados.
- **Apariencia**: transparencia, tamaño de letra, ancho, posición, ocultar sola y vista previa.
- **Instrucciones**: el *system prompt* de cada modo y tu memoria (contexto fijo).
- **Proveedores**: estado de cada IA, Instalar / Conectar / Probar y una guía «Cómo conectar» paso a paso (cuenta necesaria, planes, documentación y los comandos para hacerlo a mano); modelo por defecto, modelo a fondo y de respaldo si se agota el cupo.
- **Conocimiento**: tus colecciones de documentos (ver abajo).

Todo se guarda en `~/.config/vistazo/` (`config.json`, `instrucciones.md`, `instrucciones-a-fondo.md`, `memoria.md`, `conocimiento/`).

## Base de conocimiento

Dale a Vistazo tu propio material (apuntes, temario, manuales), organizado en **colecciones por tema**, para que responda según él:

- *Ajustes → Conocimiento*: crea una colección y arrastra documentos o pulsa **Añadir documentos…** (archivos, carpetas o un `.zip`). Cada colección se activa o desactiva con su casilla.
- El **normalizador** convierte cada documento, en tu Mac, a texto limpio por diapositiva, página o sección:
  - **PDF**: orden de lectura fiel, pies y números de página fuera, ecuaciones de PowerPoint reparadas (cifras contrastadas con OCR) y OCR en páginas escaneadas.
  - **PowerPoint (.pptx)**: diapositivas en orden, títulos, viñetas, tablas, notas del orador y OCR de las diapositivas que son imagen. `.ppt` y `.key` se convierten con Keynote si lo tienes.
  - **Word (.docx, .doc)**, RTF, ODT, HTML (títulos y tablas), **Excel (.xlsx)**, imágenes (OCR), Markdown y texto. `.pages` con Pages.
- En cada pregunta, Vistazo lee el texto de la pantalla **en tu Mac** (OCR de Apple), busca los fragmentos más relacionados (BM25) y se los pasa a la IA junto con la captura. Con **Probar búsqueda** ves qué fragmentos se mandarían.
- `scripts/dist.sh --kb <carpeta> --suffix <nombre>` genera un `.dmg` que trae esos documentos dentro y los carga en una colección «Temario» la primera vez. Ese `.dmg` es para uso privado: no lo publiques si el material no es tuyo.

## Modelos

Por defecto usa **Claude Fable** (el más rápido, ~0,5 s). Puedes elegir Sonnet, Opus, Haiku, ChatGPT (y los modelos de Codex), Gemini (Antigravity) o Grok desde *Ajustes → Proveedores*, el menú o ⌃⌘⇧M. Si se agota el cupo, pasa solo al modelo de respaldo, aunque sea de otro proveedor.

## Línea de órdenes (pruebas)

El binario tiene modos sin ventana: `Vistazo --help`, `--providers`, `--ask <proveedor:modelo> <imagen|demo>`, `--render-settings <pestaña|all> <salida> [dark] [--wait N]`, `--render-demo <salida.png> ["respuesta"]` (la pregunta de ejemplo con la cápsula encima, para fotos), `--normalize <archivo|carpeta> <salida>`, `--kb-list`, `--kb-search "<pregunta>"`. Con `VISTAZO_HOME=/ruta` usan una configuración aislada.

## Privacidad

- La captura se envía solo al CLI que elijas y no se guarda en disco (salvo un archivo temporal mínimo para ChatGPT, que se borra al terminar).
- Los documentos de la base de conocimiento se procesan en tu Mac; solo viajan los fragmentos relevantes, junto con la pregunta.
- No hay telemetría ni servidores propios. Todo ocurre en tu Mac con tu cuenta.

## Licencia

MIT. Ver [LICENSE](LICENSE).
