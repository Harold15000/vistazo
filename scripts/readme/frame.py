# Enmarca una captura de Ajustes (render a 2x) como una ventana de macOS: barra de título con semáforo, esquinas
# redondeadas y sombra. Para las fotos del README.
# Uso: python3 scripts/readme/frame.py <entrada.png> <salida.png> "<título>" [dark]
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


def frame(src: Path, dst: Path, title: str, dark: bool = False) -> None:
    w, h = png_size(src)
    bar = 56                      # 28 pt a 2x
    pad = 80                      # margen para la sombra
    radius = 22
    W, H = w + 2 * pad, h + bar + 2 * pad
    b64 = base64.b64encode(src.read_bytes()).decode()
    bar_fill = "#2C2C2E" if dark else "#E9E9EB"
    line = "#3A3A3C" if dark else "#D1D1D6"
    text = "#E5E5EA" if dark else "#3C3C43"
    x0, y0 = pad, pad
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
  <defs>
    <clipPath id="win"><rect x="{x0}" y="{y0}" width="{w}" height="{h + bar}" rx="{radius}"/></clipPath>
    <filter id="sh" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur in="SourceAlpha" stdDeviation="22"/>
      <feOffset dy="16" result="b"/>
      <feComponentTransfer><feFuncA type="linear" slope="0.38"/></feComponentTransfer>
      <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
    </filter>
  </defs>
  <rect x="{x0}" y="{y0}" width="{w}" height="{h + bar}" rx="{radius}" fill="{bar_fill}" filter="url(#sh)"/>
  <g clip-path="url(#win)">
    <rect x="{x0}" y="{y0}" width="{w}" height="{bar}" fill="{bar_fill}"/>
    <line x1="{x0}" y1="{y0 + bar - 0.5}" x2="{x0 + w}" y2="{y0 + bar - 0.5}" stroke="{line}" stroke-width="1"/>
    <image x="{x0}" y="{y0 + bar}" width="{w}" height="{h}" href="data:image/png;base64,{b64}"/>
  </g>
  <circle cx="{x0 + 40}" cy="{y0 + bar / 2}" r="12" fill="#FF5F57"/>
  <circle cx="{x0 + 80}" cy="{y0 + bar / 2}" r="12" fill="#FEBC2E"/>
  <circle cx="{x0 + 120}" cy="{y0 + bar / 2}" r="12" fill="#28C840"/>
  <text x="{x0 + w / 2}" y="{y0 + bar / 2 + 9}" text-anchor="middle" font-family="SF Pro Text, Helvetica Neue, Helvetica, Arial, sans-serif"
        font-size="26" font-weight="600" fill="{text}">{title}</text>
</svg>'''
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as t:
        t.write(svg)
    subprocess.run(["rsvg-convert", t.name, "-o", str(dst)], check=True)
    Path(t.name).unlink()


if __name__ == "__main__":
    frame(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3] if len(sys.argv) > 3 else "Ajustes de Vistazo",
          dark=len(sys.argv) > 4 and sys.argv[4] == "dark")
    print("ok", sys.argv[2])
