#!/usr/bin/env python3
"""Makes an app's how-to guide PDF from its README, so the two can't drift apart.

Usage: python3 build_pdf.py <folder with README.md> [icon.png]
The guide is the README's text between <!-- guide:start --> and <!-- guide:end -->; the first "# " heading is its
title and the first paragraph its introduction. The PDF goes to guide/<Title>-Guide.pdf beside the README.
Needs: pip install markdown pypdf, and Chrome or Chromium (set CHROME to its path if it isn't found)."""
import base64, datetime, html, io, os, pathlib, re, shutil, subprocess, sys, tempfile

import markdown
import pypdf

CSS = """
@page { size: Letter; margin: 19mm 18mm 20mm; @bottom-left { content: "TITLE guide"; font: 8.5pt Inter, Helvetica, Arial, sans-serif; color: #6b7280 }
  @bottom-right { content: counter(page); font: 8.5pt Inter, Helvetica, Arial, sans-serif; color: #6b7280 } }
@page :first { margin: 0; @bottom-left { content: "" } @bottom-right { content: "" } }
* { box-sizing: border-box }
body { font: 10.5pt/1.5 Inter, "Helvetica Neue", Helvetica, Arial, sans-serif; color: #1f2937; margin: 0 }
.cover { height: 279mm; padding: 58mm 24mm 24mm; background: #10182b; color: #fff; display: flex; flex-direction: column; break-after: page }
.cover img { width: 34mm; height: 34mm; margin-bottom: 12mm } .cover h1 { font-size: 34pt; line-height: 1.1; margin: 0 0 4mm }
.cover .sub { font-size: 15pt; color: #b9c5dc; margin: 0 0 10mm } .cover p { font-size: 11.5pt; color: #dbe3f1; max-width: 125mm; margin: 0 } .cover .date { margin-top: auto; font-size: 9.5pt; color: #93a1bd }
.toc { break-after: page } .toc h2 { break-before: auto } .toc a { display: flex; color: #1f2937; text-decoration: none; padding: 1.7mm 0; border-bottom: .2mm solid #e5e7eb } .toc a span { margin-left: auto; color: #6b7280 }
h2 { font-size: 19pt; line-height: 1.2; color: #10182b; margin: 0 0 4mm; break-before: page; break-after: avoid }
h2.flow { break-before: auto; margin-top: 11mm }
h3 { font-size: 13pt; margin: 7mm 0 2mm; color: #1d3f8f; break-after: avoid } h4 { font-size: 11pt; margin: 5mm 0 1mm; break-after: avoid }
p:has(+ ul), p:has(+ ol), p:has(+ table), p:has(+ figure) { break-after: avoid } p { margin: 0 0 3mm; orphans: 3; widows: 3 } ul, ol { margin: 0 0 3.5mm; padding-left: 6mm } li { margin: 0 0 1.2mm; break-inside: avoid } li > p { margin: 0 0 1mm }
table { width: 100%; border-collapse: collapse; margin: 1mm 0 5mm; font-size: 9.6pt } thead { display: table-header-group } tr { break-inside: avoid }
th { text-align: left; background: #eef2fa; color: #10182b } th, td { padding: 1.8mm 2.4mm; border: .2mm solid #d5dbe7; vertical-align: top } td:first-child { width: 31% }
code { font: 9pt ui-monospace, Menlo, "DejaVu Sans Mono", monospace; background: #f1f3f7; padding: .2mm 1mm; border-radius: 1mm; overflow-wrap: anywhere }
pre { background: #f1f3f7; padding: 3mm; border-radius: 1.5mm; white-space: pre-wrap } pre code { padding: 0 }
blockquote { margin: 0 0 4mm; padding: 2.5mm 4mm; background: #fff7e0; border-left: 1mm solid #e0a100; break-inside: avoid } blockquote p:last-child { margin: 0 }
figure { margin: 3mm 0 5mm; break-inside: avoid; text-align: center } figure img { max-width: 100%; max-height: 150mm; border: .2mm solid #cfd6e3; border-radius: 1.5mm }
figcaption { font-size: 8.8pt; color: #6b7280; margin-top: 1.5mm; text-align: left }
a { color: #1d4ed8; text-decoration: none }
"""


