# Monta la animación del README: pregunta → se pulsa el atajo → aparece la respuesta → zoom a la cápsula →
# vuelta → se pulsa otra vez → se oculta. Genera GIF (README) y, opcional, MP4.
# Entradas: dos PNG del mismo tamaño hechos con `Vistazo --render-demo` (pregunta sola y con la cápsula).
# Uso: python3 scripts/readme/demo_gif.py <pregunta.png> <respuesta.png> <salida.gif> [--mp4 salida.mp4]
#      [--width 960] [--keys "⌘ ⇧ Espacio"] [--focus x,y,w,h]   (zona del zoom, en píxeles de la imagen de entrada)
import argparse
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

FPS = 20


def png_size(p: Path) -> tuple[int, int]:
    with open(p, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def keys_svg(w: int, keys: list[str]) -> str:
    """Teclas del atajo (estilo teclado de Mac), centradas arriba, en coordenadas de la imagen."""
    s = w / 1280
    key_h, pad, plus = 52 * s, 14 * s, 26 * s
    widths = [max(52 * s, (len(k) * 22 + 34) * s) for k in keys]
    total = sum(widths) + plus * (len(keys) - 1) + 2 * pad
    x, y = (w - total) / 2, 84 * s   # en el hueco entre la cabecera y la tarjeta de la pregunta
    out = [f'<rect x="{x}" y="{y}" width="{total}" height="{key_h + 2 * pad}" rx="{18 * s}" fill="#000" fill-opacity="0.72"/>']
    cx = x + pad
    for i, (k, kw) in enumerate(zip(keys, widths)):
        out.append(f'<rect x="{cx}" y="{y + pad}" width="{kw}" height="{key_h}" rx="{10 * s}" fill="#FAFAFA"/>'
                   f'<rect x="{cx}" y="{y + pad + key_h - 5 * s}" width="{kw}" height="{5 * s}" rx="{2.5 * s}" fill="#C7C7CC"/>'
                   f'<text x="{cx + kw / 2}" y="{y + pad + key_h / 2 + 10 * s}" text-anchor="middle" '
                   f'font-family="SF Pro Display, Helvetica Neue, Helvetica, Arial, sans-serif" font-size="{28 * s}" '
                   f'font-weight="600" fill="#1C1C1E">{k}</text>')
        cx += kw
        if i < len(keys) - 1:
            out.append(f'<text x="{cx + plus / 2}" y="{y + pad + key_h / 2 + 9 * s}" text-anchor="middle" '
                       f'font-family="Helvetica Neue, Helvetica, Arial, sans-serif" font-size="{26 * s}" fill="#FFF">+</text>')
            cx += plus
    return "".join(out)


def ease(t: float) -> float:
    return t * t * (3 - 2 * t)


def build(question: Path, answer: Path, gif: Path, mp4: Path | None, width: int, keys: list[str],
          focus: tuple[float, float, float, float] | None) -> None:
    w, h = png_size(question)
    assert png_size(answer) == (w, h), "las dos imágenes deben medir lo mismo"
    height = round(width * h / w)
    if focus is None:   # por defecto, la esquina inferior derecha (donde sale la cápsula) a 2,67 aumentos
        fw, fh = w * 0.375, h * 0.375
        focus = (w - fw, h - fh, fw, fh)
    tmp = Path(tempfile.mkdtemp(prefix="vistazo-anim-"))
    shutil.copy(question, tmp / "q.png")
    shutil.copy(answer, tmp / "a.png")
    full = (0.0, 0.0, float(w), float(h))
    frames: list[tuple[str, float]] = []   # (png, duración)

    def frame(img: str, view: tuple[float, ...], with_keys: bool, dur: float) -> None:
        n = len(frames)
        vx, vy, vw, vh = view
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="{vx} {vy} {vw} {vh}">'
               f'<image x="0" y="0" width="{w}" height="{h}" href="{img}"/>{keys_svg(w, keys) if with_keys else ""}</svg>')
        (tmp / f"f{n:03d}.svg").write_text(svg)
        subprocess.run(["rsvg-convert", "-w", str(width), "-h", str(height), str(tmp / f"f{n:03d}.svg"),
                        "-o", str(tmp / f"f{n:03d}.png")], check=True)
        frames.append((f"f{n:03d}.png", dur))

    def zoom(img: str, a: tuple[float, ...], b: tuple[float, ...], seconds: float) -> None:
        steps = max(2, round(seconds * FPS))
        for i in range(1, steps + 1):
            t = ease(i / steps)
            frame(img, tuple(x + (y - x) * t for x, y in zip(a, b)), False, 1 / FPS)

    frame("q.png", full, False, 1.6)       # la pregunta
    frame("q.png", full, True, 0.8)        # se pulsa el atajo
    frame("a.png", full, False, 0.9)       # aparece la respuesta
    zoom("a.png", full, focus, 0.8)        # zoom a la cápsula
    frames[-1] = (frames[-1][0], 2.2)      # se lee
    zoom("a.png", focus, full, 0.6)        # vuelta
    frame("a.png", full, True, 0.8)        # se pulsa otra vez
    frame("q.png", full, False, 1.2)       # oculta

    lst = tmp / "frames.txt"
    lst.write_text("".join(f"file '{f}'\nduration {d:.3f}\n" for f, d in frames) + f"file '{frames[-1][0]}'\n")
    base = ["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", str(lst)]
    subprocess.run(base + ["-filter_complex", f"fps={FPS},split[a][b];[a]palettegen=max_colors=200:stats_mode=diff[p];"
                           "[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle", "-loop", "0", str(gif)], check=True)
    if mp4:
        subprocess.run(base + ["-vf", f"fps=30,scale={width}:-2:flags=lanczos,format=yuv420p", "-c:v", "libx264",
                               "-crf", "20", "-preset", "slow", "-movflags", "+faststart", str(mp4)], check=True)
    shutil.rmtree(tmp)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("question", type=Path)
    ap.add_argument("answer", type=Path)
    ap.add_argument("gif", type=Path)
    ap.add_argument("--mp4", type=Path)
    ap.add_argument("--width", type=int, default=960)
    ap.add_argument("--keys", default="⌘ ⇧ Espacio")
    ap.add_argument("--focus", help="x,y,w,h")
    a = ap.parse_args()
    f = tuple(float(v) for v in a.focus.split(",")) if a.focus else None
    build(a.question, a.answer, a.gif, a.mp4, a.width, a.keys.split(), f)  # type: ignore[arg-type]
    print("ok", a.gif, a.gif.stat().st_size, "B", *([a.mp4, a.mp4.stat().st_size, "B"] if a.mp4 else []))
