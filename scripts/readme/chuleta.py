# Chuleta de atajos de Vistazo «para todos»: cada atajo con sus teclas dibujadas y qué hace, en palabras llanas.
# Uso: python3 scripts/readme/chuleta.py <salida.png>
import subprocess
import sys
import tempfile
from pathlib import Path
from xml.sax.saxutils import escape

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "atajos.png")
W = 1100
F = "Helvetica Neue, Helvetica, Arial, sans-serif"
INK, MUTED, LINE, BLUE, BLUE_SOFT = "#111827", "#4b5563", "#e5e7eb", "#2563eb", "#eff6ff"

KEYS = {  # nombre que se ve, símbolo pequeño, ancho
    "control": ("control", "⌃", 128), "alt": ("alt", "⌥", 96), "cmd": ("cmd", "⌘", 110),
    "shift": ("mayúsculas", "⇧", 176), "space": ("espacio", "", 190),
}

SHORTCUTS = [
    ("Lo que más vas a usar", [
        (["cmd", "shift", "space"], "Responder",
         "Mira la pregunta que tienes en pantalla y te da la respuesta abajo a la derecha. Vuelve a pulsarlo para quitarla."),
        (["control", "cmd", "shift", "space"], "Responder explicando",
         "Igual que el anterior, pero además te dice por qué es esa la respuesta."),
    ]),
    ("Extras", [
        (["alt", "cmd", "shift", "space"], "Mirar solo un trozo de la pantalla",
         "Con el ratón, rodea la parte que quieres que mire. Útil si hay varias preguntas a la vez."),
        (["control", "cmd", "shift", "C"], "Copiar la respuesta",
         "Copia la última respuesta. Después la pegas donde quieras con cmd + V."),
        (["control", "cmd", "shift", "M"], "Cambiar de IA",
         "Pasa a la siguiente IA disponible (por ejemplo, de Claude a ChatGPT) y te avisa de cuál ha puesto."),
        (["control", "cmd", "shift", "V"], "Mostrar u ocultar el ojo",
         "Enseña o esconde el icono de Vistazo (un ojo) en la barra de arriba de la pantalla."),
    ]),
]


def wrap(text: str, size: int, width: float) -> list[str]:
    per = max(10, int(width / (size * 0.5)))
    lines, cur = [], ""
    for w in text.split():
        if len(cur) + len(w) + 1 > per and cur:
            lines.append(cur)
            cur = w
        else:
            cur = (cur + " " + w).strip()
    return lines + [cur] if cur else lines


def keycap(x: float, y: float, k: str, last: bool) -> tuple[str, float]:
    name, sym, w = KEYS.get(k, (k, "", 76))
    h = 74
    fill, txt, stroke = (BLUE, "#ffffff", BLUE) if last else ("#ffffff", INK, "#cbd5e1")
    s = (f'<rect x="{x}" y="{y + 4}" width="{w}" height="{h}" rx="12" fill="{"#1d4ed8" if last else "#cbd5e1"}"/>'
         f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="{stroke}" stroke-width="2"/>')
    if sym:
        s += (f'<text x="{x + w / 2}" y="{y + 32}" text-anchor="middle" font-family="{F}" font-size="24" fill="{txt}">{sym}</text>'
              f'<text x="{x + w / 2}" y="{y + 60}" text-anchor="middle" font-family="{F}" font-size="21" font-weight="600" fill="{txt}">{escape(name)}</text>')
    else:
        s += (f'<text x="{x + w / 2}" y="{y + 47}" text-anchor="middle" font-family="{F}" font-size="{30 if len(name) == 1 else 23}" '
              f'font-weight="700" fill="{txt}">{escape(name)}</text>')
    return s, w


parts: list[str] = []
y = 70
parts.append(f'<text x="60" y="{y}" font-family="{F}" font-size="46" font-weight="800" fill="{INK}">Vistazo · atajos de teclado</text>')
y += 44
parts.append(f'<text x="60" y="{y}" font-family="{F}" font-size="24" fill="{MUTED}">Mantén pulsadas las teclas blancas y, sin soltarlas, pulsa la azul.</text>')
y += 40
for section, items in SHORTCUTS:
    y += 34
    parts.append(f'<text x="60" y="{y}" font-family="{F}" font-size="22" font-weight="700" fill="{BLUE}" letter-spacing="1.5">{escape(section.upper())}</text>')
    y += 22
    for keys, title, desc in items:
        y += 14
        x = 60
        for i, k in enumerate(keys):
            s, w = keycap(x, y, k, i == len(keys) - 1)
            parts.append(s)
            x += w
            if i < len(keys) - 1:
                parts.append(f'<text x="{x + 19}" y="{y + 48}" text-anchor="middle" font-family="{F}" font-size="30" fill="#9ca3af">+</text>')
                x += 38
        y += 74 + 46
        parts.append(f'<text x="60" y="{y}" font-family="{F}" font-size="30" font-weight="700" fill="{INK}">{escape(title)}</text>')
        for ln in wrap(desc, 24, W - 120):
            y += 34
            parts.append(f'<text x="60" y="{y}" font-family="{F}" font-size="24" fill="{MUTED}">{escape(ln)}</text>')
        y += 30
        parts.append(f'<line x1="60" y1="{y}" x2="{W - 60}" y2="{y}" stroke="{LINE}" stroke-width="2"/>')
        y += 10

y += 30
box_y = y
y += 52
parts.append(f'<text x="90" y="{y}" font-family="{F}" font-size="28" font-weight="700" fill="{INK}">¿Y los ajustes?</text>')
y += 40
parts.append(f'<text x="90" y="{y}" font-family="{F}" font-size="24" fill="{INK}">Pulsa cmd + espacio, escribe «Vistazo» y pulsa Intro: se abre el panel.</text>')
y += 52
parts.append(f'<text x="90" y="{y}" font-family="{F}" font-size="22" fill="{MUTED}">Los símbolos que verás en la app:  ⌘ cmd   ·   ⇧ mayúsculas   ·   ⌃ control   ·   ⌥ alt</text>')
y += 34
parts.insert(0, f'<rect x="60" y="{box_y}" width="{W - 120}" height="{y - box_y}" rx="18" fill="{BLUE_SOFT}"/>')
H = y + 50

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
       f'<rect width="{W}" height="{H}" fill="#ffffff"/>{"".join(parts)}</svg>')
with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as t:
    t.write(svg)
subprocess.run(["rsvg-convert", "-z", "1.5", t.name, "-o", str(OUT)], check=True)
Path(t.name).unlink()
print("ok", OUT, f"{int(W * 1.5)}x{int(H * 1.5)}")
