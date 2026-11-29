# Dibuja la esquina izquierda de un teclado de Mac en español con las teclas de Vistazo resaltadas.
# Uso: python3 scripts/readme/teclas.py <salida.png>
import subprocess
import sys
import tempfile
from pathlib import Path
from xml.sax.saxutils import escape

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "teclas.png")
BLUE, BLUE_TXT, KEY, KEY_TXT, ORANGE = "#2563eb", "#ffffff", "#f4f4f5", "#3f3f46", "#ea580c"


def key(x, y, w, h, label, sub="", hl=None, num=""):
    fill = {"blue": BLUE, "orange": ORANGE}.get(hl, KEY)
    txt = BLUE_TXT if hl else KEY_TXT
    s = (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="#d4d4d8" stroke-width="{0 if hl else 2}"/>'
         f'<text x="{x + w / 2}" y="{y + h / 2 + (2 if sub else 9)}" text-anchor="middle" font-family="Helvetica" '
         f'font-size="26" font-weight="600" fill="{txt}">{escape(label)}</text>')
    if sub:
        s += (f'<text x="{x + w / 2}" y="{y + h / 2 + 30}" text-anchor="middle" font-family="Helvetica" font-size="19" '
              f'fill="{txt}" fill-opacity=".85">{sub}</text>')
    if num:
        s += (f'<circle cx="{x + w - 4}" cy="{y + 4}" r="17" fill="#111827"/><text x="{x + w - 4}" y="{y + 11}" '
              f'text-anchor="middle" font-family="Helvetica" font-size="19" font-weight="700" fill="#fff">{num}</text>')
    return s


def board(oy, title, hl):
    """hl: dict tecla → (color, número)."""
    g = [f'<text x="40" y="{oy + 10}" font-family="Helvetica" font-size="28" font-weight="700" fill="#111827">{title}</text>']
    y1, y2, h = oy + 40, oy + 130, 80
    g.append(key(40, y1, 150, h, "⇧", "mayúsculas", *hl.get("shift", (None, ""))))
    for i, c in enumerate("<ZXCVB"):
        g.append(key(200 + i * 90, y1, 80, h, c, "", *hl.get(c, (None, ""))))
    g.append(key(40, y2, 80, h, "fn", ""))
    g.append(key(130, y2, 100, h, "⌃", "control", *hl.get("ctrl", (None, ""))))
    g.append(key(240, y2, 100, h, "⌥", "alt", *hl.get("alt", (None, ""))))
    g.append(key(350, y2, 120, h, "⌘", "cmd", *hl.get("cmd", (None, ""))))
    g.append(key(480, y2, 300, h, "espacio", "", *hl.get("space", (None, ""))))
    return "".join(g)


W, H = 900, 680
svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
       f'<rect width="{W}" height="{H}" fill="#ffffff"/>'
       + board(50, "Responder u ocultar: cmd + mayúsculas + espacio",
               {"cmd": ("blue", "1"), "shift": ("blue", "2"), "space": ("blue", "3")})
       + board(320, "Con explicación: control + cmd + mayúsculas + espacio",
               {"ctrl": ("orange", "1"), "cmd": ("blue", "2"), "shift": ("blue", "3"), "space": ("blue", "4")})
       + f'<text x="40" y="{H - 80}" font-family="Helvetica" font-size="22" fill="#3f3f46">Mantén pulsadas las primeras y pulsa la última.</text>'
       + f'<text x="40" y="{H - 40}" font-family="Helvetica" font-size="22" fill="#3f3f46">Símbolos: ⌘ = cmd · ⇧ = mayúsculas · ⌃ = control · ⌥ = alt</text>'
       + '</svg>')
with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as t:
    t.write(svg)
subprocess.run(["rsvg-convert", t.name, "-o", str(OUT)], check=True)
print("ok", OUT)
