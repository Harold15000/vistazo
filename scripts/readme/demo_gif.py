# Monta la animación del README: pregunta → se pulsa el atajo → aparece la respuesta → se vuelve a pulsar → se oculta.
# Entradas: dos PNG del mismo tamaño generados con `Vistazo --render-demo` (pregunta sola y pregunta con cápsula).
# Uso: python3 scripts/readme/demo_gif.py <pregunta.png> <respuesta.png> <salida.gif> [ancho=960] [atajo="⌘ ⇧ Espacio"]
import base64
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def png_size(p: Path) -> tuple[int, int]:
    with open(p, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def with_keys(src: Path, dst: Path, keys: list[str]) -> None:
    """Superpone las teclas del atajo (estilo teclado de Mac) centradas arriba."""
    w, h = png_size(src)
    s = w / 1280                                   # escala respecto al diseño de 1280 px
    key_h, gap, pad = 64 * s, 14 * s, 20 * s
    widths = [max(64 * s, (len(k) * 26 + 40) * s) for k in keys]
    plus = 30 * s
    total = sum(widths) + plus * (len(keys) - 1) + 2 * pad
    x = (w - total) / 2
    y = 40 * s
    parts = [f'<rect x="{x}" y="{y}" width="{total}" height="{key_h + 2 * pad}" rx="{22 * s}" fill="#000" fill-opacity="0.72"/>']
    cx = x + pad
    for i, (k, kw) in enumerate(zip(keys, widths)):
        parts.append(f'<rect x="{cx}" y="{y + pad}" width="{kw}" height="{key_h}" rx="{12 * s}" fill="#FAFAFA"/>'
                     f'<rect x="{cx}" y="{y + pad + key_h - 6 * s}" width="{kw}" height="{6 * s}" rx="{3 * s}" fill="#C7C7CC"/>'
                     f'<text x="{cx + kw / 2}" y="{y + pad + key_h / 2 + 12 * s}" text-anchor="middle" '
                     f'font-family="SF Pro Display, Helvetica Neue, Helvetica, Arial, sans-serif" font-size="{34 * s}" '
                     f'font-weight="600" fill="#1C1C1E">{k}</text>')
        cx += kw
        if i < len(keys) - 1:
            parts.append(f'<text x="{cx + plus / 2}" y="{y + pad + key_h / 2 + 11 * s}" text-anchor="middle" '
                         f'font-family="Helvetica Neue, Helvetica, Arial, sans-serif" font-size="{30 * s}" fill="#FFF">+</text>')
            cx += plus
    b64 = base64.b64encode(src.read_bytes()).decode()
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
           f'<image x="0" y="0" width="{w}" height="{h}" href="data:image/png;base64,{b64}"/>{"".join(parts)}</svg>')
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as t:
        t.write(svg)
    subprocess.run(["rsvg-convert", t.name, "-o", str(dst)], check=True)
    Path(t.name).unlink()


def build(question: Path, answer: Path, out: Path, width: int = 960, combo: str = "⌘ ⇧ Espacio") -> None:
    keys = combo.split()
    tmp = Path(tempfile.mkdtemp(prefix="vistazo-gif-"))
    qk, ak = tmp / "qk.png", tmp / "ak.png"
    with_keys(question, qk, keys)
    with_keys(answer, ak, keys)
    # (imagen, segundos en pantalla, fundido hacia la siguiente)
    seq = [(question, 1.6, 0.12), (qk, 0.75, 0.25), (answer, 2.6, 0.12), (ak, 0.6, 0.25), (question, 1.2, 0.0)]
    args = ["ffmpeg", "-y", "-loglevel", "error"]
    for img, dur, _ in seq:
        args += ["-loop", "1", "-t", f"{dur + 0.3:.2f}", "-framerate", "25", "-i", str(img)]
    chain, offset, label = [], 0.0, "[0]"
    for i in range(1, len(seq)):
        offset += seq[i - 1][1]
        fade = seq[i - 1][2] or 0.04
        nxt = f"[v{i}]"
        chain.append(f"{label}[{i}]xfade=transition=fade:duration={fade:.2f}:offset={offset - fade:.2f}{nxt}")
        offset -= fade
        label = nxt
    chain.append(f"{label}fps=20,scale={width}:-1:flags=lanczos,split[a][b];"
                 f"[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle")
    args += ["-filter_complex", ";".join(chain), "-loop", "0", str(out)]
    subprocess.run(args, check=True)
    for p in (qk, ak):
        p.unlink()
    tmp.rmdir()


if __name__ == "__main__":
    a = sys.argv[1:]
    build(Path(a[0]), Path(a[1]), Path(a[2]), int(a[3]) if len(a) > 3 else 960, a[4] if len(a) > 4 else "⌘ ⇧ Espacio")
    print("ok", a[2], Path(a[2]).stat().st_size, "B")
