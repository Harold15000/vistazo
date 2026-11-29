# Genera apuntes de ejemplo NEUTROS (contenido propio) para las fotos del README: colecciones Biología, Historia e
# Inglés B2 en PDF, PowerPoint, Word y Excel. Nada de material de terceros.
# Uso: uv run --with python-pptx --with python-docx --with openpyxl python scripts/readme/sample_kb.py <carpeta_salida>
import subprocess
import sys
import tempfile
from pathlib import Path
from xml.sax.saxutils import escape

from docx import Document
from openpyxl import Workbook
from pptx import Presentation
from pptx.util import Pt

out = Path(sys.argv[1] if len(sys.argv) > 1 else "sample-kb")
for c in ("Biología", "Historia", "Inglés B2"):
    (out / c).mkdir(parents=True, exist_ok=True)


def pdf(path: Path, pages: list[tuple[str, list[str]]]) -> None:
    """PDF con texto real (no imagen): una página A4 por (título, líneas)."""
    tmp = Path(tempfile.mkdtemp())
    svgs = []
    for i, (title, lines) in enumerate(pages):
        y, body = 150, []
        for ln in lines:
            size, weight = (17, "600") if ln.startswith("#") else (14, "400")
            body.append(f'<text x="70" y="{y}" font-family="Helvetica" font-size="{size}" font-weight="{weight}">'
                        f'{escape(ln.lstrip("# "))}</text>')
            y += 34 if ln.startswith("#") else 26
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="595" height="842"><rect width="595" height="842" fill="#fff"/>'
               f'<text x="70" y="100" font-family="Helvetica" font-size="24" font-weight="700">{escape(title)}</text>'
               f'{"".join(body)}</svg>')
        p = tmp / f"p{i}.svg"
        p.write_text(svg)
        svgs.append(str(p))
    subprocess.run(["rsvg-convert", "-f", "pdf", "-o", str(path), *svgs], check=True)


pdf(out / "Biología" / "Tema 3 - La célula.pdf", [
    ("Tema 3 · La célula", [
        "# 1. La teoría celular",
        "Todos los seres vivos están formados por una o más células.",
        "La célula es la unidad estructural y funcional de los seres vivos.",
        "Toda célula procede de otra célula preexistente (Virchow, 1855).",
        "# 2. Tipos de células",
        "Procariota: sin núcleo definido; el ADN está en el citoplasma (bacterias).",
        "Eucariota: núcleo rodeado por una envoltura (animales, plantas y hongos).",
    ]),
    ("Tema 3 · La célula", [
        "# 3. Orgánulos",
        "Mitocondria: respiración celular; produce ATP.",
        "Cloroplasto: fotosíntesis (solo en células vegetales y algas).",
        "Ribosomas: síntesis de proteínas.",
        "Retículo endoplasmático: síntesis y transporte de proteínas y lípidos.",
        "Aparato de Golgi: modifica, empaqueta y distribuye sustancias.",
        "Lisosomas: digestión celular.",
    ]),
])

prs = Presentation()
slides = [
    ("Tema 4 · Genética", ["Herencia biológica y leyes de Mendel"]),
    ("Las leyes de Mendel", ["1.ª ley: uniformidad de los híbridos de la primera generación",
                             "2.ª ley: segregación de los caracteres en la segunda generación",
                             "3.ª ley: transmisión independiente de los caracteres"]),
    ("Conceptos básicos", ["Gen: fragmento de ADN que contiene la información de un carácter",
                           "Alelo: cada una de las variantes de un gen",
                           "Genotipo: conjunto de genes de un individuo",
                           "Fenotipo: rasgos que se manifiestan",
                           "Homocigoto (AA, aa) y heterocigoto (Aa)"]),
    ("Cruce monohíbrido Aa × Aa", ["Genotipos: 1 AA : 2 Aa : 1 aa",
                                   "Fenotipos: 3 dominantes : 1 recesivo (proporción 3:1)"]),
    ("El ADN", ["Doble hélice (Watson y Crick, 1953)",
                "Bases complementarias: adenina–timina y citosina–guanina"]),
]
for i, (title, bullets) in enumerate(slides):
    s = prs.slides.add_slide(prs.slide_layouts[0 if i == 0 else 1])
    s.shapes.title.text = title
    body = s.placeholders[1].text_frame
    body.text = bullets[0]
    for b in bullets[1:]:
        body.add_paragraph().text = b
    for p in body.paragraphs:
        for r in p.runs:
            r.font.size = Pt(22)
prs.save(str(out / "Biología" / "Tema 4 - Genética.pptx"))

doc = Document()
doc.add_heading("Fotosíntesis · apuntes", 0)
doc.add_paragraph("Ecuación global: 6 CO₂ + 6 H₂O + luz → C₆H₁₂O₆ + 6 O₂")
doc.add_heading("Fase luminosa", 1)
doc.add_paragraph("Ocurre en los tilacoides. La luz rompe el agua (fotólisis), se libera O₂ y se forman ATP y NADPH.")
doc.add_heading("Fase oscura (ciclo de Calvin)", 1)
doc.add_paragraph("Ocurre en el estroma. Con el ATP y el NADPH se fija el CO₂ y se forma glucosa.")
doc.save(str(out / "Biología" / "Fotosíntesis - apuntes.docx"))

pdf(out / "Historia" / "La Revolución francesa.pdf", [
    ("La Revolución francesa", [
        "# Fechas clave",
        "5 de mayo de 1789: reunión de los Estados Generales.",
        "14 de julio de 1789: toma de la Bastilla.",
        "26 de agosto de 1789: Declaración de los Derechos del Hombre y del Ciudadano.",
        "1791: primera Constitución (monarquía constitucional).",
        "21 de septiembre de 1792: proclamación de la República.",
        "1793-1794: el Terror (Robespierre).",
        "9 de noviembre de 1799: golpe de Estado de Napoleón (18 de brumario).",
    ]),
])

wb = Workbook()
ws = wb.active
ws.title = "Phrasal verbs"
ws.append(["Inglés", "Español", "Ejemplo"])
for row in [("give up", "rendirse, dejar de", "She gave up smoking."),
            ("look forward to", "tener ganas de", "I look forward to meeting you."),
            ("put off", "aplazar", "They put off the meeting."),
            ("run out of", "quedarse sin", "We ran out of milk."),
            ("carry on", "continuar", "Carry on with your work."),
            ("figure out", "entender, resolver", "I can't figure it out.")]:
    ws.append(row)
wb.save(str(out / "Inglés B2" / "Vocabulario.xlsx"))

for f in sorted(out.rglob("*.*")):
    print(f.relative_to(out), f.stat().st_size, "B")