def chrome():
    for c in [os.environ.get("CHROME"), "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", shutil.which("google-chrome"), shutil.which("chromium"), "/opt/pw-browsers/chromium"]:
        if c and os.path.exists(c):
            return c
    sys.exit("Chrome wasn't found. Set CHROME to its path.")


def data_uri(path):
    kind = "png" if path.suffix == ".png" else "jpeg"
    return f"data:image/{kind};base64," + base64.b64encode(path.read_bytes()).decode()


def main():
    folder = pathlib.Path(sys.argv[1]).resolve()
    icon = pathlib.Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else folder / "guide/icon.png"
    text = (folder / "README.md").read_text()
    title = re.search(r"^# (.+)$", text, re.M).group(1).strip()
    intro = text.split("\n", 1)[1].strip().split("\n\n", 1)[0]
    # the README of a repo whose first lines are a badge gives its introduction in a comment.
    if m := re.search(r"<!-- guide:intro (.+?) -->", text, re.S): intro = m.group(1)
    body = text.split("<!-- guide:start -->", 1)[1].split("<!-- guide:end -->", 1)[0]
    # GitHub reads "- item" right after a line of text as a list; so does this.
    out = markdown.markdown(body, extensions=["tables", "fenced_code", "sane_lists", "toc"], tab_length=3)

    missing = []
    def figure(m):
        alt, src = m.group(1), m.group(2)
        p = folder / src
        if not p.exists():
            missing.append(src); return f'<figure><div style="border:1px dashed #999;padding:20mm">{alt}</div></figure>'
        return f'<figure><img src="{data_uri(p)}"><figcaption>{alt}</figcaption></figure>'
    out = re.sub(r'<p>\s*<img alt="([^"]*)" src="([^"]+)" ?/?>\s*</p>', figure, out)
    # links to other files in the repo mean nothing on paper; keep their words.
    out = re.sub(r'<a href="(?!https?:|#)[^"]*">(.*?)</a>', r"\1", out, flags=re.S)
    heads = re.findall(r'<h2 id="([^"]+)">(.*?)</h2>', out)
    pages = {}

    def page_html():
        toc = "".join(f'<a href="#{i}">{t}<span>{pages.get(i, "")}</span></a>' for i, t in heads)
        img = f'<img src="{data_uri(icon)}">' if icon.exists() else ""
        day = datetime.date.today().strftime("%B %-d, %Y")
        return (f'<!doctype html><html lang="en"><meta charset="utf-8"><title>{html.escape(title)} guide</title><style>{CSS.replace("TITLE", title)}</style>'
                f'<div class="cover">{img}<h1>{title}</h1><div class="sub">How to use every part of the app</div>{markdown.markdown(intro)}<div class="date">{day}</div></div>'
                f'<div class="toc"><h2>Contents</h2>{toc}</div>{out}</html>')

    def render():
        with tempfile.TemporaryDirectory() as t:
            src, pdf = pathlib.Path(t) / "g.html", pathlib.Path(t) / "g.pdf"
            src.write_text(page_html())
            subprocess.run([chrome(), "--headless", "--no-sandbox", "--disable-gpu", "--no-pdf-header-footer", f"--print-to-pdf={pdf}", src.as_uri()],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
            return pdf.read_bytes()

    # once to learn which page each section lands on, once more with those numbers in the contents.
    data = render()
    reader = pypdf.PdfReader(io.BytesIO(data))
    for name, d in reader.named_destinations.items():
        pages[name.lstrip("/")] = reader.get_destination_page_number(d) + 1
    data = render()
    target = folder / "guide" / (title.replace(" ", "-") + "-Guide.pdf")
    target.parent.mkdir(exist_ok=True)
    target.write_bytes(data)
    print(f"{target} ({len(pypdf.PdfReader(io.BytesIO(data)).pages)} pages, {len(data) // 1024} KB)")
    if missing: print("missing pictures:", ", ".join(missing))


main()
