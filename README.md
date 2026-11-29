# Vistazo

App de macOS que, con un atajo, mira la ventana activa, se la pasa a Claude (o a ChatGPT) con la suscripción de Harold y enseña la respuesta en una cápsula pequeña y casi transparente. El mismo atajo la oculta.

- Claude: CLI oficial `claude -p` (stream-json, imagen en base64), con un proceso precalentado (~0,6 s por respuesta).
- ChatGPT: el `codex` que trae la app de ChatGPT, con su sesión (`codex exec -i`).
- No guarda capturas ni conversaciones. El registro (`~/Library/Logs/vistazo.log`) solo guarda tiempos.

## Atajos

- ⌘⇧Espacio: resolver / ocultar
- ⌃⌘⇧Espacio: a fondo (respuesta + porqué)
- ⌥⌘⇧Espacio: elegir zona con el ratón
- ⌃⌘⇧C: copiar la última respuesta
- ⌃⌘⇧M: cambiar de modelo
- ⌃⌘⇧V: mostrar u ocultar el icono de la barra de menús

## Archivos del usuario (`~/.config/vistazo/`)

- `config.json`: modelo, transparencia, letra, posición, autoocultar…
- `instrucciones.md`, `instrucciones-a-fondo.md`: system prompt de cada modo.
- `memoria.md`: contexto fijo que se añade a cada pregunta (líneas sin `#`).

## Compilar e instalar (en el Mac)

```
scripts/setup-signing.sh   # una vez: certificado "Vistazo Local" (mantiene el permiso de pantalla)
scripts/build.sh           # compila, firma, instala en ~/Applications y arranca con launchd
```

## Probar por SSH

El mando `vistazo` deja un testigo de un solo uso (`~/.config/vistazo/.remote`, válido 15 s). Sin él, la app ignora las órdenes, porque cualquier proceso puede mandar notificaciones Darwin.

```
vistazo test       # resuelve ~/Library/Caches/Vistazo/test.png sin capturar la pantalla
vistazo probe      # captura y descarta (comprueba el permiso)
vistazo snapshot   # pinta la cápsula actual en ~/Library/Caches/Vistazo/capsula.png
vistazo log
```
