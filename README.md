# Vistazo

App de menú para macOS que, con un atajo, mira la ventana que tienes delante, se la pasa a la IA que ya usas (**Claude** o **ChatGPT**) y te enseña la respuesta en una cápsula pequeña y casi transparente. El mismo atajo la oculta.

- Sin icono en el Dock. Arranca con el Mac.
- No guarda capturas ni conversaciones. El registro (`~/Library/Logs/vistazo.log`) solo anota tiempos.
- Usa **tu propia** suscripción a través del CLI que ya tengas instalado; Vistazo no incluye ninguna IA ni pide claves de API.

> Herramienta de uso personal (estudiar, repasar, leer más rápido lo que tienes en pantalla). Úsala de forma honesta y respeta las normas de tu examen, tu empresa o tu universidad.

## Requisitos

macOS 14 o posterior, y **una** de estas dos cosas:

- **Claude** — el CLI [`claude`](https://docs.claude.com/en/docs/claude-code/overview) instalado y con sesión iniciada en una cuenta de pago, o
- **ChatGPT** — la app de ChatGPT instalada y con sesión iniciada (incluye el binario `codex` que Vistazo usa).

Sin ninguna de las dos, la app se abre pero no puede responder.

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

Genera el instalable con `scripts/dist.sh` (crea `build/Vistazo-<versión>.dmg`, binario universal Intel + Apple Silicon). Luego:

1. Abre el `.dmg` y arrastra **Vistazo** a **Aplicaciones**.
2. En Aplicaciones, **clic derecho sobre Vistazo → Abrir → Abrir** (solo la primera vez; es una app sin firmar por la App Store). Si no te deja, ve a *Ajustes del sistema → Privacidad y seguridad* y pulsa *Abrir igualmente*.
3. Concede el permiso en *Ajustes del sistema → Privacidad y seguridad → Grabación de pantalla y audio* → activa **Vistazo**. Si te lo pide, elige *Salir y volver a abrir*.

## Uso

1. Deja la pregunta en la ventana que tengas delante.
2. Pulsa **⌘⇧Espacio** → la respuesta aparece abajo a la derecha.
3. Vuelve a pulsar **⌘⇧Espacio** → se oculta.

### Atajos

| Atajo | Qué hace |
|---|---|
| ⌘⇧Espacio | Responder / ocultar |
| ⌃⌘⇧Espacio | Respuesta con una breve explicación |
| ⌥⌘⇧Espacio | Elegir una zona con el ratón |
| ⌃⌘⇧C | Copiar la última respuesta |
| ⌃⌘⇧M | Cambiar de modelo |
| ⌃⌘⇧V | Mostrar u ocultar el icono de la barra de menús |

## Ajustes (`~/.config/vistazo/`)

- `config.json` — modelo, transparencia, tamaño de letra, posición, autoocultar, tiempo límite…
- `instrucciones.md`, `instrucciones-a-fondo.md` — el *system prompt* de cada modo.
- `memoria.md` — contexto fijo que se añade a cada pregunta (cada línea sin `#`).

Desde el icono del ojo de la barra de menús tienes todo esto en un menú, sin tocar archivos.

## Base de conocimiento

Puedes darle a Vistazo tu propio material (apuntes, temario, manuales) para que responda según él:

- Icono del ojo → **Base de conocimiento → Añadir documentos…** (PDF, Word, RTF, Markdown, texto, carpetas o un `.zip`). Se guardan en `~/.config/vistazo/conocimiento/`.
- En cada pregunta, Vistazo lee el texto de la pantalla **en tu Mac** (OCR de Apple), busca los fragmentos más relacionados (BM25) y se los pasa a la IA junto con la captura. Si la base es pequeña, va entera.
- Se puede activar o desactivar desde el mismo menú. Ajustes en `config.json`: `kbEnabled`, `kbTopK` (fragmentos por pregunta), `kbMaxChars`, `kbFullMax`.
- `scripts/dist.sh --kb <carpeta> --suffix <nombre>` genera un `.dmg` que trae esos documentos dentro y los carga la primera vez. Ese `.dmg` es para uso privado: no lo publiques si el material no es tuyo.

## Modelos

Por defecto usa **Claude Fable** (el más rápido). Puedes elegir Sonnet, Opus, Haiku o **ChatGPT** con ⌃⌘⇧M o desde el menú. Si Claude se queda sin cupo, pasa solo al modelo de respaldo.

## Privacidad

- La captura se envía solo al CLI que elijas y no se guarda en disco (salvo un archivo temporal mínimo para ChatGPT, que se borra al terminar).
- No hay telemetría ni servidores propios. Todo ocurre en tu Mac con tu cuenta.

## Licencia

MIT. Ver [LICENSE](LICENSE).
