#!/usr/bin/env python3
"""Genera el PDF de la documentacion a partir de los .md de esta carpeta.

    uv run --with markdown docs/build.py        # o:  pip install markdown && python3 docs/build.py

Pasos: une los archivos NN-*.md en orden, los convierte a HTML (biblioteca `markdown`), inserta el
reporte de commits de git donde diga {{COMMITS}}, agrega una portada y estilos de impresion, y usa
Google Chrome sin interfaz para imprimir el PDF. Resultado: docs/PaaS.net-documentacion.pdf
"""
from __future__ import annotations

import html
import subprocess
import sys
from pathlib import Path

try:
    import markdown
except ImportError:
    sys.exit("Falta la biblioteca 'markdown'. Use:  uv run --with markdown docs/build.py")

DOCS = Path(__file__).resolve().parent
RAIZ = DOCS.parent
SALIDA_HTML = DOCS / "documentacion.html"
SALIDA_PDF = DOCS / "PaaS.net-documentacion.pdf"

PORTADA = """
<section class="portada">
  <p class="inst">Instituto Tecnológico de Costa Rica<br>Escuela de Computación<br>
     Ingeniería en Computación, Plan 411</p>
  <h1 class="titulo">PaaS.net</h1>
  <p class="subtitulo">Examen en casa · Capa de aplicación</p>
  <p class="curso">IC-7602 Redes de Computadoras<br>Profesor: Kevin Moraga</p>
  <p class="estudiantes"><strong>Estudiantes</strong><br>Diego Zamora<br>(nombre del compañero)</p>
  <p class="fecha">Fecha de entrega: 3 de diciembre de 2026</p>
</section>
"""

ESTILO = """
@page { size: A4; margin: 2cm 1.8cm 2.2cm 1.8cm;
        @bottom-center { content: counter(page); font-size: 9pt; color: #666; } }
@page :first { @bottom-center { content: none; } }
body { font-family: "DejaVu Sans", Arial, sans-serif; font-size: 10pt; line-height: 1.45; color: #1a1a1a; }
h1 { font-size: 19pt; border-bottom: 2px solid #2563a8; padding-bottom: 4px; page-break-before: always; }
h2 { font-size: 14pt; margin-top: 1.4em; color: #1d4f86; }
h3 { font-size: 11.5pt; color: #333; }
table { border-collapse: collapse; width: 100%; margin: 0.8em 0; font-size: 9pt; page-break-inside: auto; }
tr { page-break-inside: avoid; }
th { background: #e8f1fb; text-align: left; }
th, td { border: 1px solid #b8c4d6; padding: 4px 6px; vertical-align: top; }
code { font-family: "DejaVu Sans Mono", monospace; font-size: 8.6pt; background: #f1f3f5; padding: 1px 3px; border-radius: 3px; }
pre { background: #f6f8fa; border: 1px solid #d8dee4; border-radius: 5px; padding: 8px 10px;
      white-space: pre-wrap; word-break: break-word; page-break-inside: avoid; }
pre code { background: none; padding: 0; font-size: 8.4pt; }
img { max-width: 100%; }
blockquote { border-left: 3px solid #2563a8; margin: 0.8em 0; padding: 0.1em 0.9em; color: #444; background: #f6f9fd; }
a { color: #1d4f86; word-break: break-all; }
.portada { box-sizing: border-box; height: 24cm; text-align: center; padding-top: 3cm; page-break-after: avoid; }
.portada .inst { font-size: 13pt; color: #333; }
.portada .titulo { font-size: 46pt; border: none; margin: 2.2cm 0 0 0; page-break-before: avoid; color: #1d4f86; }
.portada .subtitulo { font-size: 15pt; color: #555; margin-top: 0; }
.portada .curso { font-size: 13pt; margin-top: 2.2cm; }
.portada .estudiantes { font-size: 12pt; margin-top: 2cm; }
.portada .fecha { margin-top: 2cm; color: #666; }
"""


def commits_git() -> str:
    """Tabla con el historial de git (se regenera en cada build)."""
    r = subprocess.run(
        ["git", "log", "--reverse", "--date=short", "--pretty=format:%h\x1f%ad\x1f%an\x1f%s"],
        cwd=RAIZ, capture_output=True, text=True)
    lineas = [l for l in r.stdout.splitlines() if l.strip()]
    if r.returncode != 0 or not lineas:
        return ("> **El repositorio todavía no tiene commits.** Este reporte se genera solo con "
                "`git log`; vuelva a ejecutar `docs/build.py` después de hacer los commits.")
    filas = ["| Commit | Fecha | Autor | Mensaje |", "|---|---|---|---|"]
    for l in lineas:
        h, fecha, autor, msg = l.split("\x1f", 3)
        filas.append(f"| `{h}` | {fecha} | {autor} | {msg.replace('|', '/')} |")
    filas.append(f"\nTotal: **{len(lineas)}** commits.")
    return "\n".join(filas)


def main() -> None:
    partes = []
    for md in sorted(DOCS.glob("[0-9][0-9]-*.md")):
        texto = md.read_text(encoding="utf-8").replace("{{COMMITS}}", commits_git())
        partes.append(markdown.markdown(texto, extensions=["tables", "fenced_code", "sane_lists"]))
    cuerpo = PORTADA + "\n".join(partes)
    SALIDA_HTML.write_text(
        f'<!doctype html><html lang="es"><head><meta charset="utf-8">'
        f"<title>{html.escape('PaaS.net - Documentación')}</title><style>{ESTILO}</style></head>"
        f"<body>{cuerpo}</body></html>", encoding="utf-8")

    r = subprocess.run(
        ["google-chrome", "--headless=new", "--no-sandbox", "--disable-gpu",
         "--no-pdf-header-footer", f"--print-to-pdf={SALIDA_PDF}", SALIDA_HTML.as_uri()],
        capture_output=True, text=True, timeout=180)
    if not SALIDA_PDF.exists():
        sys.exit(f"Chrome no genero el PDF:\n{r.stderr[-400:]}")
    print(f"PDF generado: {SALIDA_PDF} ({SALIDA_PDF.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
