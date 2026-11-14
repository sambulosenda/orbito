#!/usr/bin/env python3
"""Writes site/privacy.html and site/support.html from docs/site/*.md, in the landing page's style.
Run by scripts/deploy-site.sh, so the pages on orbitostudio.app follow the Markdown."""
import html
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
PAGES = {"privacy": "Privacy", "support": "Support"}


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"([\w.+-]+@[\w-]+\.[\w.]+)", r'<a href="mailto:\1">\1</a>', text)


def body(markdown):
    out, open_list = [], None
    for line in markdown.splitlines():
        heading = re.match(r"^(#+) (.*)", line)
        bullet = re.match(r"^- (.*)", line)
        numbered = re.match(r"^\d+\. (.*)", line)
        kind = "ul" if bullet else "ol" if numbered else None
        if open_list and open_list != kind:
            out.append(f"</{open_list}>")
            open_list = None
        if heading:
            level = len(heading.group(1))
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
        elif kind:
            if not open_list:
                out.append(f"<{kind}>")
                open_list = kind
            out.append(f"<li>{inline((bullet or numbered).group(1))}</li>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
    if open_list:
        out.append(f"</{open_list}>")
    return "\n".join(out)


for name, title in PAGES.items():
    content = body((ROOT / "docs/site" / f"{name}.md").read_text())
    (ROOT / "site" / f"{name}.html").write_text(f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Orbito: {title}</title>
<link rel="canonical" href="https://orbitostudio.app/{name}">
<link rel="icon" href="/favicon.png">
<link rel="stylesheet" href="/styles.css">
<meta name="theme-color" content="#F2F3FA">
</head>
<body>
<header class="top">
  <a class="brand" href="/" aria-label="Orbito, home">
    <img src="/media/icon.png" width="36" height="36" alt="">
    <span>Orbito</span>
  </a>
  <a class="btn small" href="/#download">Download for Mac</a>
</header>
<main class="wrap doc">
{content}
</main>
<footer class="wrap foot">
  <span>© 2026 Orbito · <a href="/support">Support</a> · <a href="/privacy">Privacy</a></span>
</footer>
</body>
</html>
""")
