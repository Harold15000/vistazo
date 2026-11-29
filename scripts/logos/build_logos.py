# Genera los iconos de proveedor (azulejo redondeado 64x64, vectorial) y los incrusta en Swift como PDF en base64.
# Fuentes: Simple Icons (CC0) para Claude y OpenAI; favicon oficial para Antigravity y Grok. Las marcas son de sus dueños.
# Uso: python3 scripts/logos/build_logos.py   (necesita rsvg-convert)
import base64
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE / "src"
OUT_SVG = HERE / "tiles"
SWIFT = HERE.parent.parent / "Sources" / "Vistazo" / "ProviderLogos.swift"
README_IMG = HERE.parent.parent / "docs" / "img" / "logos"     # PNG de 128 px para el README
OUT_SVG.mkdir(exist_ok=True)
README_IMG.mkdir(parents=True, exist_ok=True)


def path_of(simple_icon_svg: str) -> str:
    m = re.search(r'<path d="([^"]+)"', simple_icon_svg)
    assert m, "SVG sin <path>"
    return m.group(1)


def inner(svg: str) -> tuple[str, str]:
    """Devuelve (viewBox, contenido) de un SVG completo para anidarlo."""
    m = re.search(r'viewBox="([^"]+)"', svg)
    assert m, "SVG sin viewBox"
    vb = m.group(1)
    body = re.sub(r"^.*?<svg[^>]*>", "", svg, flags=re.S)
    body = re.sub(r"</svg>\s*$", "", body.strip(), flags=re.S)
    return vb, body


def tile_simple(name: str, bg: str, fg: str, border: str | None = None) -> str:
    d = path_of((SRC / f"{name}.svg").read_text())
    stroke = f' stroke="{border}" stroke-width="1"' if border else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
            f'<rect x="0.5" y="0.5" width="63" height="63" rx="14" fill="{bg}"{stroke}/>'
            f'<g transform="translate(14 14) scale(1.5)"><path d="{d}" fill="{fg}"/></g></svg>')


def tile_nested(name: str, bg: str, pad: float, border: str | None = None) -> str:
    vb, body = inner((SRC / f"{name}.svg").read_text())
    body = re.sub(r"<style>.*?</style>", "", body, flags=re.S)   # sin modo oscuro por CSS (rsvg no lo aplica igual)
    size = 64 - 2 * pad
    stroke = f' stroke="{border}" stroke-width="1"' if border else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
            f'<rect x="0.5" y="0.5" width="63" height="63" rx="14" fill="{bg}"{stroke}/>'
            f'<svg x="{pad}" y="{pad}" width="{size}" height="{size}" viewBox="{vb}">{body}</svg></svg>')


TILES = {
    "claude": tile_simple("claude", "#F4EFE6", "#D97757"),
    "openai": tile_simple("openai", "#FFFFFF", "#000000", border="#D9D9D9"),
    "antigravity": tile_nested("antigravity", "#FFFFFF", 4, border="#D9D9D9"),
    "grok": tile_nested("grok", "#000000", 0),
}

lines = ["import AppKit", "",
         "/// Iconos de los proveedores (PDF vectorial en base64). Generado por scripts/logos/build_logos.py: no editar a mano.",
         "/// Logos: Simple Icons (CC0) para Claude y OpenAI; favicon oficial para Antigravity y Grok. Marcas de sus dueños.",
         "enum ProviderLogos {",
         "    private static var cache: [String: NSImage] = [:]", "",
         "    /// Icono del proveedor (\"claude\", \"codex\"/\"chatgpt\"/\"openai\", \"agy\"/\"antigravity\", \"grok\").",
         "    static func image(_ provider: String) -> NSImage? {",
         "        let key: String",
         "        switch provider.lowercased() {",
         "        case \"claude\", \"anthropic\": key = \"claude\"",
         "        case \"codex\", \"chatgpt\", \"openai\": key = \"openai\"",
         "        case \"agy\", \"antigravity\", \"gemini\": key = \"antigravity\"",
         "        case \"grok\", \"xai\": key = \"grok\"",
         "        default: return nil",
         "        }",
         "        if let im = cache[key] { return im }",
         "        guard let b64 = data[key], let d = Data(base64Encoded: b64), let im = NSImage(data: d) else { return nil }",
         "        cache[key] = im",
         "        return im",
         "    }", "",
         "    private static let data: [String: String] = ["]
for name, svg in TILES.items():
    sp = OUT_SVG / f"{name}.svg"
    sp.write_text(svg)
    pdf = subprocess.run(["rsvg-convert", "-f", "pdf", "-w", "64", "-h", "64", str(sp)], capture_output=True, check=True).stdout
    subprocess.run(["rsvg-convert", "-w", "128", "-h", "128", str(sp), "-o", str(README_IMG / f"{name}.png")], check=True)
    lines.append(f'        "{name}": "{base64.b64encode(pdf).decode()}",')
    print(f"{name}: pdf {len(pdf)} B")
lines += ["    ]", "}", ""]
SWIFT.write_text("\n".join(lines))
print("escrito", SWIFT)
